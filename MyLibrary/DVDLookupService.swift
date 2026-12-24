import Foundation
import UIKit

struct DVDSearchResult: Decodable, Identifiable {
    let id: Int
    let title: String
    let overview: String?
    let releaseDate: String?
    let posterPath: String?

    var year: Int? {
        releaseDate.flatMap { Int($0.prefix(4)) }
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case overview
        case releaseDate = "release_date"
        case posterPath = "poster_path"
    }
}

struct DVDBarcodeProduct {
    let title: String
    let artworkURL: String?
    let exactBarcodeMatch: Bool
    let resultCount: Int
}

struct DVDMetadata {
    let title: String
    let director: String
    let year: Int?
    let synopsis: String
    let runtimeMinutes: Int?
    let genre: String
    let artworkURL: String?
}

enum CoverImageError: LocalizedError {
    case invalidURL
    case invalidResponse
    case providerStatus(Int)
    case tooLarge
    case unsupportedImage
    case invalidImage
    case storageFailure

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            AppLocalization.string("The DVD cover URL is invalid or insecure.")
        case .invalidResponse:
            AppLocalization.string("The DVD cover service returned an invalid response.")
        case let .providerStatus(status):
            AppLocalization.format("The DVD cover service returned HTTP %lld.", Int64(status))
        case .tooLarge:
            AppLocalization.string("The DVD cover image is too large to save.")
        case .unsupportedImage:
            AppLocalization.string("The DVD cover service did not return a supported image.")
        case .invalidImage:
            AppLocalization.string("The downloaded DVD cover is not a valid image.")
        case .storageFailure:
            AppLocalization.string("The DVD cover could not be saved on this device.")
        }
    }
}

enum CoverImageStore {
    private static let referencePrefix = "local-cover:"
    private static let maximumImageBytes = 10 * 1024 * 1024
    private static let supportedExtensions = ["jpg", "png", "gif", "webp", "heic", "heif", "tiff"]

    static func download(from rawURL: String) async throws -> String {
        guard let url = secureRemoteURL(from: rawURL) else {
            throw CoverImageError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              secureRemoteURL(from: httpResponse.url?.absoluteString ?? "") != nil else {
            throw CoverImageError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw CoverImageError.providerStatus(httpResponse.statusCode)
        }
        if httpResponse.expectedContentLength > Int64(maximumImageBytes) {
            throw CoverImageError.tooLarge
        }

        guard let mimeType = httpResponse.mimeType?.lowercased(),
              let fileExtension = supportedExtension(for: mimeType) else {
            throw CoverImageError.unsupportedImage
        }
        var data = Data()
        if httpResponse.expectedContentLength > 0 {
            data.reserveCapacity(Int(httpResponse.expectedContentLength))
        }
        for try await byte in bytes {
            guard data.count < maximumImageBytes else {
                throw CoverImageError.tooLarge
            }
            data.append(byte)
        }
        guard UIImage(data: data) != nil else {
            throw CoverImageError.invalidImage
        }
        guard let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            throw CoverImageError.storageFailure
        }

        let directory = applicationSupport.appendingPathComponent("CoverImages", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let fileName = "\(UUID().uuidString).\(fileExtension)"
            try data.write(to: directory.appendingPathComponent(fileName), options: .atomic)
            return referencePrefix + fileName
        } catch {
            throw CoverImageError.storageFailure
        }
    }

    static func image(for reference: String) -> UIImage? {
        guard reference.hasPrefix(referencePrefix) else { return nil }
        let fileName = String(reference.dropFirst(referencePrefix.count))
        guard isSafeFileName(fileName),
              let applicationSupport = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
              ).first else {
            return nil
        }
        return UIImage(contentsOfFile: applicationSupport
            .appendingPathComponent("CoverImages", isDirectory: true)
            .appendingPathComponent(fileName)
            .path)
    }

    static func remoteURL(from reference: String) -> URL? {
        guard !reference.hasPrefix(referencePrefix) else { return nil }
        return secureRemoteURL(from: reference)
    }

    static func isStoredReference(_ reference: String) -> Bool {
        guard reference.hasPrefix(referencePrefix) else { return false }
        return isSafeFileName(String(reference.dropFirst(referencePrefix.count)))
    }

    private static func secureRemoteURL(from value: String) -> URL? {
        guard let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              components.host?.isEmpty == false,
              components.user == nil,
              components.password == nil else {
            return nil
        }
        return components.url
    }

    private static func isSafeFileName(_ fileName: String) -> Bool {
        guard !fileName.isEmpty,
              !fileName.contains("/"),
              !fileName.contains("\\") else {
            return false
        }
        let fileExtension = URL(fileURLWithPath: fileName).pathExtension.lowercased()
        return supportedExtensions.contains(fileExtension)
    }

    private static func supportedExtension(for mimeType: String) -> String? {
        switch mimeType {
        case "image/jpeg": "jpg"
        case "image/png": "png"
        case "image/gif": "gif"
        case "image/webp": "webp"
        case "image/heic": "heic"
        case "image/heif": "heif"
        case "image/tiff": "tiff"
        default: nil
        }
    }
}

enum DVDLookupError: LocalizedError {
    case emptyQuery
    case missingToken
    case invalidBarcode
    case barcodeNotFound
    case noMovieMatches(String)
    case barcodeLimitReached
    case tmdbLimitReached
    case invalidToken
    case providerStatus(Int)

    var errorDescription: String? {
        switch self {
        case .emptyQuery:
            AppLocalization.string("Enter a DVD title or keywords first.")
        case .missingToken:
            AppLocalization.string("Add your TMDB API Read Access Token to search movie metadata. Barcode product lookup works without it.")
        case .invalidBarcode:
            AppLocalization.string("Enter an 8-, 12-, 13-, or 14-digit UPC/EAN barcode. Spaces, hyphens, and parentheses are ignored.")
        case .barcodeNotFound:
            AppLocalization.string("No product matched this UPC/EAN barcode.")
        case let .noMovieMatches(query):
            AppLocalization.format("TMDB did not find a movie matching “%@”. Try another title or enter the details manually.", query)
        case .barcodeLimitReached:
            AppLocalization.string("The barcode service has reached its daily free limit. Try a title search or try again tomorrow.")
        case .tmdbLimitReached:
            AppLocalization.string("TMDB is temporarily rate-limiting requests. Try again shortly.")
        case .invalidToken:
            AppLocalization.string("TMDB rejected the token. Check the API Read Access Token in the DVD lookup form.")
        case let .providerStatus(status):
            AppLocalization.format("The metadata service returned HTTP %lld. Try again or enter the DVD details manually.", Int64(status))
        }
    }
}

struct DVDLookupService {
    private let accessToken: String?
    private let decoder = JSONDecoder()

    init(accessToken: String? = nil) {
        let trimmedToken = accessToken?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.accessToken = trimmedToken?.isEmpty == false ? trimmedToken : nil
    }

    func searchMovies(query: String) async throws -> [DVDSearchResult] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { throw DVDLookupError.emptyQuery }
        let results = try await fetchMovieMatches(for: trimmedQuery)
        guard !results.isEmpty else {
            throw DVDLookupError.noMovieMatches(trimmedQuery)
        }
        return results
    }

    static func normalizeBarcode(_ barcode: String) throws -> String {
        let value = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowedCharacters = CharacterSet(charactersIn: "0123456789-()")
            .union(.whitespacesAndNewlines)
        guard !value.isEmpty,
              value.unicodeScalars.allSatisfy({ allowedCharacters.contains($0) }) else {
            throw DVDLookupError.invalidBarcode
        }

        var normalizedCode = ""
        for scalar in value.unicodeScalars where (48...57).contains(scalar.value) {
            normalizedCode.unicodeScalars.append(scalar)
        }
        guard [8, 12, 13, 14].contains(normalizedCode.count) else {
            throw DVDLookupError.invalidBarcode
        }
        return normalizedCode
    }

    static func canonicalBarcode(_ barcode: String) -> String? {
        guard let normalized = try? normalizeBarcode(barcode) else { return nil }
        if normalized.count == 12 {
            return "0" + normalized
        }
        return normalized
    }

    func searchByBarcode(_ barcode: String) async throws -> DVDBarcodeProduct {
        let normalizedCode = try Self.normalizeBarcode(barcode)

        var components = URLComponents(string: "https://api.upcitemdb.com/prod/trial/lookup")
        components?.queryItems = [URLQueryItem(name: "upc", value: normalizedCode)]
        guard let url = components?.url else { throw DVDLookupError.providerStatus(-1) }

        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DVDLookupError.providerStatus(-1)
        }
        if httpResponse.statusCode == 404 {
            throw DVDLookupError.barcodeNotFound
        }
        if httpResponse.statusCode == 429 {
            throw DVDLookupError.barcodeLimitReached
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw DVDLookupError.providerStatus(httpResponse.statusCode)
        }

        let barcodeResponse = try decoder.decode(UPCItemResponse.self, from: data)
        guard let products = barcodeResponse.items,
              let product = products.first,
              !product.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DVDLookupError.barcodeNotFound
        }
        let exactBarcodeMatch = products.count == 1 && [product.upc, product.ean]
            .compactMap { $0 }
            .contains { Self.canonicalBarcode($0) == Self.canonicalBarcode(normalizedCode) }
        return DVDBarcodeProduct(
            title: product.title,
            artworkURL: product.images?.first?.replacingOccurrences(
                of: "http://",
                with: "https://"
            ),
            exactBarcodeMatch: exactBarcodeMatch,
            resultCount: products.count
        )
    }

    func details(
        for result: DVDSearchResult,
        fallbackArtworkURL: String? = nil
    ) async throws -> DVDMetadata {
        guard let url = URL(string: "https://api.themoviedb.org/3/movie/\(result.id)") else {
            throw DVDLookupError.providerStatus(-1)
        }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "append_to_response", value: "credits"),
            URLQueryItem(name: "language", value: tmdbLanguageCode)
        ]
        guard let requestURL = components?.url else {
            throw DVDLookupError.providerStatus(-1)
        }

        let movie: TMDBMovieDetails = try await tmdbRequest(requestURL)
        let directors = (movie.credits?.crew ?? [])
            .filter { $0.job.localizedCaseInsensitiveCompare("Director") == .orderedSame }
            .map(\.name)
        let artworkURL: String?
        if let posterPath = movie.posterPath {
            artworkURL = Self.posterURL(for: posterPath)
        } else {
            artworkURL = fallbackArtworkURL
        }

        return DVDMetadata(
            title: movie.title ?? result.title,
            director: directors.joined(separator: ", "),
            year: movie.releaseDate.flatMap { Int($0.prefix(4)) } ?? result.year,
            synopsis: movie.overview ?? result.overview ?? "",
            runtimeMinutes: movie.runtime,
            genre: movie.genres?.map(\.name).joined(separator: ", ") ?? "",
            artworkURL: artworkURL
        )
    }

    private func fetchMovieMatches(for query: String) async throws -> [DVDSearchResult] {
        var components = URLComponents(string: "https://api.themoviedb.org/3/search/movie")
        components?.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "language", value: tmdbLanguageCode),
            URLQueryItem(name: "include_adult", value: "false"),
            URLQueryItem(name: "page", value: "1")
        ]
        guard let url = components?.url else { throw DVDLookupError.providerStatus(-1) }
        let response: TMDBSearchResponse = try await tmdbRequest(url)
        return Array((response.results ?? []).prefix(8))
    }

    private var tmdbLanguageCode: String {
        Bundle.main.preferredLocalizations.first?.hasPrefix("nl") == true ? "nl-NL" : "en-US"
    }

    private func tmdbRequest<Response: Decodable>(_ url: URL) async throws -> Response {
        guard let accessToken else { throw DVDLookupError.missingToken }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DVDLookupError.providerStatus(-1)
        }

        if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
            throw DVDLookupError.invalidToken
        }
        if httpResponse.statusCode == 429 {
            throw DVDLookupError.tmdbLimitReached
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw DVDLookupError.providerStatus(httpResponse.statusCode)
        }
        return try decoder.decode(Response.self, from: data)
    }

    private static func posterURL(for path: String) -> String? {
        "https://image.tmdb.org/t/p/w500\(path)"
    }
}

private struct TMDBSearchResponse: Decodable {
    var results: [DVDSearchResult]?
}

private struct TMDBMovieDetails: Decodable {
    var title: String?
    var overview: String?
    var releaseDate: String?
    var runtime: Int?
    var posterPath: String?
    var genres: [Genre]?
    var credits: Credits?

    enum CodingKeys: String, CodingKey {
        case title
        case overview
        case runtime
        case genres
        case credits
        case releaseDate = "release_date"
        case posterPath = "poster_path"
    }

    struct Genre: Decodable {
        var name: String
    }

    struct Credits: Decodable {
        var crew: [Crew]?
    }

    struct Crew: Decodable {
        var job: String
        var name: String
    }
}

private struct UPCItemResponse: Decodable {
    var items: [Product]?

    struct Product: Decodable {
        var title: String
        var images: [String]?
        var upc: String?
        var ean: String?
    }
}
