import CryptoKit
import Foundation
import os

struct SessionIntegrityManifest: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let sessionID: UUID
    let sessionGeneration: Int
    let startedAt: Date
    let plannedEndAt: Date
    let durationSeconds: TimeInterval
    let environmentSnapshotID: UUID?
    let restrictionPolicy: RestrictionPolicy
    let sessionState: SessionState
    let capturedAt: Date

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        sessionID: UUID,
        sessionGeneration: Int = 1,
        startedAt: Date,
        plannedEndAt: Date,
        durationSeconds: TimeInterval,
        environmentSnapshotID: UUID?,
        restrictionPolicy: RestrictionPolicy,
        sessionState: SessionState,
        capturedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.sessionID = sessionID
        self.sessionGeneration = sessionGeneration
        self.startedAt = Date(timeIntervalSince1970: floor(startedAt.timeIntervalSince1970))
        self.plannedEndAt = Date(timeIntervalSince1970: floor(plannedEndAt.timeIntervalSince1970))
        self.durationSeconds = durationSeconds
        self.environmentSnapshotID = environmentSnapshotID
        self.restrictionPolicy = restrictionPolicy
        self.sessionState = sessionState
        self.capturedAt = Date(timeIntervalSince1970: floor(capturedAt.timeIntervalSince1970))
    }
}

enum IntegrityVerificationResult: Equatable, Sendable {
    case verified
    case missingIntegrityData(String)
    case invalidSignature(String)
    case mismatch(String)
    case unsupportedVersion(Int)
    case keychainFailure(String)

    var isVerified: Bool {
        if case .verified = self { return true }
        return false
    }

    var failureReason: String? {
        switch self {
        case .verified:
            nil
        case let .missingIntegrityData(detail),
             let .invalidSignature(detail),
             let .mismatch(detail),
             let .keychainFailure(detail):
            detail
        case let .unsupportedVersion(version):
            "Unsupported integrity schema version \(version)."
        }
    }
}

enum SessionIntegrityError: Error, Equatable, LocalizedError, Sendable {
    case keyUnavailable(String)
    case encodingFailed(String)

    var errorDescription: String? {
        switch self {
        case let .keyUnavailable(detail):
            "Integrity signing key unavailable: \(detail)"
        case let .encodingFailed(detail):
            "Failed encoding integrity payload: \(detail)"
        }
    }
}

/// Computes and verifies HMAC-SHA256 integrity tags for active session snapshots,
/// restriction state, rate limits, and audit events using a 256-bit key in macOS Keychain.
final class SessionIntegrityService: @unchecked Sendable {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "SessionIntegrityService")

    private let keychain: any KeychainCredentialStoring
    private let lock = NSLock()
    private var cachedKeyData: Data?

    init(keychain: any KeychainCredentialStoring = LegacyMacOSKeychainStore()) {
        self.keychain = keychain
    }

    func ensureSigningKeyExists() throws {
        _ = try loadOrCreateSigningKey()
    }

    func computeMAC(for payload: Data) throws -> String {
        let key = try loadOrCreateSymmetricKey()
        let code = HMAC<SHA256>.authenticationCode(for: payload, using: key)
        return Data(code).base64EncodedString()
    }

    func verifyMAC(_ base64Tag: String?, for payload: Data) -> IntegrityVerificationResult {
        guard let base64Tag, !base64Tag.isEmpty else {
            return .missingIntegrityData("Integrity MAC tag is missing.")
        }
        guard let tagData = Data(base64Encoded: base64Tag) else {
            return .invalidSignature("Integrity MAC tag is not valid base64.")
        }
        let key: SymmetricKey
        do {
            key = try loadOrCreateSymmetricKey()
        } catch {
            return .keychainFailure(error.localizedDescription)
        }
        if HMAC<SHA256>.isValidAuthenticationCode(tagData, authenticating: payload, using: key) {
            return .verified
        }
        return .invalidSignature("HMAC-SHA256 verification failed; persisted data may have been modified or corrupted.")
    }

    func signCodable<T: Encodable>(_ value: T) throws -> String {
        let data = try canonicalEncode(value)
        return try computeMAC(for: data)
    }

    func verifyCodable<T: Encodable>(_ value: T, mac: String?) -> IntegrityVerificationResult {
        do {
            let data = try canonicalEncode(value)
            return verifyMAC(mac, for: data)
        } catch {
            return .invalidSignature("Failed to encode object for verification: \(error.localizedDescription)")
        }
    }

    func buildAndSignManifest(
        sessionID: UUID,
        generation: Int,
        startedAt: Date,
        plannedEndAt: Date,
        durationSeconds: TimeInterval,
        environmentSnapshotID: UUID?,
        restrictionPolicy: RestrictionPolicy,
        sessionState: SessionState
    ) throws -> (manifest: SessionIntegrityManifest, mac: String) {
        let manifest = SessionIntegrityManifest(
            sessionID: sessionID,
            sessionGeneration: generation,
            startedAt: startedAt,
            plannedEndAt: plannedEndAt,
            durationSeconds: durationSeconds,
            environmentSnapshotID: environmentSnapshotID,
            restrictionPolicy: restrictionPolicy,
            sessionState: sessionState
        )
        let mac = try signCodable(manifest)
        return (manifest, mac)
    }

    func verifySessionConsistency(
        record: StudySessionRecord,
        snapshot: ActiveSessionSnapshot,
        environmentSnapshot: EnvironmentSnapshot?
    ) -> IntegrityVerificationResult {
        guard record.sessionID == snapshot.sessionID else {
            return .mismatch("Session ID mismatch between SwiftData record and recovery snapshot.")
        }
        guard abs(record.durationSeconds - snapshot.durationSeconds) <= 0.5 else {
            return .mismatch("Session duration mismatch between SwiftData record and recovery snapshot.")
        }
        if let recordStart = record.startedAt,
           abs(recordStart.timeIntervalSince(snapshot.startedAt)) > 1.5 {
            return .mismatch("Session start timestamp mismatch between SwiftData record and recovery snapshot.")
        }
        if let snapEnvID = snapshot.environmentSnapshot?.snapshotID,
           let resolvedEnvID = environmentSnapshot?.snapshotID,
           snapEnvID != resolvedEnvID {
            return .mismatch("Environment snapshot identifier mismatch.")
        }
        if let manifest = snapshot.integrityManifest {
            guard manifest.schemaVersion == SessionIntegrityManifest.currentSchemaVersion else {
                return .unsupportedVersion(manifest.schemaVersion)
            }
            guard manifest.sessionID == snapshot.sessionID else {
                return .mismatch("Integrity manifest session ID does not match active snapshot.")
            }
            guard abs(manifest.durationSeconds - snapshot.durationSeconds) <= 0.5 else {
                return .mismatch("Integrity manifest duration does not match active snapshot.")
            }
            return verifyCodable(manifest, mac: snapshot.integrityTag)
        }
        return .missingIntegrityData("Session integrity manifest is missing.")
    }

    func canonicalEncode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        do {
            return try encoder.encode(value)
        } catch {
            throw SessionIntegrityError.encodingFailed(error.localizedDescription)
        }
    }

    private func loadOrCreateSymmetricKey() throws -> SymmetricKey {
        let data = try loadOrCreateSigningKey()
        return SymmetricKey(data: data)
    }

    private func loadOrCreateSigningKey() throws -> Data {
        lock.lock()
        defer { lock.unlock() }

        if let cachedKeyData {
            return cachedKeyData
        }

        do {
            if let existing = try keychain.readData(for: .sessionIntegrityKey), existing.count == 32 {
                cachedKeyData = existing
                return existing
            }
            let fresh = try PasswordHasher.randomBytes(count: 32)
            try keychain.writeData(fresh, for: .sessionIntegrityKey)
            cachedKeyData = fresh
            return fresh
        } catch {
            Self.logger.error("Failed accessing integrity signing key in Keychain: \(error.localizedDescription, privacy: .public)")
            throw SessionIntegrityError.keyUnavailable(error.localizedDescription)
        }
    }
}
