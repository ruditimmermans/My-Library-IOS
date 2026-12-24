import Foundation

final class StubProtocol: URLProtocol {
    static var responses: [String: (Int, String)] = [:]
    static var barcodeResponses: [String: (Int, String)] = [:]
    static var requestedBarcodes: [String] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let barcode = host == "api.upcitemdb.com"
            ? URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "upc" })?.value
            : nil
        if let barcode { Self.requestedBarcodes.append(barcode) }
        guard let (status, body) = barcode.flatMap({ Self.barcodeResponses[$0] }) ?? Self.responses[host] else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@main
private struct BookLookupTests {
    static func main() async throws {
        precondition(BookLookupService.normalizedISBN("0-14-032872-6") == "0140328726")
        precondition(BookLookupService.canonicalISBN("0140328726") == "9780140328721")
        precondition(BookLookupService.normalizedISBN("9780140328722") == nil)
        precondition(BookLookupService.normalizedISBN("4006381333931") == nil)

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let service = BookLookupService(apiKey: "test-key", session: URLSession(configuration: config))
        let google = """
        {"totalItems":1,"items":[{"volumeInfo":{"title":"Fantastic Mr Fox","industryIdentifiers":[{"type":"ISBN_10","identifier":"0140328726"}]}}]}
        """
        let open = """
        {"numFound":1,"docs":[{"title":"Fantastic Mr Fox","isbn":["9780140328721"]}]}
        """
        let bn = """
        {"bibs":[{"title":"Fantastic Mr Fox","author":"Roald Dahl","marc":{"fields":[{"001":"id"},{"020":{"subfields":[{"a":"9780140328721"},{"z":"9780140328722"}]}}]}}]}
        """
        StubProtocol.responses = [
            "www.googleapis.com": (200, google),
            "openlibrary.org": (200, open),
            "data.bn.org.pl": (200, bn)
        ]
        let merged = try await service.search("9780140328721")
        precondition(merged.exactISBNMatch && merged.resultCount == 1)
        precondition(merged.author == "Roald Dahl")
        precondition(merged.providerWarnings.isEmpty)

        StubProtocol.responses["openlibrary.org"] = (503, "")
        let partial = try await service.search("9780140328721")
        precondition(!partial.exactISBNMatch && partial.resultCount == 1)
        precondition(partial.providerWarnings.count == 1)

        StubProtocol.responses["openlibrary.org"] = (200, open)
        StubProtocol.responses["data.bn.org.pl"] = (200, """
        {"bibs":[{"title":"Different title","marc":{"fields":[{"020":{"subfields":[{"a":"9780140328721"}]}}]}}]}
        """)
        let conflict = try await service.search("9780140328721")
        precondition(conflict.resultCount > 1)
        precondition(conflict.title == "Fantastic Mr Fox")

        StubProtocol.responses["data.bn.org.pl"] = (200, """
        {"bibs":[{"title":"Invalid ISBN","marc":{"fields":[{"020":{"subfields":[{"z":"9780140328721"}]}}]}}]}
        """)
        StubProtocol.responses["www.googleapis.com"] = (200, "{\"totalItems\":0,\"items\":[]}")
        let workOnly = try await service.search("9780140328721")
        precondition(!workOnly.exactISBNMatch)

        StubProtocol.responses["openlibrary.org"] = (200, "{\"numFound\":0,\"docs\":[]}")
        do {
            _ = try await service.search("9780140328721")
            preconditionFailure("An invalid MARC 020 z must not count as an ISBN match")
        } catch BookLookupError.noResults(_) {
        }
        try await DVDLookupTests.run()
        print("Book lookup tests passed")
    }
}
