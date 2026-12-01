import Foundation
import Observation
import os

struct PersistedAuthorizationRecord: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1
    let schemaVersion: Int
    var appGuardState: RestrictionAuthorizationState
    var hasPromptedAppGuard: Bool
    var updatedAt: Date
}

protocol AuthorizationStoring: Sendable {
    func load() throws -> PersistedAuthorizationRecord?
    func save(_ record: PersistedAuthorizationRecord) throws
}

struct FileAuthorizationStore: AuthorizationStoring {
    static let defaultFileName = "restriction_authorization.json"
    private let fileURLProvider: @Sendable () throws -> URL

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURLProvider = { fileURL }
        } else {
            self.fileURLProvider = {
                let dir = try PersistenceContainer.resolveApplicationSupportDirectory()
                return dir.appendingPathComponent(Self.defaultFileName, isDirectory: false)
            }
        }
    }

    func load() throws -> PersistedAuthorizationRecord? {
        let url = try fileURLProvider()
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        let data = try Data(contentsOf: url)
        guard !data.isEmpty else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(PersistedAuthorizationRecord.self, from: data)
    }

    func save(_ record: PersistedAuthorizationRecord) throws {
        let url = try fileURLProvider()
        let parent = url.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parent.path) {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(record)
        try data.write(to: url, options: [.atomic])
    }
}

enum RestrictionAuthorizationError: Error, Equatable, LocalizedError, Sendable {
    case persistenceFailed(String)
    case authorizationDenied
    case authorizationRevoked
    case capabilityUnavailable(String)

    var errorDescription: String? {
        switch self {
        case let .persistenceFailed(detail):
            "Failed to persist restriction authorization state: \(detail)"
        case .authorizationDenied:
            "App Guard permission was denied. Enable it in Settings or allow it when starting a session."
        case .authorizationRevoked:
            "App Guard permission was revoked."
        case let .capabilityUnavailable(detail):
            detail
        }
    }
}

/// Manages explicit user consent/authorization for StudyLock's supported macOS App Guard
/// and truthfully reports OS-gated/unsupported Screen Time entitlements.
@MainActor
@Observable
final class RestrictionAuthorizationManager {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "RestrictionAuthorizationManager")

    private(set) var appGuardAuthorization: RestrictionAuthorizationState = .notDetermined
    private(set) var hasPromptedAppGuard: Bool = false
    private(set) var lastUpdatedAt: Date?
    private(set) var lastError: RestrictionAuthorizationError?
    var isPresentingAuthorizationPrompt: Bool = false
    var onAuthorizationRevoked: (@MainActor () -> Void)?

    private let store: any AuthorizationStoring
    private let probe: RuntimeEnvironmentProbe

    init(
        store: any AuthorizationStoring = FileAuthorizationStore(),
        probe: RuntimeEnvironmentProbe = .current()
    ) {
        self.store = store
        self.probe = probe
        loadPersistedState()
    }

    var systemWideAppShieldingAuthorization: RestrictionAuthorizationState {
        .unavailable
    }

    var systemWideWebsiteShieldingAuthorization: RestrictionAuthorizationState {
        .unavailable
    }

    var explanationText: String {
        "When App Guard is enabled, StudyLock monitors active GUI applications via macOS NSWorkspace and closes or hides unapproved apps during an active study session. Browser-only restrictions inside StudyLock's built-in browser do not require App Guard authorization."
    }

    func loadPersistedState() {
        if probe.isSandboxed {
            appGuardAuthorization = .unavailable
            return
        }
        do {
            if let loaded = try store.load() {
                appGuardAuthorization = loaded.appGuardState
                hasPromptedAppGuard = loaded.hasPromptedAppGuard
                lastUpdatedAt = loaded.updatedAt
            }
            lastError = nil
        } catch {
            Self.logger.error("Failed loading persisted authorization state: \(error.localizedDescription, privacy: .public)")
            lastError = .persistenceFailed(error.localizedDescription)
        }
    }

    func shouldAutomaticallyPrompt(for policy: RestrictionPolicy) -> Bool {
        guard policy.enforceAppGuard, !probe.isSandboxed else { return false }
        return appGuardAuthorization == .notDetermined && !hasPromptedAppGuard
    }

    func beginAuthorizationRequestIfNeeded(for policy: RestrictionPolicy) -> Bool {
        guard policy.enforceAppGuard else { return true }
        guard !probe.isSandboxed else {
            lastError = .capabilityUnavailable("App Guard requires an unsandboxed macOS build.")
            return false
        }
        switch appGuardAuthorization {
        case .authorized:
            return true
        case .notDetermined, .denied, .revoked:
            isPresentingAuthorizationPrompt = true
            return false
        case .unavailable:
            return false
        }
    }

    func grantAppGuardAuthorization() {
        guard !probe.isSandboxed else {
            appGuardAuthorization = .unavailable
            lastError = .capabilityUnavailable("App Guard cannot be authorized in a sandboxed process.")
            isPresentingAuthorizationPrompt = false
            return
        }
        persist(state: .authorized, prompted: true)
        isPresentingAuthorizationPrompt = false
        lastError = nil
    }

    func denyAppGuardAuthorization() {
        persist(state: .denied, prompted: true)
        isPresentingAuthorizationPrompt = false
        lastError = .authorizationDenied
    }

    func cancelAuthorizationPrompt() {
        isPresentingAuthorizationPrompt = false
    }

    func revokeAppGuardAuthorization() {
        let wasAuthorized = (appGuardAuthorization == .authorized)
        persist(state: .revoked, prompted: true)
        isPresentingAuthorizationPrompt = false
        lastError = .authorizationRevoked
        if wasAuthorized {
            onAuthorizationRevoked?()
        }
    }

    func resetForRetry() {
        lastError = nil
        if !probe.isSandboxed {
            isPresentingAuthorizationPrompt = true
        }
    }

    private func persist(state: RestrictionAuthorizationState, prompted: Bool) {
        let now = Date()
        let record = PersistedAuthorizationRecord(
            schemaVersion: PersistedAuthorizationRecord.currentSchemaVersion,
            appGuardState: state,
            hasPromptedAppGuard: prompted,
            updatedAt: now
        )
        do {
            try store.save(record)
            appGuardAuthorization = state
            hasPromptedAppGuard = prompted
            lastUpdatedAt = now
        } catch {
            Self.logger.error("Failed saving authorization state: \(error.localizedDescription, privacy: .public)")
            lastError = .persistenceFailed(error.localizedDescription)
        }
    }
}
