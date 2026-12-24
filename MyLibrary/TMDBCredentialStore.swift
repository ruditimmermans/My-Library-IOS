import Foundation
import Security

enum TMDBCredentialStore {
    private static let service = Bundle.main.bundleIdentifier ?? "com.example.MyLibrary"
    private static let account = "tmdb-api-read-access-token"

    static func load() throws -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw TMDBCredentialError.keychain(status)
        }
        guard let data = result as? Data,
              let token = String(data: data, encoding: .utf8) else {
            throw TMDBCredentialError.invalidStoredToken
        }
        return token
    }

    static func save(_ token: String) throws {
        let data = Data(token.utf8)
        let attributes: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var newItem = baseQuery
            newItem[kSecValueData as String] = data
            newItem[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let addStatus = SecItemAdd(newItem as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw TMDBCredentialError.keychain(addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw TMDBCredentialError.keychain(updateStatus)
        }
    }

    static func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw TMDBCredentialError.keychain(status)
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

private enum TMDBCredentialError: LocalizedError {
    case keychain(OSStatus)
    case invalidStoredToken

    var errorDescription: String? {
        switch self {
        case let .keychain(status):
            AppLocalization.format("Could not securely access the TMDB token in Keychain (error %lld).", Int64(status))
        case .invalidStoredToken:
            AppLocalization.string("The saved TMDB token could not be decoded. Remove it and enter it again.")
        }
    }
}
