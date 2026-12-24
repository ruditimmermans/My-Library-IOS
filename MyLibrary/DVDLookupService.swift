import Foundation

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
        guard let product = barcodeResponse.items?.first,
              !product.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DVDLookupError.barcodeNotFound
        }
        return DVDBarcodeProduct(
            title: product.title,
            artworkURL: product.images?.first?.replacingOccurrences(
                of: "http://",
                with: "https://"
            )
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
    }
}
