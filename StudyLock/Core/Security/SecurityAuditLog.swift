import Foundation
import os

enum SecurityAuditEventType: String, Codable, CaseIterable, Sendable {
    case guardianSetup = "GUARDIAN_SETUP"
    case guardianCredentialChanged = "GUARDIAN_CREDENTIAL_CHANGED"
    case guardianRemoved = "GUARDIAN_REMOVED"
    case recoverySetup = "RECOVERY_SETUP"
    case recoveryAttempt = "RECOVERY_ATTEMPT"
    case recoverySuccess = "RECOVERY_SUCCESS"
    case recoveryFailure = "RECOVERY_FAILURE"
    case authorizationAttempt = "AUTHORIZATION_ATTEMPT"
    case authorizationSuccess = "AUTHORIZATION_SUCCESS"
    case authorizationFailure = "AUTHORIZATION_FAILURE"
    case rateLimitActivated = "RATE_LIMIT_ACTIVATED"
    case sessionActivated = "SESSION_ACTIVATED"
    case sessionInterrupted = "SESSION_INTERRUPTED"
    case restrictionActivationFailure = "RESTRICTION_ACTIVATION_FAILURE"
    case restrictionDeactivated = "RESTRICTION_DEACTIVATED"
    case sessionRecovered = "SESSION_RECOVERED"
    case integrityVerificationSuccess = "INTEGRITY_VERIFICATION_SUCCESS"
    case integrityVerificationFailure = "INTEGRITY_VERIFICATION_FAILURE"
    case sessionCompleted = "SESSION_COMPLETED"
    case watchdogStateChanged = "WATCHDOG_STATE_CHANGED"

    var displayTitle: String {
        switch self {
        case .guardianSetup: "Guardian Setup"
        case .guardianCredentialChanged: "Guardian Password Changed"
        case .guardianRemoved: "Guardian Removed"
        case .recoverySetup: "Recovery Key Configured"
        case .recoveryAttempt: "Recovery Attempt"
        case .recoverySuccess: "Recovery Succeeded"
        case .recoveryFailure: "Recovery Failed"
        case .authorizationAttempt: "Authorization Attempt"
        case .authorizationSuccess: "Authorization Succeeded"
        case .authorizationFailure: "Authorization Failed"
        case .rateLimitActivated: "Rate Limit Activated"
        case .sessionActivated: "Session Activated"
        case .sessionInterrupted: "Session Interrupted"
        case .restrictionActivationFailure: "Restriction Activation Failed"
        case .restrictionDeactivated: "Restrictions Deactivated"
        case .sessionRecovered: "Session Recovered"
        case .integrityVerificationSuccess: "Integrity Verified"
        case .integrityVerificationFailure: "Integrity Verification Failed"
        case .sessionCompleted: "Session Completed"
        case .watchdogStateChanged: "Watchdog State Changed"
        }
    }
}

enum SecurityAuditOutcome: String, Codable, Sendable {
    case success
    case failure
    case warning
    case blocked
}

private struct AuditEventSignablePayload: Codable, Sendable {
    let schemaVersion: Int
    let eventID: UUID
    let timestamp: Date
    let sessionID: UUID?
    let eventType: SecurityAuditEventType
    let outcome: SecurityAuditOutcome
    let safeContext: String
    let previousEventHMAC: String
}

struct SecurityAuditEvent: Codable, Equatable, Identifiable, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let eventID: UUID
    let timestamp: Date
    let sessionID: UUID?
    let eventType: SecurityAuditEventType
    let outcome: SecurityAuditOutcome
    let safeContext: String
    let previousEventHMAC: String
    let eventHMAC: String

    var id: UUID { eventID }

    fileprivate var signablePayload: AuditEventSignablePayload {
        AuditEventSignablePayload(
            schemaVersion: schemaVersion,
            eventID: eventID,
            timestamp: timestamp,
            sessionID: sessionID,
            eventType: eventType,
            outcome: outcome,
            safeContext: safeContext,
            previousEventHMAC: previousEventHMAC
        )
    }
}

struct PersistedAuditLogEnvelope: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1
    let schemaVersion: Int
    let chainAnchorHMAC: String
    var events: [SecurityAuditEvent]
}

enum AuditChainVerificationResult: Equatable, Sendable {
    case empty
    case valid(eventCount: Int)
    case tampered(index: Int, reason: String)
    case corrupted(String)

    var isHealthy: Bool {
        switch self {
        case .empty, .valid: true
        case .tampered, .corrupted: false
        }
    }
}

/// Integrity-chained security audit log persisting events locally without secrets or URLs.
/// Tamper-evident via HMAC-SHA256 chaining (not tamper-proof against a macOS administrator).
@MainActor
@Observable
final class SecurityAuditLog {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "SecurityAuditLog")
    static let defaultFileName = "security_audit.json"
    static let genesisAnchor = "GENESIS"
    static let maxRetainedEvents = 500

    private(set) var events: [SecurityAuditEvent] = []
    private(set) var chainStatus: AuditChainVerificationResult = .empty
    private(set) var lastLoadError: String?

    private let integrityService: SessionIntegrityService
    private let clock: any ClockSource
    private let fileURLProvider: @Sendable () throws -> URL
    private var chainAnchorHMAC: String = SecurityAuditLog.genesisAnchor

    init(
        integrityService: SessionIntegrityService = SessionIntegrityService(),
        clock: any ClockSource = SystemClockSource(),
        fileURL: URL? = nil
    ) {
        self.integrityService = integrityService
        self.clock = clock
        if let fileURL {
            self.fileURLProvider = { fileURL }
        } else {
            let fileName = Self.defaultFileName
            self.fileURLProvider = {
                let dir = try PersistenceContainer.resolveApplicationSupportDirectory()
                return dir.appendingPathComponent(fileName, isDirectory: false)
            }
        }
        loadAndVerify()
    }

    func record(
        eventType: SecurityAuditEventType,
        outcome: SecurityAuditOutcome,
        sessionID: UUID? = nil,
        safeContext: String
    ) {
        let sanitized = Self.sanitizeContext(safeContext)
        let roundedTimestamp = Date(timeIntervalSince1970: floor(clock.now.timeIntervalSince1970))
        let previousHMAC = events.last?.eventHMAC ?? chainAnchorHMAC

        let eventID = UUID()
        let signable = AuditEventSignablePayload(
            schemaVersion: SecurityAuditEvent.currentSchemaVersion,
            eventID: eventID,
            timestamp: roundedTimestamp,
            sessionID: sessionID,
            eventType: eventType,
            outcome: outcome,
            safeContext: sanitized,
            previousEventHMAC: previousHMAC
        )

        let hmac: String
        do {
            hmac = try integrityService.signCodable(signable)
        } catch {
            Self.logger.error("Failed signing audit event \(eventType.rawValue, privacy: .public): \(error.localizedDescription, privacy: .public)")
            hmac = "UNSIGNED:\(error.localizedDescription)"
        }

        let event = SecurityAuditEvent(
            schemaVersion: SecurityAuditEvent.currentSchemaVersion,
            eventID: eventID,
            timestamp: roundedTimestamp,
            sessionID: sessionID,
            eventType: eventType,
            outcome: outcome,
            safeContext: sanitized,
            previousEventHMAC: previousHMAC,
            eventHMAC: hmac
        )

        events.append(event)
        if events.count > Self.maxRetainedEvents {
            let dropCount = events.count - Self.maxRetainedEvents
            chainAnchorHMAC = events[dropCount - 1].eventHMAC
            events.removeFirst(dropCount)
        }

        persistToDisk()
        chainStatus = verifyChain()
    }

    @discardableResult
    func loadAndVerify() -> AuditChainVerificationResult {
        lastLoadError = nil
        let url: URL
        do {
            url = try fileURLProvider()
        } catch {
            lastLoadError = error.localizedDescription
            chainStatus = .corrupted(error.localizedDescription)
            return chainStatus
        }

        guard FileManager.default.fileExists(atPath: url.path) else {
            events = []
            chainAnchorHMAC = Self.genesisAnchor
            chainStatus = .empty
            return .empty
        }

        do {
            let data = try Data(contentsOf: url)
            guard !data.isEmpty else {
                lastLoadError = "Security audit log file was empty."
                chainStatus = .corrupted("Security audit log file was empty.")
                return chainStatus
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let envelope = try decoder.decode(PersistedAuditLogEnvelope.self, from: data)
            guard envelope.schemaVersion == PersistedAuditLogEnvelope.currentSchemaVersion else {
                let msg = "Unsupported audit log schema version \(envelope.schemaVersion)."
                lastLoadError = msg
                chainStatus = .corrupted(msg)
                return chainStatus
            }
            chainAnchorHMAC = envelope.chainAnchorHMAC
            events = envelope.events
            chainStatus = verifyChain()
            return chainStatus
        } catch {
            let msg = "Corrupted audit log: \(error.localizedDescription)"
            Self.logger.error("\(msg, privacy: .public)")
            lastLoadError = msg
            events = []
            chainStatus = .corrupted(msg)
            return chainStatus
        }
    }

    func verifyChain() -> AuditChainVerificationResult {
        guard !events.isEmpty else { return .empty }
        var expectedPrevious = chainAnchorHMAC

        for (index, event) in events.enumerated() {
            guard event.schemaVersion == SecurityAuditEvent.currentSchemaVersion else {
                return .tampered(index: index, reason: "Unsupported event schema v\(event.schemaVersion).")
            }
            guard event.previousEventHMAC == expectedPrevious else {
                return .tampered(index: index, reason: "Audit chain link mismatch at index \(index).")
            }
            let verification = integrityService.verifyCodable(event.signablePayload, mac: event.eventHMAC)
            guard verification.isVerified else {
                return .tampered(index: index, reason: verification.failureReason ?? "Invalid event HMAC.")
            }
            expectedPrevious = event.eventHMAC
        }

        return .valid(eventCount: events.count)
    }

    private func persistToDisk() {
        do {
            let url = try fileURLProvider()
            let parent = url.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            let envelope = PersistedAuditLogEnvelope(
                schemaVersion: PersistedAuditLogEnvelope.currentSchemaVersion,
                chainAnchorHMAC: chainAnchorHMAC,
                events: events
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(envelope)
            try data.write(to: url, options: [.atomic])
        } catch {
            Self.logger.error("Failed persisting security audit log: \(error.localizedDescription, privacy: .public)")
            lastLoadError = error.localizedDescription
        }
    }

    private static func sanitizeContext(_ raw: String) -> String {
        let singleLine = raw
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if singleLine.count > 240 {
            return String(singleLine.prefix(240))
        }
        return singleLine
    }
}
