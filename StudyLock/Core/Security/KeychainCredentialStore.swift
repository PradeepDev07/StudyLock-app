import Foundation
import os
import Security

enum KeychainAccount: String, CaseIterable, Sendable {
    case guardianPassword = "guardian.password.v1"
    case guardianRecoveryKey = "guardian.recovery.v1"
    case sessionIntegrityKey = "integrity.hmac_key.v1"
}

enum KeychainStoreError: Error, Equatable, LocalizedError, Sendable {
    case unexpectedStatus(OSStatus, String)
    case invalidData
    case encodingFailed(String)

    var errorDescription: String? {
        switch self {
        case let .unexpectedStatus(status, message):
            "macOS Keychain operation failed (\(status)): \(message)"
        case .invalidData:
            "macOS Keychain returned unexpected data format."
        case let .encodingFailed(detail):
            "Failed to encode credential payload: \(detail)"
        }
    }
}

protocol KeychainCredentialStoring: Sendable {
    func readData(for account: KeychainAccount) throws -> Data?
    func writeData(_ data: Data, for account: KeychainAccount) throws
    func delete(account: KeychainAccount) throws
    func exists(account: KeychainAccount) throws -> Bool
}

extension KeychainCredentialStoring {
    func readCodable<T: Decodable>(_ type: T.Type, for account: KeychainAccount) throws -> T? {
        guard let data = try readData(for: account) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }

    func writeCodable<T: Encodable>(_ value: T, for account: KeychainAccount) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data: Data
        do {
            data = try encoder.encode(value)
        } catch {
            throw KeychainStoreError.encodingFailed(error.localizedDescription)
        }
        try writeData(data, for: account)
    }
}

/// Legacy macOS Keychain store compatible with ad-hoc and self-signed personal builds.
/// Deliberately omits `kSecUseDataProtectionKeychain` (which requires a provisioned Team ID and fails with `-34018` under ad-hoc signing).
struct LegacyMacOSKeychainStore: KeychainCredentialStoring {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "LegacyMacOSKeychainStore")
    let serviceName: String

    init(serviceName: String = "com.studylock.app.security") {
        self.serviceName = serviceName
    }

    func readData(for account: KeychainAccount) throws -> Data? {
        var query = baseQuery(for: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            let message = Self.errorMessage(for: status)
            Self.logger.error("Keychain read failed for \(account.rawValue, privacy: .public): \(status)")
            throw KeychainStoreError.unexpectedStatus(status, message)
        }
        guard let data = result as? Data else {
            throw KeychainStoreError.invalidData
        }
        return data
    }

    func writeData(_ data: Data, for account: KeychainAccount) throws {
        var addQuery = baseQuery(for: account)
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecSuccess {
            return
        }
        if addStatus == errSecDuplicateItem {
            let searchQuery = baseQuery(for: account)
            let attributesToUpdate: [String: Any] = [
                kSecValueData as String: data
            ]
            let updateStatus = SecItemUpdate(searchQuery as CFDictionary, attributesToUpdate as CFDictionary)
            guard updateStatus == errSecSuccess else {
                let message = Self.errorMessage(for: updateStatus)
                Self.logger.error("Keychain update failed for \(account.rawValue, privacy: .public): \(updateStatus)")
                throw KeychainStoreError.unexpectedStatus(updateStatus, message)
            }
            return
        }

        let message = Self.errorMessage(for: addStatus)
        Self.logger.error("Keychain add failed for \(account.rawValue, privacy: .public): \(addStatus)")
        throw KeychainStoreError.unexpectedStatus(addStatus, message)
    }

    func delete(account: KeychainAccount) throws {
        let query = baseQuery(for: account)
        let status = SecItemDelete(query as CFDictionary)
        if status == errSecItemNotFound || status == errSecSuccess {
            return
        }
        let message = Self.errorMessage(for: status)
        Self.logger.error("Keychain delete failed for \(account.rawValue, privacy: .public): \(status)")
        throw KeychainStoreError.unexpectedStatus(status, message)
    }

    func exists(account: KeychainAccount) throws -> Bool {
        var query = baseQuery(for: account)
        query[kSecReturnData as String] = false
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecItemNotFound {
            return false
        }
        if status == errSecSuccess {
            return true
        }
        throw KeychainStoreError.unexpectedStatus(status, Self.errorMessage(for: status))
    }

    private func baseQuery(for account: KeychainAccount) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account.rawValue
        ]
    }

    private static func errorMessage(for status: OSStatus) -> String {
        (SecCopyErrorMessageString(status, nil) as String?) ?? "OSStatus \(status)"
    }
}
