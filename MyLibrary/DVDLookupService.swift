import Foundation
#if canImport(UIKit)
import CoreTransferable
import ImageIO
import UniformTypeIdentifiers
#endif
#if canImport(Security)
import Security
#endif
#if canImport(UIKit)
import UIKit
#endif

struct DVDBarcodeProduct {
    let title: String
    let artworkURLs: [String]
    let exactBarcodeMatch: Bool
    let resultCount: Int
    var year: Int? = nil
    var format: String? = nil
    var edition: String? = nil
    var imdbID: String? = nil
}

struct CoverSuggestions {
    let urls: [String]

    init(product: DVDBarcodeProduct) {
        urls = product.exactBarcodeMatch && product.resultCount == 1
            ? CoverURLPolicy.candidates(from: product.artworkURLs) : []
    }

    init(titleResult: DVDTitleResult) {
        urls = CoverURLPolicy.candidates(from: titleResult.artworkURLs)
    }

    func preview<T>(at index: Int, fetch: (String) async throws -> T) async throws -> T {
        guard urls.indices.contains(index) else { throw CoverSuggestionError.invalidSelection }
        return try await fetch(urls[index])
    }
}

enum CoverSuggestionError: LocalizedError {
    case invalidSelection

    var errorDescription: String? {
        AppLocalization.string("This suggested cover is no longer available.")
    }
}

enum CoverImportError: LocalizedError {
    case tooLarge

    var errorDescription: String? {
        AppLocalization.string("The DVD cover image is too large to save.")
    }
}

enum CoverImportPolicy {
    static let maximumImageBytes = 10 * 1024 * 1024

    static func validateSize(_ data: Data) throws {
        guard data.count <= maximumImageBytes else { throw CoverImportError.tooLarge }
    }

    static func read(from url: URL) throws -> Data {
        let file = try FileHandle(forReadingFrom: url)
        defer { file.closeFile() }
        var data = Data()
        while let chunk = try file.read(upToCount: min(65_536, maximumImageBytes + 1 - data.count)),
              !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= maximumImageBytes else { throw CoverImportError.tooLarge }
        }
        return data
    }
}

enum CoverSaveError: LocalizedError {
    case cleanupFailed(save: String, cleanup: String)

    var errorDescription: String? {
        switch self {
        case let .cleanupFailed(save, cleanup):
            AppLocalization.format("Save failed: %@ The new cover could not be removed: %@", save, cleanup)
        }
    }
}

enum CoverSaveTransaction {
    static func save<Image>(_ image: Image?, existing: String,
                            store: (Image) throws -> String,
                            remove: (String) throws -> Void,
                            persist: (String) throws -> Void) throws {
        let newReference = try image.map(store)
        do {
            try persist(newReference ?? existing)
        } catch {
            if let newReference {
                do {
                    try remove(newReference)
                } catch let cleanupError {
                    throw CoverSaveError.cleanupFailed(save: error.localizedDescription,
                                                       cleanup: cleanupError.localizedDescription)
                }
            }
            throw error
        }
    }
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

#if canImport(UIKit)
enum CoverImageError: LocalizedError {
    case invalidURL
    case invalidResponse
    case providerStatus(Int)
    case tooLarge
    case unsupportedImage
    case invalidImage
    case storageFailure
    case invalidSelectedImage
    case unsupportedSelectedImage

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
        case .invalidSelectedImage:
            AppLocalization.string("The selected file is not a valid image.")
        case .unsupportedSelectedImage:
            AppLocalization.string("The selected image format is not supported.")
        }
    }
}

enum CoverImageStore {
    struct DownloadedImage: Transferable {
        let data: Data
        let fileExtension: String

        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(importedContentType: .image) { received in
                let data = try CoverImportPolicy.read(from: received.file)
                return try CoverImageStore.selectedImage(from: data)
            }
        }
    }

    private static let referencePrefix = "local-cover:"
    private static let maximumImageBytes = CoverImportPolicy.maximumImageBytes
    private static let supportedExtensions = ["jpg", "png", "gif", "webp", "heic", "heif", "tiff"]

    static func selectedImage(from data: Data) throws -> DownloadedImage {
        try CoverImportPolicy.validateSize(data)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let identifier = CGImageSourceGetType(source),
              UIImage(data: data) != nil else {
            throw CoverImageError.invalidSelectedImage
        }
        guard let type = UTType(identifier as String),
              let mime = type.preferredMIMEType,
              let ext = supportedExtension(for: mime) else {
            throw CoverImageError.unsupportedSelectedImage
        }
        return DownloadedImage(data: data, fileExtension: ext)
    }

    static func fetch(from rawURL: String) async throws -> DownloadedImage {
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
        return DownloadedImage(data: data, fileExtension: fileExtension)
    }

    static func store(_ image: DownloadedImage) throws -> String {
        guard let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            throw CoverImageError.storageFailure
        }

        let directory = applicationSupport.appendingPathComponent("CoverImages", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let fileName = "\(UUID().uuidString).\(image.fileExtension)"
            try image.data.write(to: directory.appendingPathComponent(fileName), options: .atomic)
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

    static func remove(_ reference: String) throws {
        guard reference.hasPrefix(referencePrefix) else { throw CoverImageError.storageFailure }
        let fileName = String(reference.dropFirst(referencePrefix.count))
        guard isSafeFileName(fileName),
              let applicationSupport = FileManager.default.urls(
                for: .applicationSupportDirectory, in: .userDomainMask
              ).first else { throw CoverImageError.storageFailure }
        try FileManager.default.removeItem(at: applicationSupport
            .appendingPathComponent("CoverImages", isDirectory: true)
            .appendingPathComponent(fileName))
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

    static func supportedExtension(for mimeType: String) -> String? {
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
        let identifiers = [product.upc, product.ean, product.gtin].compactMap { $0 }
        let exactBarcodeMatch = resultCount == 1 && !identifiers.isEmpty
            && identifiers.allSatisfy {
                guard let identifier = Self.canonicalBarcode($0) else { return false }
                return identifier == Self.canonicalBarcode(originalCode)
            }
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

#if canImport(Security)
enum UPCMDBKeychain {
    private static let service = "com.mylibrary.upcmdb"
    private static let account = "api-key"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func read() throws -> String? {
        var attributes = query
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let value = String(data: data, encoding: .utf8), !value.isEmpty else {
            throw UPCMDBError.keychain
        }
        return value
    }

    static func save(_ value: String) throws {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.contains("\n"), !key.contains("\r") else {
            throw UPCMDBError.invalidKey
        }
        let data = Data(key.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var attributes = query
            attributes[kSecValueData as String] = data
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else { throw UPCMDBError.keychain }
        } else if status != errSecSuccess {
            throw UPCMDBError.keychain
        }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw UPCMDBError.keychain }
    }
}
#endif

enum UPCMDBError: LocalizedError {
    case invalidKey, keychain, unauthorized, rateLimited, notFound, invalidResponse, invalidTitle
    case providerStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidKey: AppLocalization.string("Enter a valid UPCMDB API key.")
        case .keychain: AppLocalization.string("The UPCMDB key could not be accessed in Keychain.")
        case .unauthorized: AppLocalization.string("UPCMDB rejected the API key or its permissions.")
        case .rateLimited: AppLocalization.string("The UPCMDB lookup quota was reached.")
        case .notFound: AppLocalization.string("UPCMDB did not find one matching physical movie release.")
        case .invalidResponse: AppLocalization.string("UPCMDB returned an unexpected response.")
        case .invalidTitle: AppLocalization.string("Enter a title to search UPCMDB.")
        case let .providerStatus(status): AppLocalization.format("UPCMDB returned HTTP %lld.", Int64(status))
        }
    }
}

private final class UPCMDBRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct UPCMDBService {
    private let session: URLSession
    init(session: URLSession = .shared) { self.session = session }

    static func validBarcode(_ input: String) -> String? {
        guard let code = try? DVDLookupService.normalizeBarcode(input),
              code.count == 12 || code.count == 13 else { return nil }
        let digits = code.utf8.map { Int($0 - 48) }
        let sum = digits.dropLast().reversed().enumerated().reduce(0) {
            $0 + $1.element * ($1.offset.isMultiple(of: 2) ? 3 : 1)
        }
        return (sum + digits.last!).isMultiple(of: 10) ? code : nil
    }

    static func request(barcode: String, key: String) throws -> URLRequest {
        guard let code = validBarcode(barcode) else { throw DVDLookupError.invalidBarcode }
        let path = code.count == 12 ? "v1/lookup/\(code)" : "v1/lookup/ean/\(code)"
        guard let url = URL(string: "https://us-central1-upcmdb-cbae5.cloudfunctions.net/api/\(path)") else {
            throw UPCMDBError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.timeoutInterval = 20
        return request
    }

    static func titleRequest(title: String, key: String) throws -> URLRequest {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw UPCMDBError.invalidTitle }
        var components = URLComponents(string: "https://us-central1-upcmdb-cbae5.cloudfunctions.net/api/v1/search")
        components?.queryItems = [URLQueryItem(name: "title", value: title)]
        guard let url = components?.url else { throw UPCMDBError.invalidResponse }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.timeoutInterval = 20
        return request
    }

    func search(title: String, key: String) async throws -> [DVDTitleResult] {
        let request = try Self.titleRequest(title: title, key: key)
        let (data, response) = try await session.data(for: request, delegate: UPCMDBRedirectGuard())
        guard let http = response as? HTTPURLResponse, http.url == request.url else {
            throw UPCMDBError.invalidResponse
        }
        switch http.statusCode {
        case 401, 403: throw UPCMDBError.unauthorized
        case 429: throw UPCMDBError.rateLimited
        case 200..<300: break
        default: throw UPCMDBError.providerStatus(http.statusCode)
        }
        return try Self.parseTitleResults(data: data)
    }

    static func parseTitleResults(data: Data) throws -> [DVDTitleResult] {
        let decoder = JSONDecoder()
        let records: [UPCMDBRecord]
        if let direct = try? decoder.decode([UPCMDBRecord].self, from: data) {
            records = direct
        } else if let wrapper = try? decoder.decode(UPCMDBSearchEnvelope.self, from: data),
                  wrapper.status == "success" {
            records = wrapper.data
        } else {
            throw UPCMDBError.invalidResponse
        }
        return records.compactMap { record in
            let title = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty,
                  record.type == nil || record.type?.lowercased() == "movie",
                  record.mediaType == nil || record.mediaType?.lowercased() == "movie" else { return nil }
            return DVDTitleResult(title: title, year: record.year, format: record.format,
                                  edition: record.specialFeatures,
                                  artworkURLs: CoverURLPolicy.candidates(from: record.images ?? []))
        }
    }

    func lookup(barcode: String, key: String) async throws -> DVDBarcodeProduct {
        let request = try Self.request(barcode: barcode, key: key)
        let (data, response) = try await session.data(for: request, delegate: UPCMDBRedirectGuard())
        guard let http = response as? HTTPURLResponse,
              http.url == request.url else { throw UPCMDBError.invalidResponse }
        switch http.statusCode {
        case 401, 403: throw UPCMDBError.unauthorized
        case 404: throw UPCMDBError.notFound
        case 429: throw UPCMDBError.rateLimited
        case 200..<300: break
        default: throw UPCMDBError.providerStatus(http.statusCode)
        }
        return try Self.parse(data: data, barcode: barcode)
    }

    static func parse(data: Data, barcode: String) throws -> DVDBarcodeProduct {
        let decoder = JSONDecoder()
        let record: UPCMDBRecord
        if let direct = try? decoder.decode(UPCMDBRecord.self, from: data) {
            record = direct
        } else if let wrapper = try? decoder.decode(UPCMDBEnvelope.self, from: data),
                  wrapper.status == "success" {
            record = wrapper.data
        } else {
            throw UPCMDBError.invalidResponse
        }
        let identifiers = [record.upc.map { $0.count == 11 ? "0" + $0 : $0 }, record.ean].compactMap { $0 }
        guard let scanned = validBarcode(barcode), !identifiers.isEmpty,
              identifiers.allSatisfy({ value in
                  guard let valid = validBarcode(value) else { return false }
                  return DVDLookupService.canonicalBarcode(valid) == DVDLookupService.canonicalBarcode(scanned)
              }),
              (record.type?.lowercased() == "movie" || record.mediaType?.lowercased() == "movie"),
              (record.type == nil || record.type?.lowercased() == "movie"),
              (record.mediaType == nil || record.mediaType?.lowercased() == "movie"),
              let format = record.format?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              let mappedFormat = ["dvd": "DVD", "blu-ray": "Blu-ray", "4k uhd": "4K UHD", "4k": "4K UHD", "uhd": "4K UHD"][format],
              !record.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw UPCMDBError.notFound
        }
        return DVDBarcodeProduct(title: record.title, artworkURLs: CoverURLPolicy.candidates(from: record.images ?? []),
                                 exactBarcodeMatch: true, resultCount: 1, year: record.year,
                                 format: mappedFormat, edition: record.specialFeatures, imdbID: record.imdbID)
    }
}

struct DVDTitleResult {
    let title: String
    let year: Int?
    let format: String?
    let edition: String?
    let artworkURLs: [String]
}

enum PrimeVideoTitleSearch {
    static func url(title: String) -> URL? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let encoded = title.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.primevideo.com"
        components.path = "/search"
        components.percentEncodedQuery = "phrase=\(encoded)"
        return components.url
    }
}

private struct UPCMDBSearchEnvelope: Decodable {
    let status: String
    let data: [UPCMDBRecord]
}

private struct UPCMDBEnvelope: Decodable {
    let status: String
    let data: UPCMDBRecord
}

private struct UPCMDBRecord: Decodable {
    let upc: String?
    let ean: String?
    let title: String
    let year: Int?
    let format: String?
    let type: String?
    let mediaType: String?
    let specialFeatures: String?
    let images: [String]?
    let imdbID: String?

    enum CodingKeys: String, CodingKey {
        case upc, ean, title, year, format, type, mediaType, images, imdbID
        case specialFeatures = "special_features"
    }
}
