import Foundation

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
}

enum BookLookupError: LocalizedError {
    case emptyQuery
    case invalidResponse
    case noResults

    var errorDescription: String? {
        switch self {
        case .emptyQuery:
            AppLocalization.string("Enter a book title, keyword, or ISBN first.")
        case .invalidResponse:
            AppLocalization.string("The book service returned an unexpected response. Try again or enter the details manually.")
        case .noResults:
            AppLocalization.string("No matching book was found. You can still add it by hand.")
        }
    }
}

struct BookLookupService {
    func search(_ query: String) async throws -> BookMetadata {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { throw BookLookupError.emptyQuery }

        var components = URLComponents(string: "https://www.googleapis.com/books/v1/volumes")
        let requestedISBN = Self.normalizedISBN(trimmedQuery)
        components?.queryItems = [
            URLQueryItem(name: "q", value: requestedISBN.map { "isbn:\($0)" } ?? trimmedQuery),
            URLQueryItem(name: "maxResults", value: "5")
        ]
        guard let url = components?.url else { throw BookLookupError.invalidResponse }

        let (data, response) = try await URLSession.shared.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw BookLookupError.invalidResponse
        }

        let result = try JSONDecoder().decode(GoogleBooksResponse.self, from: data)
        guard let items = result.items, !items.isEmpty else {
            throw BookLookupError.noResults
        }
        let selectedVolume = requestedISBN.flatMap { requestedISBN in
            items.first { item in
                item.volumeInfo.industryIdentifiers?.contains {
                    Self.normalizedISBN($0.identifier) == requestedISBN
                } ?? false
            }?.volumeInfo
        } ?? items.first?.volumeInfo
        guard let volume = selectedVolume else { throw BookLookupError.noResults }

        let identifiers = volume.industryIdentifiers ?? []
        let normalizedIdentifiers = identifiers.compactMap { Self.normalizedISBN($0.identifier) }
        guard let isbn = identifiers.first(where: {
            $0.type == "ISBN_13" && Self.normalizedISBN($0.identifier) != nil
        })?.identifier
            ?? identifiers.first(where: {
                $0.type == "ISBN_10" && Self.normalizedISBN($0.identifier) != nil
            })?.identifier else {
            throw BookLookupError.noResults
        }
        let year = volume.publishedDate.flatMap { value -> Int? in
            Int(value.prefix(4))
        }

        return BookMetadata(
            title: volume.title,
            author: volume.authors?.joined(separator: ", ") ?? "",
            isbn: isbn,
            genre: volume.categories?.first ?? "",
            notes: volume.description ?? "",
            coverURL: volume.imageLinks?.thumbnail?
                .replacingOccurrences(of: "http://", with: "https://") ?? "",
            publishedYear: year,
            exactISBNMatch: requestedISBN.map(normalizedIdentifiers.contains) ?? false,
            resultCount: max(items.count, result.totalItems ?? 0)
        )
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
        if bytes.count == 13, bytes.allSatisfy({ (48...57).contains($0) }) {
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
