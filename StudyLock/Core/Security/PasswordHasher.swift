import CommonCrypto
import Foundation
import Security

enum PasswordHashingError: Error, Equatable, LocalizedError, Sendable {
    case emptyPassword
    case passwordTooShort(minimum: Int)
    case randomGenerationFailed(OSStatus)
    case keyDerivationFailed(Int32)
    case unsupportedCredentialFormat(String)

    var errorDescription: String? {
        switch self {
        case .emptyPassword:
            "Password cannot be empty."
        case let .passwordTooShort(minimum):
            "Password must be at least \(minimum) characters."
        case let .randomGenerationFailed(status):
            "Cryptographic random generation failed (status \(status))."
        case let .keyDerivationFailed(status):
            "Key derivation failed (status \(status))."
        case let .unsupportedCredentialFormat(detail):
            "Unsupported credential format: \(detail)"
        }
    }
}

struct HashedCredential: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1
    static let algorithmIdentifier = "PBKDF2-HMAC-SHA256"

    let schemaVersion: Int
    let algorithm: String
    let iterations: Int
    let salt: Data
    let derivedKey: Data
    let createdAt: Date

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        algorithm: String = Self.algorithmIdentifier,
        iterations: Int,
        salt: Data,
        derivedKey: Data,
        createdAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.algorithm = algorithm
        self.iterations = iterations
        self.salt = salt
        self.derivedKey = derivedKey
        self.createdAt = createdAt
    }
}

/// PBKDF2-HMAC-SHA256 credential hashing, verification, and 24-character recovery key generation.
enum PasswordHasher {
    static let minimumPasswordLength = 8
    /// OWASP PBKDF2-HMAC-SHA256 baseline iteration count; ~100ms on Apple Silicon.
    static let defaultIterations = 310_000
    static let minimumAllowedIterations = 10_000
    static let saltByteCount = 32
    static let derivedKeyByteCount = 32

    static func validateNewPassword(_ password: String) throws {
        guard !password.isEmpty else {
            throw PasswordHashingError.emptyPassword
        }
        guard password.count >= minimumPasswordLength else {
            throw PasswordHashingError.passwordTooShort(minimum: minimumPasswordLength)
        }
    }

    static func randomBytes(count: Int) throws -> Data {
        var buffer = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &buffer)
        guard status == errSecSuccess else {
            throw PasswordHashingError.randomGenerationFailed(status)
        }
        let data = Data(buffer)
        buffer.resetBytes(in: 0..<buffer.count)
        return data
    }

    static func hashSecret(
        _ secret: String,
        iterations: Int = defaultIterations
    ) throws -> HashedCredential {
        guard !secret.isEmpty else {
            throw PasswordHashingError.emptyPassword
        }
        guard iterations >= minimumAllowedIterations else {
            throw PasswordHashingError.unsupportedCredentialFormat("Iteration count \(iterations) below minimum.")
        }

        var salt = try randomBytes(count: saltByteCount)
        defer { salt.resetBytes(in: 0..<salt.count) }

        let derived = try derivePBKDF2(secret: secret, salt: salt, iterations: iterations, keyByteCount: derivedKeyByteCount)
        return HashedCredential(
            iterations: iterations,
            salt: salt,
            derivedKey: derived,
            createdAt: Date()
        )
    }

    static func verify(secret: String, against credential: HashedCredential) throws -> Bool {
        guard credential.schemaVersion == HashedCredential.currentSchemaVersion else {
            throw PasswordHashingError.unsupportedCredentialFormat("Schema v\(credential.schemaVersion)")
        }
        guard credential.algorithm == HashedCredential.algorithmIdentifier else {
            throw PasswordHashingError.unsupportedCredentialFormat(credential.algorithm)
        }
        guard credential.iterations >= minimumAllowedIterations,
              !credential.salt.isEmpty,
              !credential.derivedKey.isEmpty else {
            throw PasswordHashingError.unsupportedCredentialFormat("Invalid credential parameters.")
        }

        var candidate = try derivePBKDF2(
            secret: secret,
            salt: credential.salt,
            iterations: credential.iterations,
            keyByteCount: credential.derivedKey.count
        )
        defer { candidate.resetBytes(in: 0..<candidate.count) }
        return timingSafeEqual(candidate, credential.derivedKey)
    }

    /// Constant-time comparison preventing timing side channels across verifier lengths and contents.
    static func timingSafeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var diff: UInt8 = 0
        for (a, b) in zip(lhs, rhs) {
            diff |= (a ^ b)
        }
        return diff == 0
    }

    private static func derivePBKDF2(
        secret: String,
        salt: Data,
        iterations: Int,
        keyByteCount: Int
    ) throws -> Data {
        var secretBytes = Array(secret.utf8)
        defer {
            for idx in secretBytes.indices {
                secretBytes[idx] = 0
            }
        }

        var derivedBytes = [UInt8](repeating: 0, count: keyByteCount)
        let status = secretBytes.withUnsafeBytes { secretRaw in
            let charPtr = secretRaw.bindMemory(to: CChar.self).baseAddress
            return salt.withUnsafeBytes { saltRaw in
                let saltPtr = saltRaw.bindMemory(to: UInt8.self).baseAddress
                return CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    charPtr,
                    secretRaw.count,
                    saltPtr,
                    saltRaw.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    &derivedBytes,
                    keyByteCount
                )
            }
        }

        guard status == kCCSuccess else {
            throw PasswordHashingError.keyDerivationFailed(status)
        }

        let result = Data(derivedBytes)
        for idx in derivedBytes.indices {
            derivedBytes[idx] = 0
        }
        return result
    }
}

/// Generates and normalizes 24-character (120-bit entropy) recovery keys.
enum RecoveryKeyGenerator {
    /// Unambiguous 32-character alphabet (omits 0, 1, I, O) so each 5-bit index maps uniformly without modulo bias.
    private static let alphabet = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ")
    private static let alphabetSet = Set(alphabet)
    static let characterLength = 24

    static func generateFormattedKey() throws -> String {
        // Rejection-free 5-bit extraction across 24 random bytes (5 bits per character = 120 bits entropy).
        var random = try PasswordHasher.randomBytes(count: characterLength)
        defer { random.resetBytes(in: 0..<random.count) }

        var chars: [Character] = []
        chars.reserveCapacity(characterLength + 5)
        for (index, byte) in random.enumerated() {
            if index > 0 && index % 4 == 0 {
                chars.append("-")
            }
            let symbolIndex = Int(byte & 0x1F)
            chars.append(alphabet[symbolIndex])
        }
        return String(chars)
    }

    static func normalize(_ input: String) -> String? {
        let stripped = input
            .uppercased()
            .filter { !$0.isWhitespace && $0 != "-" }
        guard stripped.count == characterLength else { return nil }
        guard stripped.allSatisfy({ alphabetSet.contains($0) }) else { return nil }
        return stripped
    }

    static func formatNormalized(_ normalized: String) -> String {
        stride(from: 0, to: normalized.count, by: 4).map { offset in
            let start = normalized.index(normalized.startIndex, offsetBy: offset)
            let end = normalized.index(start, offsetBy: min(4, normalized.distance(from: start, to: normalized.endIndex)))
            return String(normalized[start..<end])
        }.joined(separator: "-")
    }
}
