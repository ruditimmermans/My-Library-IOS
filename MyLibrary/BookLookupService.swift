import Foundation
import Security

struct BookMetadata {
    var title: String
    var author: String
    var isbn: String
    var genre: String
    var notes: String
    var coverURL: String
    var publishedYear: Int?
    var exactISBNMatch: Bool
    var resultCount: Int
    var providerWarnings: [String]
}

enum BookLookupError: LocalizedError {
    case emptyQuery
    case providersUnavailable([String])
    case noResults([String])

    var errorDescription: String? {
        switch self {
        case .emptyQuery:
            return AppLocalization.string("Enter a book title, keyword, or ISBN first.")
        case let .providersUnavailable(failures):
            return AppLocalization.format(
                "All book catalog lookups failed: %@. You can still enter the details manually.",
                failures.joined(separator: " ")
            )
        case let .noResults(failures):
            if failures.isEmpty {
                return AppLocalization.string("No matching book was found. You can still add it by hand.")
            } else {
                return AppLocalization.format(
                    "No matching book was found. %@ You can still add it by hand.",
                    failures.joined(separator: " ")
                )
            }
        }
    }
}

struct BookLookupService {
    private let apiKey: String?
    private let session: URLSession

    init(apiKey: String? = nil, session: URLSession = .shared) {
        let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiKey = trimmedKey?.isEmpty == false ? trimmedKey : nil
        self.session = session
    }

    func search(_ query: String) async throws -> BookMetadata {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { throw BookLookupError.emptyQuery }

        let requestedISBN = Self.normalizedISBN(trimmedQuery)
        async let googleBooks = capture(.googleBooks) {
            try await self.searchGoogleBooks(trimmedQuery, requestedISBN: requestedISBN)
        }

        if let requestedISBN {
            async let openLibrary = capture(.openLibrary) {
                try await self.searchOpenLibrary(requestedISBN)
            }
            async let nationalLibrary = capture(.nationalLibraryOfPoland) {
                try await self.searchNationalLibraryOfPoland(requestedISBN)
            }
            let outcomes = try await (googleBooks, openLibrary, nationalLibrary)
            let outcomesToUse = apiKey == nil
                ? [outcomes.1, outcomes.2]
                : [outcomes.0, outcomes.1, outcomes.2]
            return try metadata(
                from: outcomesToUse,
                requestedISBN: requestedISBN
            )
        }

        return try metadata(from: [try await googleBooks], requestedISBN: nil)
    }

    private func capture(
        _ provider: BookProvider,
        operation: () async throws -> BookProviderResponse
    ) async throws -> BookProviderOutcome {
        do {
            return .success(try await operation())
        } catch {
            if Task.isCancelled || error is CancellationError {
                throw CancellationError()
            }
            return .failure(provider: provider, message: error.localizedDescription)
        }
    }

    private func searchGoogleBooks(
        _ query: String,
        requestedISBN: String?
    ) async throws -> BookProviderResponse {
        guard let apiKey else { throw BookProviderError.missingGoogleBooksAPIKey }
        var components = URLComponents(string: "https://www.googleapis.com/books/v1/volumes")
        let queryItems = [
            URLQueryItem(name: "q", value: requestedISBN.map { "isbn:\($0)" } ?? query),
            URLQueryItem(name: "maxResults", value: "5"),
            URLQueryItem(name: "key", value: apiKey)
        ]
        components?.queryItems = queryItems
        guard let url = components?.url else {
            throw BookProviderError.invalidResponse(.googleBooks)
        }

        let response: GoogleBooksResponse = try await fetchJSON(url, provider: .googleBooks)
        let records = (response.items ?? []).compactMap { item -> BookRecord? in
            let volume = item.volumeInfo
            let identifiers = (volume.industryIdentifiers ?? [])
                .compactMap { Self.normalizedISBN($0.identifier) == nil ? nil : $0.identifier }
            guard let isbn = Self.preferredISBN(from: identifiers, requestedISBN: requestedISBN) else {
                return nil
            }
            return BookRecord(
                title: volume.title,
                author: volume.authors?.joined(separator: ", ") ?? "",
                isbn: isbn,
                identifiers: identifiers,
                genre: volume.categories?.first ?? "",
                notes: volume.description ?? "",
                coverURL: volume.imageLinks?.thumbnail?
                    .replacingOccurrences(of: "http://", with: "https://") ?? "",
                publishedYear: volume.publishedDate.flatMap { Int($0.prefix(4)) },
                editionVerified: true
            )
        }
        return BookProviderResponse(
            provider: .googleBooks,
            records: records,
            reportedCount: max(records.count, response.totalItems ?? 0)
        )
    }

    private func searchOpenLibrary(_ requestedISBN: String) async throws -> BookProviderResponse {
        var components = URLComponents(string: "https://openlibrary.org/search.json")
        components?.queryItems = [
            URLQueryItem(name: "isbn", value: requestedISBN),
            URLQueryItem(name: "fields", value: "title,author_name,isbn,first_publish_year,subject,cover_i"),
            URLQueryItem(name: "limit", value: "10")
        ]
        guard let url = components?.url else {
            throw BookProviderError.invalidResponse(.openLibrary)
        }
        var request = URLRequest(url: url)
        request.setValue("My Library iOS", forHTTPHeaderField: "User-Agent")
        let response: OpenLibraryResponse = try await fetchJSON(
            url,
            provider: .openLibrary,
            request: request
        )
        let records = response.docs.compactMap { document -> BookRecord? in
            guard let title = document.title,
                  let preferredISBN = Self.preferredISBN(
                    from: document.isbn ?? [],
                    requestedISBN: requestedISBN
                  ) else {
                return nil
            }
            let coverURL = document.coverID.map {
                "https://covers.openlibrary.org/b/id/\($0)-M.jpg?default=false"
            } ?? ""
            return BookRecord(
                title: title,
                author: document.authors?.joined(separator: ", ") ?? "",
                isbn: preferredISBN,
                identifiers: document.isbn ?? [],
                genre: document.subjects?.first ?? "",
                notes: "",
                coverURL: coverURL,
                publishedYear: nil,
                editionVerified: false
            )
        }
        return BookProviderResponse(
            provider: .openLibrary,
            records: records,
            reportedCount: max(records.count, response.numberFound ?? 0)
        )
    }

    private func searchNationalLibraryOfPoland(_ requestedISBN: String) async throws -> BookProviderResponse {
        var components = URLComponents(string: "https://data.bn.org.pl/api/institutions/bibs.json")
        components?.queryItems = [
            URLQueryItem(name: "isbnIssn", value: requestedISBN),
            URLQueryItem(name: "limit", value: "10")
        ]
        guard let url = components?.url else {
            throw BookProviderError.invalidResponse(.nationalLibraryOfPoland)
        }
        let response: NationalLibraryOfPolandResponse = try await fetchJSON(
            url,
            provider: .nationalLibraryOfPoland
        )
        let records = response.bibs.compactMap { bib -> BookRecord? in
            let identifiers = bib.marc?.fields.flatMap { field in
                field.isbn?.subfields.compactMap(\.value) ?? []
            } ?? []
            guard let title = bib.title,
                  let preferredISBN = Self.preferredISBN(
                    from: identifiers,
                    requestedISBN: requestedISBN
                  ) else {
                return nil
            }
            return BookRecord(
                title: title,
                author: bib.author ?? "",
                isbn: preferredISBN,
                identifiers: identifiers,
                genre: bib.genre ?? "",
                notes: "",
                coverURL: "",
                publishedYear: bib.publicationYear.flatMap(Int.init),
                editionVerified: true
            )
        }
        return BookProviderResponse(
            provider: .nationalLibraryOfPoland,
            records: records,
            reportedCount: max(records.count, response.bibs.count)
        )
    }

    private func fetchJSON<Response: Decodable>(
        _ url: URL,
        provider: BookProvider,
        request: URLRequest? = nil
    ) async throws -> Response {
        var request = request ?? URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if Task.isCancelled || error is CancellationError {
                throw CancellationError()
            }
            throw BookProviderError.network(provider)
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw BookProviderError.invalidResponse(provider)
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw BookProviderError.http(provider, httpResponse.statusCode)
        }
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw BookProviderError.invalidResponse(provider)
        }
    }

    private func metadata(
        from outcomes: [BookProviderOutcome],
        requestedISBN: String?
    ) throws -> BookMetadata {
        var responses: [BookProviderResponse] = []
        var failures: [String] = []
        for outcome in outcomes {
            switch outcome {
            case let .success(response):
                responses.append(response)
            case let .failure(provider, message):
                failures.append(AppLocalization.format(
                    "%@ lookup failed: %@.",
                    provider.displayName,
                    message
                ))
            }
        }
        guard !responses.isEmpty else {
            throw BookLookupError.providersUnavailable(failures)
        }

        var candidates: [BookCandidate] = []
        var conflictingTitles = false
        for response in responses.sorted(by: { $0.provider.order < $1.provider.order }) {
            for record in response.records {
                guard let identity = Self.identity(for: record, requestedISBN: requestedISBN) else {
                    continue
                }
                if let index = candidates.firstIndex(where: { $0.identity == identity }) {
                    if candidates[index].record.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        .caseInsensitiveCompare(record.title.trimmingCharacters(in: .whitespacesAndNewlines)) != .orderedSame {
                        conflictingTitles = true
                    }
                    candidates[index].record.merge(record)
                } else {
                    candidates.append(BookCandidate(identity: identity, record: record))
                }
            }
        }
        guard let fallbackCandidate = candidates.first else {
            throw BookLookupError.noResults(failures)
        }
        let selectedCandidate = requestedISBN.flatMap { requestedISBN in
            candidates.first { Self.matches($0.record, isbn: requestedISBN) }
        } ?? fallbackCandidate
        let record = selectedCandidate.record
        let reportedCount = responses.map(\.reportedCount).max() ?? 0
        return BookMetadata(
            title: record.title,
            author: record.author,
            isbn: record.isbn,
            genre: record.genre,
            notes: record.notes,
            coverURL: record.coverURL,
            publishedYear: record.publishedYear,
            exactISBNMatch: (requestedISBN.map { Self.matches(record, isbn: $0) } ?? false)
                && record.editionVerified && failures.isEmpty,
            resultCount: max(candidates.count, reportedCount, conflictingTitles ? 2 : 0),
            providerWarnings: failures
        )
    }

    private static func identity(for record: BookRecord, requestedISBN: String?) -> String? {
        let identifiers = record.identifiers.compactMap(Self.canonicalISBN)
        if let requestedISBN,
           let requestedCanonicalISBN = canonicalISBN(requestedISBN),
           identifiers.contains(requestedCanonicalISBN) {
            return requestedCanonicalISBN
        }
        return identifiers.sorted().first
    }

    private static func matches(_ record: BookRecord, isbn: String) -> Bool {
        guard let canonicalISBN = canonicalISBN(isbn) else { return false }
        return record.identifiers.contains { canonicalISBN == Self.canonicalISBN($0) }
    }

    private static func preferredISBN(from identifiers: [String], requestedISBN: String?) -> String? {
        let validIdentifiers = identifiers.filter { normalizedISBN($0) != nil }
        guard !validIdentifiers.isEmpty else {
            return nil
        }
        if let requestedISBN,
           let exactIdentifier = validIdentifiers.first(where: {
               canonicalISBN($0) == canonicalISBN(requestedISBN)
           }) {
            return exactIdentifier
        }
        return validIdentifiers.first(where: { normalizedISBN($0)?.count == 13 })
            ?? validIdentifiers.first
    }

    static func normalizedISBN(_ value: String) -> String? {
        var normalized = ""
        for scalar in value.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars {
            switch scalar.value {
            case 48...57:
                normalized.unicodeScalars.append(scalar)
            case 45, 32, 9, 10, 13:
                continue
            case 88, 120:
                normalized.append("X")
            default:
                return nil
            }
        }

        let bytes = Array(normalized.utf8)
        if bytes.count == 10 {
            guard bytes.dropLast().allSatisfy({ (48...57).contains($0) }),
                  (48...57).contains(bytes[9]) || bytes[9] == 88 else {
                return nil
            }
            let checksum = bytes.enumerated().reduce(0) { total, pair in
                let value = pair.element == 88 ? 10 : Int(pair.element - 48)
                return total + value * (10 - pair.offset)
            }
            return checksum.isMultiple(of: 11) ? normalized : nil
        }
        if bytes.count == 13,
           (normalized.hasPrefix("978") || normalized.hasPrefix("979")),
           bytes.allSatisfy({ (48...57).contains($0) }) {
            let checksum = bytes.enumerated().reduce(0) { total, pair in
                total + Int(pair.element - 48) * (pair.offset.isMultiple(of: 2) ? 1 : 3)
            }
            return checksum.isMultiple(of: 10) ? normalized : nil
        }
        return nil
    }

    static func canonicalISBN(_ value: String) -> String? {
        guard let isbn = normalizedISBN(value) else { return nil }
        guard isbn.count == 10 else { return isbn }
        let isbn13Prefix = "978" + String(isbn.prefix(9))
        let weightedSum = isbn13Prefix.utf8.enumerated().reduce(0) { total, pair in
            total + Int(pair.element - 48) * (pair.offset.isMultiple(of: 2) ? 1 : 3)
        }
        let checkDigit = (10 - weightedSum % 10) % 10
        return isbn13Prefix + String(checkDigit)
    }
}

private enum BookProvider {
    case googleBooks
    case openLibrary
    case nationalLibraryOfPoland

    var displayName: String {
        switch self {
        case .googleBooks: "Google Books"
        case .openLibrary: "Open Library"
        case .nationalLibraryOfPoland: "data.bn"
        }
    }

    var order: Int {
        switch self {
        case .googleBooks: 0
        case .openLibrary: 1
        case .nationalLibraryOfPoland: 2
        }
    }
}

private enum BookProviderOutcome {
    case success(BookProviderResponse)
    case failure(provider: BookProvider, message: String)
}

private struct BookProviderResponse {
    let provider: BookProvider
    let records: [BookRecord]
    let reportedCount: Int
}

private struct BookCandidate {
    let identity: String
    var record: BookRecord
}

private struct BookRecord {
    var title: String
    var author: String
    var isbn: String
    var identifiers: [String]
    var genre: String
    var notes: String
    var coverURL: String
    var publishedYear: Int?
    var editionVerified: Bool

    mutating func merge(_ other: BookRecord) {
        let newIdentifiers = other.identifiers.filter { !identifiers.contains($0) }
        identifiers.append(contentsOf: newIdentifiers)
        if title.isEmpty { title = other.title }
        if author.isEmpty { author = other.author }
        if genre.isEmpty { genre = other.genre }
        if notes.isEmpty { notes = other.notes }
        if coverURL.isEmpty { coverURL = other.coverURL }
        if publishedYear == nil { publishedYear = other.publishedYear }
        editionVerified = editionVerified || other.editionVerified
        if BookLookupService.normalizedISBN(isbn) == nil { isbn = other.isbn }
    }
}

private enum BookProviderError: LocalizedError {
    case missingGoogleBooksAPIKey
    case invalidResponse(BookProvider)
    case http(BookProvider, Int)
    case network(BookProvider)

    var errorDescription: String? {
        switch self {
        case .missingGoogleBooksAPIKey:
            AppLocalization.string("A Google Books API key is required for this catalog.")
        case let .invalidResponse(provider):
            AppLocalization.format("%@ returned an unexpected response.", provider.displayName)
        case let .http(provider, status):
            AppLocalization.format("%@ returned HTTP %lld.", provider.displayName, Int64(status))
        case let .network(provider):
            AppLocalization.format("%@ could not be reached.", provider.displayName)
        }
    }
}

enum GoogleBooksCredentialStore {
    private static let service = Bundle.main.bundleIdentifier ?? "com.example.MyLibrary"
    private static let account = "google-books-api-key"

    static func load() throws -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw GoogleBooksCredentialError.keychain(status)
        }
        guard let data = result as? Data,
              let apiKey = String(data: data, encoding: .utf8) else {
            throw GoogleBooksCredentialError.invalidStoredKey
        }
        return apiKey
    }

    static func save(_ apiKey: String) throws {
        let data = Data(apiKey.utf8)
        let attributes: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var newItem = baseQuery
            newItem[kSecValueData as String] = data
            newItem[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let addStatus = SecItemAdd(newItem as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw GoogleBooksCredentialError.keychain(addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw GoogleBooksCredentialError.keychain(updateStatus)
        }
    }

    static func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw GoogleBooksCredentialError.keychain(status)
        }
    }

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }
}

private enum GoogleBooksCredentialError: LocalizedError {
    case keychain(OSStatus)
    case invalidStoredKey

    var errorDescription: String? {
        switch self {
        case let .keychain(status):
            AppLocalization.format("Could not securely access the Google Books API key in Keychain (error %lld).", Int64(status))
        case .invalidStoredKey:
            AppLocalization.string("The saved Google Books API key could not be decoded. Remove it and enter it again.")
        }
    }
}

private struct GoogleBooksResponse: Decodable {
    var items: [Volume]?
    var totalItems: Int?

    struct Volume: Decodable {
        var volumeInfo: VolumeInfo
    }

    struct VolumeInfo: Decodable {
        var title: String
        var authors: [String]?
        var description: String?
        var categories: [String]?
        var publishedDate: String?
        var industryIdentifiers: [Identifier]?
        var imageLinks: ImageLinks?
    }

    struct Identifier: Decodable {
        var type: String
        var identifier: String
    }

    struct ImageLinks: Decodable {
        var thumbnail: String?
    }
}

private struct OpenLibraryResponse: Decodable {
    var numberFound: Int?
    var docs: [Document]

    enum CodingKeys: String, CodingKey {
        case docs
        case numberFound = "numFound"
    }

    struct Document: Decodable {
        var title: String?
        var authors: [String]?
        var isbn: [String]?
        var firstPublishYear: Int?
        var subjects: [String]?
        var coverID: Int?

        enum CodingKeys: String, CodingKey {
            case title
            case isbn
            case authors = "author_name"
            case firstPublishYear = "first_publish_year"
            case subjects = "subject"
            case coverID = "cover_i"
        }
    }
}

private struct NationalLibraryOfPolandResponse: Decodable {
    var bibs: [BibliographicRecord]

    struct BibliographicRecord: Decodable {
        var title: String?
        var author: String?
        var genre: String?
        var publicationYear: String?
        var marc: MARC?
    }

    struct MARC: Decodable {
        var fields: [Field]
    }

    struct Field: Decodable {
        var isbn: ISBNField?

        enum CodingKeys: String, CodingKey {
            case isbn = "020"
        }
    }

    struct ISBNField: Decodable {
        var subfields: [Subfield]
    }

    struct Subfield: Decodable {
        var value: String?

        enum CodingKeys: String, CodingKey {
            case value = "a"
        }
    }
}
