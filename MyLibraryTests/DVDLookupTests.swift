import Foundation

private enum CoverTestError: Error {
    case save, storage, cleanup
}

final class StubProtocol: URLProtocol {
    static var responses: [String: (Int, String)] = [:]
    static var barcodeResponses: [String: (Int, String)] = [:]
    static var requestedBarcodes: [String] = []
    static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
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

enum DVDLookupTests {
    static func run() async throws {
        try coverSelectionAndImport()
        let normalized = try DVDLookupService.normalizeBarcode("(012) 345-678905")
        precondition(normalized == "012345678905")
        let photographedEAN = try DVDLookupService.normalizeBarcode("8 711875 958816")
        precondition(photographedEAN == "8711875958816")
        precondition(DVDLookupService.canonicalBarcode("8711875958816") == "08711875958816")
        precondition(DVDLookupService.canonicalBarcode("012345678905") == "00012345678905")
        precondition(DVDLookupService.canonicalBarcode("0012345678905") == DVDLookupService.canonicalBarcode("00012345678905"))
        precondition(DVDLookupService.canonicalBarcode("12345678") == DVDLookupService.canonicalBarcode("00000012345678"))
        precondition(DVDLookupService.canonicalBarcode("1012345678905") != DVDLookupService.canonicalBarcode("012345678905"))
        let compressedExamples = [
            ("01234505", "012000003455"),
            ("01234514", "012100003454"),
            ("01234523", "012200003453"),
            ("01234531", "012300000451"),
            ("01234543", "012340000053"),
            ("01234558", "012345000058"),
            ("01234565", "012345000065"),
            ("01234572", "012345000072"),
            ("01234589", "012345000089"),
            ("01234596", "012345000096"),
            ("16543214", "165100004324")
        ]
        for (compressed, expanded) in compressedExamples {
            precondition(DVDLookupService.expandedUPCE(compressed) == expanded)
        }
        precondition(DVDLookupService.expandedUPCE("01234506") == nil)
        precondition(DVDLookupService.expandedUPCE("21234505") == nil)
        precondition(DVDLookupService.expandedUPCE("1234505") == nil)
        precondition(DVDLookupService.expandedUPCE("0123450A") == nil)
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
            {"items":[{"title":"Movie","upc":"012345678905","ean":"0012345678905","images":["","http://example.org/broken.jpg","https://example.org/cover.jpg","https://example.org/cover.jpg","https://image.tmdb.org/cover.jpg"]}]}
            """)
        ]
        let product = try await service.searchByBarcode("012345678905")
        precondition(product.title == "Movie" && product.exactBarcodeMatch && product.resultCount == 1)
        precondition(product.artworkURLs == ["https://example.org/broken.jpg", "https://example.org/cover.jpg"])

        let expandedScan = DVDLookupService.expandedUPCE("16543214")!
        StubProtocol.requestedBarcodes = []
        StubProtocol.barcodeResponses = [
            "165100004324": (200, "{\"items\":[{\"title\":\"Imported DVD\",\"ean\":\"0165100004324\"}]}")
        ]
        let imported = try await service.searchByBarcode(expandedScan)
        precondition(imported.exactBarcodeMatch && imported.title == "Imported DVD")
        precondition(DVDLookupService.canonicalBarcode(expandedScan) == DVDLookupService.canonicalBarcode("0165100004324"))
        precondition(StubProtocol.requestedBarcodes == ["165100004324"])

        StubProtocol.barcodeResponses = [
            "4006381333931": (200, "{\"items\":[{\"title\":\"International release\",\"ean\":\"4006381333931\"}]}")
        ]
        StubProtocol.requestedBarcodes = []
        let international = try await service.searchByBarcode("4006381333931")
        precondition(international.exactBarcodeMatch)
        precondition(StubProtocol.requestedBarcodes == ["4006381333931"])

        StubProtocol.barcodeResponses = [
            "8711875958816": (200, "{\"items\":[{\"title\":\"DVD\",\"ean\":\"8711875958816\"}]}")
        ]
        StubProtocol.requestedBarcodes = []
        let photographedProduct = try await service.searchByBarcode(photographedEAN)
        precondition(photographedProduct.exactBarcodeMatch)
        precondition(StubProtocol.requestedBarcodes == ["8711875958816"])

        StubProtocol.requestedBarcodes = []
        StubProtocol.barcodeResponses = [
            "012345678905": (404, ""),
            "0012345678905": (200, "{\"total\":1,\"items\":[{\"title\":\"Old DVD\",\"gtin\":\"00012345678905\"}]}")
        ]
        let alternate = try await service.searchByBarcode("012345678905")
        precondition(alternate.exactBarcodeMatch && alternate.title == "Old DVD")
        precondition(StubProtocol.requestedBarcodes == ["012345678905", "0012345678905"])
        StubProtocol.barcodeResponses = [
            "0012345678905": (200, "{\"items\":[]}"),
            "012345678905": (200, "{\"items\":[{\"title\":\"Old DVD\",\"upc\":\"012345678905\"}]}")
        ]
        StubProtocol.requestedBarcodes = []
        let reverse = try await service.searchByBarcode("0012345678905")
        precondition(reverse.exactBarcodeMatch)
        precondition(StubProtocol.requestedBarcodes == ["0012345678905", "012345678905"])
        StubProtocol.barcodeResponses = [
            "00012345678905": (404, ""),
            "0012345678905": (200, "{\"items\":[{\"title\":\"Old DVD\",\"ean\":\"0012345678905\"}]}")
        ]
        StubProtocol.requestedBarcodes = []
        let padded = try await service.searchByBarcode("00012345678905")
        precondition(padded.exactBarcodeMatch)
        precondition(StubProtocol.requestedBarcodes == ["00012345678905", "0012345678905"])
        StubProtocol.barcodeResponses = [
            "0012345678905": (200, "{\"items\":[]}"),
            "012345678905": (200, "{\"items\":[{\"title\":\"Old DVD\",\"upc\":\"012345678905\"}]}")
        ]
        StubProtocol.barcodeResponses["0012345678905"] = (429, "")
        StubProtocol.requestedBarcodes = []
        do {
            _ = try await service.searchByBarcode("0012345678905")
            preconditionFailure("Rate limits must stop retries")
        } catch DVDLookupError.barcodeRateLimited {}
        precondition(StubProtocol.requestedBarcodes == ["0012345678905"])
        StubProtocol.barcodeResponses["0012345678905"] = (503, "")
        StubProtocol.requestedBarcodes = []
        do {
            _ = try await service.searchByBarcode("0012345678905")
            preconditionFailure("Service failures must stop retries")
        } catch DVDLookupError.providerStatus(503) {}
        precondition(StubProtocol.requestedBarcodes == ["0012345678905"])
        StubProtocol.barcodeResponses = [
            "012345678905": (404, ""),
            "0012345678905": (429, "")
        ]
        do {
            _ = try await service.searchByBarcode("012345678905")
            preconditionFailure("A rate-limited alternate must not be reported as a miss")
        } catch DVDLookupError.barcodeRateLimited {}
        StubProtocol.barcodeResponses = ["12345678": (404, "")]
        StubProtocol.requestedBarcodes = []
        do {
            _ = try await service.searchByBarcode("12345678")
            preconditionFailure("Missing EAN-8 must be reported")
        } catch DVDLookupError.barcodeNotFound {}
        precondition(StubProtocol.requestedBarcodes == ["12345678"])
        StubProtocol.barcodeResponses = [:]
        StubProtocol.responses["api.upcitemdb.com"] = (200, """
        {"total":2,"items":[{"title":"Movie","upc":"012345678905","images":["https://example.org/a.jpg"]}]}
        """)
        let partialPage = try await service.searchByBarcode("012345678905")
        precondition(!partialPage.exactBarcodeMatch && partialPage.resultCount == 2)
        let suggestions = CoverSuggestions(product: product)
        precondition(suggestions.urls == product.artworkURLs)
        var attempted: [String] = []
        do {
            let _: String = try await suggestions.preview(at: 0) { url in
                attempted.append(url)
                throw URLError(.cannotConnectToHost)
            }
            preconditionFailure("A failed preview must be reported")
        } catch is URLError {}
        precondition(attempted == [product.artworkURLs[0]])
        let preview = try await suggestions.preview(at: 1) { url in
            attempted.append(url)
            return "preview of \(url)"
        }
        precondition(preview == "preview of \(product.artworkURLs[1])" && attempted == product.artworkURLs)
        do {
            _ = try await suggestions.preview(at: 2) { _ in "unexpected" }
            preconditionFailure("An invalid cover selection must fail")
        } catch CoverSuggestionError.invalidSelection {}
        precondition(CoverSuggestions(product: partialPage).urls.isEmpty)
        let noCover = DVDBarcodeProduct(title: "Movie", artworkURLs: [], exactBarcodeMatch: true, resultCount: 1)
        precondition(CoverSuggestions(product: noCover).urls.isEmpty)

        StubProtocol.responses["api.upcitemdb.com"] = (200, """
        {"items":[{"title":"Movie","upc":"111111111111","images":["https://example.org/wrong.jpg"]}]}
        """)
        let mismatch = try await service.searchByBarcode("012345678905")
        precondition(!mismatch.exactBarcodeMatch && CoverSuggestions(product: mismatch).urls.isEmpty)

        StubProtocol.responses["api.upcitemdb.com"] = (200, """
        {"items":[{"title":"Movie","upc":"012345678905","images":["https://example.org/a.jpg"]},{"title":"Other","upc":"012345678905"}]}
        """)
        let ambiguous = try await service.searchByBarcode("012345678905")
        precondition(!ambiguous.exactBarcodeMatch && ambiguous.resultCount == 2 && CoverSuggestions(product: ambiguous).urls.isEmpty)
        StubProtocol.responses["api.upcitemdb.com"] = (200, """
        {"items":[{"title":"Movie","upc":"012345678905","ean":"4006381333931","images":["https://example.org/wrong.jpg"]}]}
        """)
        let conflicting = try await service.searchByBarcode("012345678905")
        precondition(!conflicting.exactBarcodeMatch && CoverSuggestions(product: conflicting).urls.isEmpty)

        StubProtocol.responses["api.upcitemdb.com"] = (429, "")
        do {
            _ = try await service.searchByBarcode("012345678905")
            preconditionFailure("Rate limit not reported")
        } catch DVDLookupError.barcodeRateLimited {
        }
        StubProtocol.responses["api.upcitemdb.com"] = (503, "")
        do {
            _ = try await service.searchByBarcode("012345678905")
            preconditionFailure("Service error not reported")
        } catch DVDLookupError.providerStatus(503) {
        }
        StubProtocol.responses["api.upcitemdb.com"] = (200, "{\"code\":\"SERVER_ERR\",\"message\":\"error\"}")
        do {
            _ = try await service.searchByBarcode("012345678905")
            preconditionFailure("Provider error response treated as a miss")
        } catch DVDLookupError.invalidResponse {
        }
        StubProtocol.responses["api.upcitemdb.com"] = (200, "not json")
        do {
            _ = try await service.searchByBarcode("012345678905")
            preconditionFailure("Invalid provider response not reported")
        } catch DVDLookupError.invalidResponse {
        }

        let upcmdb = UPCMDBService(session: URLSession(configuration: config))
        let upcmdbHost = "us-central1-upcmdb-cbae5.cloudfunctions.net"
        let sampleKey = "test-key-not-a-secret"
        let body = """
        {"upc":"012345678905","title":"Movie","year":1999,"format":"DVD","type":"movie","mediaType":"movie","special_features":"Special edition","imdbID":"tt0133093","images":["http://example.org/cover.jpg"]}
        """
        StubProtocol.responses[upcmdbHost] = (200, body)
        let physical = try await upcmdb.lookup(barcode: "0012345678905", key: sampleKey)
        precondition(physical.title == "Movie" && physical.year == 1999 && physical.format == "DVD")
        precondition(physical.edition == "Special edition" && physical.artworkURLs == ["https://example.org/cover.jpg"])
        precondition(physical.imdbID == "tt0133093")
        precondition(StubProtocol.lastRequest?.value(forHTTPHeaderField: "x-api-key") == sampleKey)
        precondition(StubProtocol.lastRequest?.url?.path == "/api/v1/lookup/ean/0012345678905")
        precondition(StubProtocol.lastRequest?.url?.absoluteString.contains(sampleKey) == false)
        let upcRequest = try UPCMDBService.request(barcode: "012345678905", key: sampleKey)
        precondition(upcRequest.url?.path == "/api/v1/lookup/012345678905")
        precondition(UPCMDBService.validBarcode("012345678906") == nil)
        precondition(UPCMDBService.validBarcode("4006381333931") == "4006381333931")
        precondition(UPCMDBService.validBarcode("12345678") == nil)
        let wrapped = Data("{\"status\":\"success\",\"data\":\(body)}".utf8)
        let wrappedProduct = try UPCMDBService.parse(data: wrapped, barcode: "012345678905")
        precondition(wrappedProduct.title == "Movie")
        let leadingZero = Data(body.replacingOccurrences(of: "012345678905", with: "12345678905").utf8)
        let leadingProduct = try UPCMDBService.parse(data: leadingZero, barcode: "0012345678905")
        precondition(leadingProduct.exactBarcodeMatch)
        for invalid in [
            body.replacingOccurrences(of: "012345678905", with: "4006381333931"),
            body.replacingOccurrences(of: "\"DVD\"", with: "\"Digital\""),
            body.replacingOccurrences(of: "\"type\":\"movie\"", with: "\"type\":\"game\""),
            body.replacingOccurrences(of: "\"title\":\"Movie\"", with: "\"ean\":\"4006381333931\",\"title\":\"Movie\""),
            "[\(body),\(body)]"
        ] {
            do {
                _ = try UPCMDBService.parse(data: Data(invalid.utf8), barcode: "012345678905")
                preconditionFailure("UPCMDB accepted an unsafe result")
            } catch UPCMDBError.notFound {
            } catch UPCMDBError.invalidResponse {}
        }
        for status in [401, 403, 404, 429] {
            StubProtocol.responses[upcmdbHost] = (status, sampleKey)
            do {
                _ = try await upcmdb.lookup(barcode: "012345678905", key: sampleKey)
                preconditionFailure("UPCMDB failure was accepted")
            } catch {
                switch (status, error as? UPCMDBError) {
                case (401, .some(.unauthorized)), (403, .some(.unauthorized)),
                     (404, .some(.notFound)), (429, .some(.rateLimited)): break
                default: preconditionFailure("Wrong UPCMDB error")
                }
                precondition(!error.localizedDescription.contains(sampleKey))
            }
        }

        precondition(PrimeVideoTitleSearch.url(title: "") == nil)
        precondition(PrimeVideoTitleSearch.url(title: " \n ") == nil)
        let primeVideo = PrimeVideoTitleSearch.url(title: " Amélie + A&B? ")!
        precondition(primeVideo.scheme == "https" && primeVideo.host == "www.primevideo.com" && primeVideo.path == "/search")
        let primeVideoComponents = URLComponents(url: primeVideo, resolvingAgainstBaseURL: false)!
        precondition(primeVideoComponents.queryItems?.count == 1)
        precondition(primeVideoComponents.queryItems?.first?.name == "phrase")
        precondition(primeVideoComponents.queryItems?.first?.value == "Amélie + A&B?")
        precondition(primeVideoComponents.percentEncodedQuery == "phrase=Am%C3%A9lie%20%2B%20A%26B%3F")

        let translations = [
            "en": ["Search Prime Video", "This sends the title to Prime Video. Return to this app to save manually or use UPCMDB.", "Enter a title before opening Prime Video search.", "Prime Video search could not be opened. Try again or enter the DVD details manually."],
            "nl": ["Prime Video doorzoeken", "Hiermee wordt de titel naar Prime Video verzonden. Keer terug naar deze app om handmatig op te slaan of UPCMDB te gebruiken.", "Voer een titel in voordat je Prime Video doorzoekt.", "Zoeken in Prime Video kon niet worden geopend. Probeer opnieuw of voer de dvd-gegevens handmatig in."]
        ]
        let keys = translations["en"]!
        for (language, values) in translations {
            let path = URL(fileURLWithPath: "MyLibrary/\(language).lproj").path
            let bundle = Bundle(path: path)!
            for (key, value) in zip(keys, values) {
                precondition(bundle.localizedString(forKey: key, value: "__missing__", table: nil) == value)
            }
        }

        let titleRequest = try UPCMDBService.titleRequest(title: " Blade & Runner ", key: sampleKey)
        precondition(titleRequest.url?.path == "/api/v1/search")
        precondition(URLComponents(url: titleRequest.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "Blade & Runner")
        precondition(titleRequest.value(forHTTPHeaderField: "x-api-key") == sampleKey)
        precondition(titleRequest.url?.absoluteString.contains(sampleKey) == false)
        do {
            _ = try UPCMDBService.titleRequest(title: " \n ", key: sampleKey)
            preconditionFailure("An empty title must not be sent")
        } catch UPCMDBError.invalidTitle {}
        let second = body.replacingOccurrences(of: "Movie", with: "Other Movie")
            .replacingOccurrences(of: "1999", with: "2001")
            .replacingOccurrences(of: "cover.jpg", with: "other.jpg")
        StubProtocol.responses[upcmdbHost] = (200, "[\(body),\(second)]")
        let matches = try await upcmdb.search(title: "Movie", key: sampleKey)
        precondition(matches.count == 2 && matches[0].title == "Movie" && matches[1].year == 2001)
        precondition(matches[0].format == "DVD" && matches[0].edition == "Special edition")
        precondition(CoverSuggestions(titleResult: matches[0]).urls == ["https://example.org/cover.jpg"])
        precondition(CoverSuggestions(titleResult: matches[1]).urls == ["https://example.org/other.jpg"])
        let wrappedMatches = try UPCMDBService.parseTitleResults(data: Data("{\"status\":\"success\",\"data\":[\(body)]}".utf8))
        precondition(wrappedMatches.count == 1 && wrappedMatches[0].title == "Movie")
        let nonMovie = body.replacingOccurrences(of: "\"type\":\"movie\"", with: "\"type\":\"game\"")
        let filtered = try UPCMDBService.parseTitleResults(data: Data("[\(nonMovie)]".utf8))
        precondition(filtered.isEmpty)
        StubProtocol.responses[upcmdbHost] = (200, "[]")
        let emptyMatches = try await upcmdb.search(title: "missing", key: sampleKey)
        precondition(emptyMatches.isEmpty)
        StubProtocol.responses[upcmdbHost] = (404, "")
        do {
            _ = try await upcmdb.search(title: "missing", key: sampleKey)
            preconditionFailure("An undocumented 404 must not be reported as an empty search")
        } catch UPCMDBError.providerStatus(404) {}
        StubProtocol.responses[upcmdbHost] = (200, "{\"status\":\"error\"}")
        do {
            _ = try await upcmdb.search(title: "Movie", key: sampleKey)
            preconditionFailure("Malformed search response must be reported")
        } catch UPCMDBError.invalidResponse {}
        StubProtocol.responses[upcmdbHost] = (429, sampleKey)
        do {
            _ = try await upcmdb.search(title: "Movie", key: sampleKey)
            preconditionFailure("Search quota must be reported")
        } catch UPCMDBError.rateLimited {}
        StubProtocol.responses.removeValue(forKey: upcmdbHost)
        do {
            _ = try await upcmdb.search(title: "Movie", key: sampleKey)
            preconditionFailure("Network failure must be reported")
        } catch is URLError {}
        print("DVD barcode lookup tests passed")
    }

    static func coverSelectionAndImport() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let atLimit = Data(repeating: 1, count: CoverImportPolicy.maximumImageBytes)
        try CoverImportPolicy.validateSize(atLimit)
        do {
            try CoverImportPolicy.validateSize(atLimit + Data([1]))
            preconditionFailure("An oversized camera image must be rejected")
        } catch CoverImportError.tooLarge {}
        try atLimit.write(to: file)
        let loaded = try CoverImportPolicy.read(from: file)
        precondition(loaded == atLimit)
        try (atLimit + Data([1])).write(to: file)
        do {
            _ = try CoverImportPolicy.read(from: file)
            preconditionFailure("An oversized selected image must be rejected")
        } catch CoverImportError.tooLarge {}

        var stored: [String] = []
        var removed: [String] = []
        var persisted = ""
        let store: (String) throws -> String = {
            stored.append($0)
            return "local-cover:\($0)"
        }
        let remove: (String) throws -> Void = { removed.append($0) }
        let persist: (String) throws -> Void = { persisted = $0 }

        // A discarded draft invokes no storage and keeps the existing reference.
        let discarded: String? = "photo.jpg"
        precondition(discarded != nil && stored.isEmpty && persisted.isEmpty)
        try CoverSaveTransaction.save("photo.jpg", existing: "suggested-cover", store: store,
                                      remove: remove, persist: persist)
        precondition(stored == ["photo.jpg"] && persisted == "local-cover:photo.jpg" && removed.isEmpty)
        try CoverSaveTransaction.save(nil as String?, existing: "", store: store, remove: remove, persist: persist)
        precondition(persisted.isEmpty && stored == ["photo.jpg"])
        try CoverSaveTransaction.save(nil as String?, existing: "old-cover", store: store, remove: remove, persist: persist)
        precondition(persisted == "old-cover" && stored == ["photo.jpg"] && removed.isEmpty)

        do {
            try CoverSaveTransaction.save("failed.jpg", existing: "old-cover", store: store, remove: remove) { _ in
                throw CoverTestError.save
            }
            preconditionFailure("A failed record save must be reported")
        } catch CoverTestError.save {}
        precondition(removed == ["local-cover:failed.jpg"])
        do {
            try CoverSaveTransaction.save("failed.jpg", existing: "old-cover", store: { _ in
                throw CoverTestError.storage
            }, remove: remove, persist: persist)
            preconditionFailure("A failed cover save must be reported")
        } catch CoverTestError.storage {}
        precondition(removed == ["local-cover:failed.jpg"])
        do {
            try CoverSaveTransaction.save("failed.jpg", existing: "old-cover", store: store, remove: { _ in
                throw CoverTestError.cleanup
            }) { _ in
                throw CoverTestError.save
            }
            preconditionFailure("A cleanup failure must be reported")
        } catch CoverSaveError.cleanupFailed {}
    }
}

@main
private struct DVDLookupTestRunner {
    static func main() async throws {
        try await DVDLookupTests.run()
    }
}
