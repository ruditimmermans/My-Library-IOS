import Foundation

struct BookMetadata {
    var title: String
    var author: String
    var isbn: String
    var genre: String
    var notes: String
    var coverURL: String
    var publishedYear: Int?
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
        let compactISBN = trimmedQuery.filter(\.isNumber)
        let looksLikeISBN = compactISBN.count == 10 || compactISBN.count == 13
        components?.queryItems = [
            URLQueryItem(name: "q", value: looksLikeISBN ? "isbn:\(compactISBN)" : trimmedQuery),
            URLQueryItem(name: "maxResults", value: "1")
        ]
        guard let url = components?.url else { throw BookLookupError.invalidResponse }

        let (data, response) = try await URLSession.shared.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw BookLookupError.invalidResponse
        }

        let result = try JSONDecoder().decode(GoogleBooksResponse.self, from: data)
        guard let volume = result.items?.first?.volumeInfo else {
            throw BookLookupError.noResults
        }

        let identifiers = volume.industryIdentifiers ?? []
        let isbn = identifiers.first(where: { $0.type == "ISBN_13" })?.identifier
            ?? identifiers.first(where: { $0.type == "ISBN_10" })?.identifier
            ?? (looksLikeISBN ? compactISBN : "")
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
            publishedYear: year
        )
    }
}

private struct GoogleBooksResponse: Decodable {
    var items: [Volume]?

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
