import Foundation
import SwiftData

@Model
final class SessionPreset {
    @Attribute(.unique) var presetID: UUID
    var name: String
    var summary: String
    var durationMinutes: Int
    var strictnessRaw: String
    var isBuiltIn: Bool
    var createdAt: Date
    var updatedAt: Date
    var allowedApplicationsData: Data
    var allowedWebsitesData: Data

    init(
        presetID: UUID = UUID(),
        name: String,
        summary: String,
        durationMinutes: Int,
        strictness: StrictnessLevel,
        isBuiltIn: Bool = false,
        allowedApplications: [AllowedApplicationEntry] = [],
        allowedWebsites: [AllowedWebsiteEntry] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.presetID = presetID
        self.name = name
        self.summary = summary
        self.durationMinutes = durationMinutes
        self.strictnessRaw = strictness.rawValue
        self.isBuiltIn = isBuiltIn
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.allowedApplicationsData = CodableDataHelper.encode(allowedApplications)
        self.allowedWebsitesData = CodableDataHelper.encode(allowedWebsites)
    }

    var strictness: StrictnessLevel {
        get { StrictnessLevel(rawValue: strictnessRaw) ?? .standardMultiApp }
        set { strictnessRaw = newValue.rawValue }
    }

    var allowedApplications: [AllowedApplicationEntry] {
        get { CodableDataHelper.decode([AllowedApplicationEntry].self, from: allowedApplicationsData, fallback: []) }
        set { allowedApplicationsData = CodableDataHelper.encode(newValue) }
    }

    var allowedWebsites: [AllowedWebsiteEntry] {
        get { CodableDataHelper.decode([AllowedWebsiteEntry].self, from: allowedWebsitesData, fallback: []) }
        set { allowedWebsitesData = CodableDataHelper.encode(newValue) }
    }

    func toDraft() -> SessionConfigurationDraft {
        SessionConfigurationDraft(
            name: name,
            goal: summary,
            durationMinutes: durationMinutes,
            hasScheduledStart: false,
            scheduledStartAt: Date().addingTimeInterval(300),
            strictness: strictness,
            allowedApplications: allowedApplications,
            allowedWebsites: allowedWebsites,
            sourcePresetName: name
        )
    }
}

enum SessionRecordValidationError: Error, Equatable, LocalizedError, Sendable {
    case invalidConfiguration([String])

    var errorDescription: String? {
        switch self {
        case let .invalidConfiguration(errors):
            errors.joined(separator: " ")
        }
    }
}

@Model
final class StudySessionRecord {
    @Attribute(.unique) var sessionID: UUID
    var name: String
    var goal: String
    var presetName: String?
    var durationSeconds: TimeInterval
    var strictnessRaw: String
    var stateRaw: String
    var scheduledStartAt: Date?
    var startedAt: Date?
    var scheduledEndAt: Date?
    var endedAt: Date?
    var endReasonRaw: String?
    var allowedApplicationsData: Data
    var allowedWebsitesData: Data
    var createdAt: Date

    init(
        sessionID: UUID = UUID(),
        name: String,
        goal: String = "",
        presetName: String? = nil,
        durationSeconds: TimeInterval = TimeInterval(SessionConfigurationDraft.minimumDurationMinutes * 60),
        strictness: StrictnessLevel = .standardMultiApp,
        state: SessionState = .idle,
        scheduledStartAt: Date? = nil,
        startedAt: Date? = nil,
        scheduledEndAt: Date? = nil,
        endedAt: Date? = nil,
        endReason: SessionEndReason? = nil,
        allowedApplications: [AllowedApplicationEntry] = [],
        allowedWebsites: [AllowedWebsiteEntry] = [],
        createdAt: Date = Date()
    ) {
        self.sessionID = sessionID
        self.name = name
        self.goal = goal
        self.presetName = presetName
        self.durationSeconds = max(0, durationSeconds)
        self.strictnessRaw = strictness.rawValue
        self.stateRaw = state.rawValue
        self.scheduledStartAt = scheduledStartAt
        self.startedAt = startedAt
        self.scheduledEndAt = scheduledEndAt
        self.endedAt = endedAt
        self.endReasonRaw = endReason?.rawValue
        self.allowedApplicationsData = CodableDataHelper.encode(allowedApplications)
        self.allowedWebsitesData = CodableDataHelper.encode(allowedWebsites)
        self.createdAt = createdAt
    }

    static func create(
        from draft: SessionConfigurationDraft,
        durationSecondsOverride: TimeInterval? = nil,
        state: SessionState = .idle,
        now: Date = Date()
    ) throws -> StudySessionRecord {
        let isOverride = durationSecondsOverride != nil
        var errors = draft.validationErrors(now: now, bypassDurationRange: isOverride)
        if let durationSecondsOverride, (!durationSecondsOverride.isFinite || durationSecondsOverride <= 0) {
            errors.append("Duration must be greater than 0 seconds.")
        }
        guard errors.isEmpty else {
            throw SessionRecordValidationError.invalidConfiguration(errors)
        }

        let resolvedDuration = durationSecondsOverride ?? TimeInterval(draft.durationMinutes * 60)
        do {
            _ = try CodableDataHelper.encodeStrict(draft.allowedApplications)
            _ = try CodableDataHelper.encodeStrict(draft.allowedWebsites)
        } catch {
            throw SessionRecordValidationError.invalidConfiguration([
                "Failed to encode session rules: \(error.localizedDescription)"
            ])
        }

        return StudySessionRecord(
            name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
            goal: draft.goal.trimmingCharacters(in: .whitespacesAndNewlines),
            presetName: draft.sourcePresetName,
            durationSeconds: resolvedDuration,
            strictness: draft.strictness,
            state: state,
            scheduledStartAt: draft.hasScheduledStart ? draft.scheduledStartAt : nil,
            allowedApplications: draft.allowedApplications,
            allowedWebsites: draft.allowedWebsites,
            createdAt: now
        )
    }

    var strictness: StrictnessLevel {
        get { StrictnessLevel(rawValue: strictnessRaw) ?? .standardMultiApp }
        set { strictnessRaw = newValue.rawValue }
    }

    var state: SessionState {
        get { SessionState(rawValue: stateRaw) ?? .idle }
        set { stateRaw = newValue.rawValue }
    }

    var endReason: SessionEndReason? {
        get { endReasonRaw.flatMap(SessionEndReason.init(rawValue:)) }
        set { endReasonRaw = newValue?.rawValue }
    }

    var allowedApplications: [AllowedApplicationEntry] {
        get { CodableDataHelper.decode([AllowedApplicationEntry].self, from: allowedApplicationsData, fallback: []) }
        set { allowedApplicationsData = CodableDataHelper.encode(newValue) }
    }

    var allowedWebsites: [AllowedWebsiteEntry] {
        get { CodableDataHelper.decode([AllowedWebsiteEntry].self, from: allowedWebsitesData, fallback: []) }
        set { allowedWebsitesData = CodableDataHelper.encode(newValue) }
    }

    var actualFocusedSeconds: TimeInterval {
        actualFocusedSeconds(asOf: Date())
    }

    func actualFocusedSeconds(asOf now: Date) -> TimeInterval {
        guard let startedAt, durationSeconds > 0 else { return 0 }
        if let endedAt {
            return max(0, min(durationSeconds, endedAt.timeIntervalSince(startedAt)))
        }
        switch state {
        case .activeLocked, .guardianAuth:
            return max(0, min(durationSeconds, now.timeIntervalSince(startedAt)))
        case .expired:
            return durationSeconds
        case .idle, .configuring, .starting, .unlocked:
            return 0
        }
    }
}

@Model
final class AppPreferences {
    @Attribute(.unique) var preferenceID: UUID
    var hasCompletedOnboarding: Bool
    var defaultDurationMinutes: Int
    var defaultStrictnessRaw: String
    var blockExternalBrowsersByDefault: Bool
    var watchdogEnabled: Bool
    var preferredAppearanceRaw: String
    var updatedAt: Date

    init(
        preferenceID: UUID = UUID(),
        hasCompletedOnboarding: Bool = false,
        defaultDurationMinutes: Int = 60,
        defaultStrictness: StrictnessLevel = .standardMultiApp,
        blockExternalBrowsersByDefault: Bool = true,
        watchdogEnabled: Bool = false,
        preferredAppearance: AppearancePreference = .light,
        updatedAt: Date = Date()
    ) {
        self.preferenceID = preferenceID
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.defaultDurationMinutes = defaultDurationMinutes
        self.defaultStrictnessRaw = defaultStrictness.rawValue
        self.blockExternalBrowsersByDefault = blockExternalBrowsersByDefault
        self.watchdogEnabled = watchdogEnabled
        self.preferredAppearanceRaw = preferredAppearance.rawValue
        self.updatedAt = updatedAt
    }

    var defaultStrictness: StrictnessLevel {
        get { StrictnessLevel(rawValue: defaultStrictnessRaw) ?? .standardMultiApp }
        set { defaultStrictnessRaw = newValue.rawValue }
    }

    var preferredAppearance: AppearancePreference {
        get { AppearancePreference(rawValue: preferredAppearanceRaw) ?? .light }
        set { preferredAppearanceRaw = newValue.rawValue }
    }
}
