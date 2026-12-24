import Foundation
#if canImport(UIKit)
import UIKit
#endif

struct DVDBarcodeProduct {
    let title: String
    let artworkURLs: [String]
    let exactBarcodeMatch: Bool
    let resultCount: Int
}

enum CoverURLPolicy {
    static func secureRemoteURL(from value: String) -> URL? {
        guard let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              !host.isEmpty,
              host != "tmdb.org", !host.hasSuffix(".tmdb.org"),
              host != "themoviedb.org", !host.hasSuffix(".themoviedb.org"),
              components.user == nil,
              components.password == nil else {
            return nil
        }
        return components.url
    }

    static func candidates(from values: [String]) -> [String] {
        var seen = Set<String>()
        return values.compactMap { value in
            guard var components = URLComponents(string: value.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                return nil
            }
            if components.scheme?.lowercased() == "http" {
                components.scheme = "https"
            }
            guard let upgraded = components.string,
                  let url = secureRemoteURL(from: upgraded),
                  seen.insert(url.absoluteString).inserted else {
                return nil
            }
            return url.absoluteString
        }
    }
}

enum CoverDownloadResult: Equatable {
    case downloaded(String)
    case missing
    case failed(String)
}

enum CoverDownload {
    static func firstAvailable(
        from urls: [String],
        download: (String) async throws -> String
    ) async throws -> CoverDownloadResult {
        guard !urls.isEmpty else { return .missing }
        var lastError = ""
        for url in urls {
            try Task.checkCancellation()
            do {
                return .downloaded(try await download(url))
            } catch {
                try Task.checkCancellation()
                if error is CancellationError { throw error }
                lastError = error.localizedDescription
            }
        }
        return .failed(lastError)
    }
}

#if canImport(UIKit)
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
        guard let url = CoverURLPolicy.secureRemoteURL(from: rawURL) else {
            throw CoverImageError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              CoverURLPolicy.secureRemoteURL(from: httpResponse.url?.absoluteString ?? "") != nil else {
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
        return CoverURLPolicy.secureRemoteURL(from: reference)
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
#endif

enum DVDLookupError: LocalizedError {
    case invalidBarcode
    case invalidResponse
    case barcodeNotFound
    case barcodeRateLimited
    case providerStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidBarcode:
            AppLocalization.string("Enter an 8-, 12-, 13-, or 14-digit UPC/EAN barcode. Spaces, hyphens, and parentheses are ignored.")
        case .invalidResponse:
            AppLocalization.string("The barcode service returned an unexpected response. Enter the DVD details manually or try again.")
        case .barcodeNotFound:
            AppLocalization.string("No product matched this UPC/EAN barcode. The catalog does not contain every DVD, including imported or older releases.")
        case .barcodeRateLimited:
            AppLocalization.string("The barcode service rate limit was reached. Wait before trying again; the daily limit may also have been reached. You can enter the DVD details manually.")
        case let .providerStatus(status):
            AppLocalization.format("The metadata service returned HTTP %lld. Try again or enter the DVD details manually.", Int64(status))
        }
    }
}

struct DVDLookupService {
    private let session: URLSession
    private let decoder = JSONDecoder()

    init(session: URLSession = .shared) {
        self.session = session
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
        return String(repeating: "0", count: 14 - normalized.count) + normalized
    }

    static func expandedUPCE(_ barcode: String) -> String? {
        let digits = Array(barcode.utf8)
        guard digits.count == 8,
              digits.allSatisfy({ (48...57).contains($0) }),
              digits[0] == 48 || digits[0] == 49 else {
            return nil
        }

        let prefix = String(decoding: digits[0...2], as: UTF8.self)
        let body: String
        switch digits[6] {
        case 48...50:
            body = prefix + String(decoding: [digits[6]], as: UTF8.self) + "0000"
                + String(decoding: digits[3...5], as: UTF8.self)
        case 51:
            body = prefix + String(decoding: [digits[3]], as: UTF8.self) + "00000"
                + String(decoding: digits[4...5], as: UTF8.self)
        case 52:
            body = prefix + String(decoding: digits[3...4], as: UTF8.self) + "00000"
                + String(decoding: [digits[5]], as: UTF8.self)
        default:
            body = prefix + String(decoding: digits[3...5], as: UTF8.self) + "0000"
                + String(decoding: [digits[6]], as: UTF8.self)
        }
        let checksum = body.utf8.enumerated().reduce(0) { total, entry in
            total + Int(entry.element - 48) * (entry.offset.isMultiple(of: 2) ? 3 : 1)
        }
        guard (checksum + Int(digits[7] - 48)).isMultiple(of: 10) else { return nil }
        return body + String(decoding: [digits[7]], as: UTF8.self)
    }

    func searchByBarcode(_ barcode: String) async throws -> DVDBarcodeProduct {
        let normalizedCode = try Self.normalizeBarcode(barcode)
        do {
            return try await lookup(normalizedCode, originalCode: normalizedCode)
        } catch DVDLookupError.barcodeNotFound {
            let alternate: String?
            if normalizedCode.count == 12 {
                alternate = "0" + normalizedCode
            } else if (normalizedCode.count == 13 || normalizedCode.count == 14),
                      normalizedCode.hasPrefix("0") {
                alternate = String(normalizedCode.dropFirst())
            } else {
                alternate = nil
            }
            guard let alternate else { throw DVDLookupError.barcodeNotFound }
            return try await lookup(alternate, originalCode: normalizedCode)
        }
    }

    private func lookup(_ normalizedCode: String, originalCode: String) async throws -> DVDBarcodeProduct {
        var components = URLComponents(string: "https://api.upcitemdb.com/prod/trial/lookup")
        components?.queryItems = [URLQueryItem(name: "upc", value: normalizedCode)]
        guard let url = components?.url else { throw DVDLookupError.providerStatus(-1) }

        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DVDLookupError.invalidResponse
        }
        if httpResponse.statusCode == 404 {
            throw DVDLookupError.barcodeNotFound
        }
        if httpResponse.statusCode == 429 {
            throw DVDLookupError.barcodeRateLimited
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw DVDLookupError.providerStatus(httpResponse.statusCode)
        }

        let barcodeResponse: UPCItemResponse
        do {
            barcodeResponse = try decoder.decode(UPCItemResponse.self, from: data)
        } catch {
            throw DVDLookupError.invalidResponse
        }
        guard barcodeResponse.code == nil || barcodeResponse.code == "OK",
              let products = barcodeResponse.items else {
            throw DVDLookupError.invalidResponse
        }
        guard let product = products.first else {
            if let total = barcodeResponse.total, total > 0 {
                throw DVDLookupError.invalidResponse
            }
            throw DVDLookupError.barcodeNotFound
        }
        guard !product.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DVDLookupError.invalidResponse
        }
        let resultCount = max(products.count, barcodeResponse.total ?? products.count)
        let exactBarcodeMatch = resultCount == 1 && [product.upc, product.ean, product.gtin]
            .compactMap { $0 }
            .contains { Self.canonicalBarcode($0) == Self.canonicalBarcode(originalCode) }
        return DVDBarcodeProduct(
            title: product.title,
            artworkURLs: CoverURLPolicy.candidates(from: product.images ?? []),
            exactBarcodeMatch: exactBarcodeMatch,
            resultCount: resultCount
        )
    }
}

private struct UPCItemResponse: Decodable {
    var code: String?
    var total: Int?
    var items: [Product]?

    struct Product: Decodable {
        var title: String
        var images: [String]?
        var upc: String?
        var ean: String?
        var gtin: String?
    }
}
