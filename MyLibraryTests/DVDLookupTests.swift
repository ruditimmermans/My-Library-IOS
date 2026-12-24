import Foundation

enum DVDLookupTests {
    static func run() async throws {
        let normalized = try DVDLookupService.normalizeBarcode("(012) 345-678905")
        precondition(normalized == "012345678905")
        precondition(DVDLookupService.canonicalBarcode("012345678905") == "0012345678905")
        precondition(CoverURLPolicy.secureRemoteURL(from: "https://image.tmdb.org/t/p/w500/poster.jpg") == nil)
        precondition(CoverURLPolicy.secureRemoteURL(from: "https://image.tmdb.org.example.com/cover.jpg") != nil)
        precondition(CoverURLPolicy.secureRemoteURL(from: "http://example.org/cover.jpg") == nil)
        do {
            _ = try DVDLookupService.normalizeBarcode("12345A789012")
            preconditionFailure("Invalid barcode accepted")
        } catch DVDLookupError.invalidBarcode {
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let service = DVDLookupService(session: URLSession(configuration: config))
        StubProtocol.responses = [
            "api.upcitemdb.com": (200, """
            {"items":[{"title":"Movie","upc":"012345678905","ean":"0012345678905","images":["https://example.org/cover.jpg"]}]}
            """)
        ]
        let product = try await service.searchByBarcode("012345678905")
        precondition(product.title == "Movie" && product.exactBarcodeMatch && product.resultCount == 1)
        precondition(product.artworkURL == "https://example.org/cover.jpg")

        StubProtocol.responses["api.upcitemdb.com"] = (200, """
        {"items":[{"title":"Movie","upc":"111111111111"}]}
        """)
        let mismatch = try await service.searchByBarcode("012345678905")
        precondition(!mismatch.exactBarcodeMatch)

        StubProtocol.responses["api.upcitemdb.com"] = (200, """
        {"items":[{"title":"Movie","upc":"012345678905"},{"title":"Other","upc":"012345678905"}]}
        """)
        let ambiguous = try await service.searchByBarcode("012345678905")
        precondition(!ambiguous.exactBarcodeMatch && ambiguous.resultCount == 2)

        StubProtocol.responses["api.upcitemdb.com"] = (429, "")
        do {
            _ = try await service.searchByBarcode("012345678905")
            preconditionFailure("Rate limit not reported")
        } catch DVDLookupError.barcodeLimitReached {
        }
        StubProtocol.responses["api.upcitemdb.com"] = (200, "not json")
        do {
            _ = try await service.searchByBarcode("012345678905")
            preconditionFailure("Invalid provider response not reported")
        } catch DVDLookupError.invalidResponse {
        }
        print("DVD barcode lookup tests passed")
    }
}
