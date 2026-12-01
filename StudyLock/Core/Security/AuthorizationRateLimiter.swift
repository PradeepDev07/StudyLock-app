import Foundation
import os

enum AuthorizationAttemptChannel: String, Codable, CaseIterable, Sendable {
    case password
    case recoveryKey

    var displayTitle: String {
        switch self {
        case .password: "Guardian Password"
        case .recoveryKey: "Recovery Key"
        }
    }
}

struct RateLimitPolicy: Codable, Equatable, Sendable {
    let freeAttemptsBeforeDelay: Int
    let passwordBackoffSeconds: [TimeInterval]
    let recoveryBackoffSeconds: [TimeInterval]
    let tamperSafetyCooldownSeconds: TimeInterval

    static let `default` = RateLimitPolicy(
        freeAttemptsBeforeDelay: 3,
        passwordBackoffSeconds: [30, 60, 180, 300],
        recoveryBackoffSeconds: [60, 180, 600],
        tamperSafetyCooldownSeconds: 60
    )

    func delaySeconds(forFailedAttemptCount count: Int, channel: AuthorizationAttemptChannel) -> TimeInterval {
        guard count > freeAttemptsBeforeDelay else { return 0 }
        let schedule = channel == .password ? passwordBackoffSeconds : recoveryBackoffSeconds
        guard !schedule.isEmpty else { return 0 }
        let index = min(schedule.count - 1, count - freeAttemptsBeforeDelay - 1)
        return schedule[index]
    }
}

struct ChannelRateLimitState: Codable, Equatable, Sendable {
    var failedAttempts: Int = 0
    var cooldownUntilWallClock: Date?
    var cooldownUntilContinuousSeconds: TimeInterval?
    var cooldownBootSessionID: String?
    var lastAttemptAt: Date?
}

struct PersistedRateLimitState: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    var passwordState: ChannelRateLimitState
    var recoveryState: ChannelRateLimitState
    var updatedAt: Date
}

struct PersistedRateLimitEnvelope: Codable, Equatable, Sendable {
    let payload: PersistedRateLimitState
    let integrityTag: String
}

struct RateLimitStatus: Equatable, Sendable {
    let channel: AuthorizationAttemptChannel
    let failedAttempts: Int
    let freeAttemptsRemaining: Int
    let remainingCooldownSeconds: TimeInterval
    let wasTamperedOrCorrupted: Bool

    var isLockedOut: Bool {
        remainingCooldownSeconds > 0
    }
}

/// Persistent, clock-tamper-resistant, HMAC-signed rate limiter for password and recovery attempts.
@MainActor
final class AuthorizationRateLimiter {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "AuthorizationRateLimiter")
    static let defaultFileName = "rate_limit_state.json"

    private let policy: RateLimitPolicy
    private let clock: any ClockSource
    private let integrityService: SessionIntegrityService
    private let fileURLProvider: @Sendable () throws -> URL

    private(set) var state: PersistedRateLimitState
    private(set) var detectedTamperOrCorruption = false

    init(
        policy: RateLimitPolicy = .default,
        clock: any ClockSource = SystemClockSource(),
        integrityService: SessionIntegrityService = SessionIntegrityService(),
        fileURL: URL? = nil
    ) {
        self.policy = policy
        self.clock = clock
        self.integrityService = integrityService
        if let fileURL {
            self.fileURLProvider = { fileURL }
        } else {
            let fileName = Self.defaultFileName
            self.fileURLProvider = {
                let dir = try PersistenceContainer.resolveApplicationSupportDirectory()
                return dir.appendingPathComponent(fileName, isDirectory: false)
            }
        }
        self.state = PersistedRateLimitState(
            schemaVersion: PersistedRateLimitState.currentSchemaVersion,
            passwordState: ChannelRateLimitState(),
            recoveryState: ChannelRateLimitState(),
            updatedAt: clock.now
        )
        loadFromDisk()
    }

    func status(for channel: AuthorizationAttemptChannel) -> RateLimitStatus {
        let channelState = stateFor(channel)
        let remaining = computeRemainingCooldown(for: channelState)
        let freeLeft = max(0, policy.freeAttemptsBeforeDelay - channelState.failedAttempts)
        return RateLimitStatus(
            channel: channel,
            failedAttempts: channelState.failedAttempts,
            freeAttemptsRemaining: freeLeft,
            remainingCooldownSeconds: remaining,
            wasTamperedOrCorrupted: detectedTamperOrCorruption
        )
    }

    @discardableResult
    func recordFailedAttempt(for channel: AuthorizationAttemptChannel) -> RateLimitStatus {
        var channelState = stateFor(channel)
        channelState.failedAttempts += 1
        channelState.lastAttemptAt = clock.now

        let delay = policy.delaySeconds(forFailedAttemptCount: channelState.failedAttempts, channel: channel)
        if delay > 0 {
            channelState.cooldownUntilWallClock = clock.now.addingTimeInterval(delay)
            if let uptime = clock.continuousUptimeSeconds, let bootID = clock.bootSessionID {
                channelState.cooldownUntilContinuousSeconds = uptime + delay
                channelState.cooldownBootSessionID = bootID
            } else {
                channelState.cooldownUntilContinuousSeconds = nil
                channelState.cooldownBootSessionID = nil
            }
        } else {
            channelState.cooldownUntilWallClock = nil
            channelState.cooldownUntilContinuousSeconds = nil
            channelState.cooldownBootSessionID = nil
        }

        setState(channelState, for: channel)
        persistToDisk()
        return status(for: channel)
    }

    func recordSuccess(for channel: AuthorizationAttemptChannel) {
        setState(ChannelRateLimitState(), for: channel)
        detectedTamperOrCorruption = false
        persistToDisk()
    }

    func resetAll() {
        state = PersistedRateLimitState(
            schemaVersion: PersistedRateLimitState.currentSchemaVersion,
            passwordState: ChannelRateLimitState(),
            recoveryState: ChannelRateLimitState(),
            updatedAt: clock.now
        )
        detectedTamperOrCorruption = false
        persistToDisk()
    }

    private func computeRemainingCooldown(for channelState: ChannelRateLimitState) -> TimeInterval {
        if let targetCont = channelState.cooldownUntilContinuousSeconds,
           let targetBoot = channelState.cooldownBootSessionID,
           let currentCont = clock.continuousUptimeSeconds,
           let currentBoot = clock.bootSessionID,
           targetBoot == currentBoot {
            return max(0, targetCont - currentCont)
        }
        if let targetWall = channelState.cooldownUntilWallClock {
            return max(0, targetWall.timeIntervalSince(clock.now))
        }
        return 0
    }

    private func stateFor(_ channel: AuthorizationAttemptChannel) -> ChannelRateLimitState {
        switch channel {
        case .password: state.passwordState
        case .recoveryKey: state.recoveryState
        }
    }

    private func setState(_ newState: ChannelRateLimitState, for channel: AuthorizationAttemptChannel) {
        switch channel {
        case .password: state.passwordState = newState
        case .recoveryKey: state.recoveryState = newState
        }
        state.updatedAt = clock.now
    }

    private func loadFromDisk() {
        let url: URL
        do {
            url = try fileURLProvider()
        } catch {
            Self.logger.error("Failed resolving rate limit path: \(error.localizedDescription, privacy: .public)")
            return
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return }

        do {
            let data = try Data(contentsOf: url)
            guard !data.isEmpty else {
                applyTamperFallback(reason: "Rate limit file was empty.")
                return
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let envelope = try decoder.decode(PersistedRateLimitEnvelope.self, from: data)
            guard envelope.payload.schemaVersion == PersistedRateLimitState.currentSchemaVersion else {
                applyTamperFallback(reason: "Unsupported rate limit schema version.")
                return
            }
            let verification = integrityService.verifyCodable(envelope.payload, mac: envelope.integrityTag)
            guard verification.isVerified else {
                applyTamperFallback(reason: verification.failureReason ?? "Rate limit HMAC mismatch.")
                return
            }
            state = envelope.payload
            detectedTamperOrCorruption = false
        } catch {
            applyTamperFallback(reason: "Corrupted rate limit file: \(error.localizedDescription)")
        }
    }

    private func applyTamperFallback(reason: String) {
        Self.logger.warning("Rate limit integrity fallback triggered: \(reason, privacy: .public)")
        detectedTamperOrCorruption = true
        let delay = policy.tamperSafetyCooldownSeconds
        let fallbackChannel = ChannelRateLimitState(
            failedAttempts: policy.freeAttemptsBeforeDelay + 1,
            cooldownUntilWallClock: clock.now.addingTimeInterval(delay),
            cooldownUntilContinuousSeconds: clock.continuousUptimeSeconds.map { $0 + delay },
            cooldownBootSessionID: clock.bootSessionID,
            lastAttemptAt: clock.now
        )
        state = PersistedRateLimitState(
            schemaVersion: PersistedRateLimitState.currentSchemaVersion,
            passwordState: fallbackChannel,
            recoveryState: fallbackChannel,
            updatedAt: clock.now
        )
        persistToDisk()
    }

    private func persistToDisk() {
        do {
            let url = try fileURLProvider()
            let parent = url.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            let tag = try integrityService.signCodable(state)
            let envelope = PersistedRateLimitEnvelope(payload: state, integrityTag: tag)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(envelope)
            try data.write(to: url, options: [.atomic])
        } catch {
            Self.logger.error("Failed persisting rate limit state: \(error.localizedDescription, privacy: .public)")
        }
    }
}
