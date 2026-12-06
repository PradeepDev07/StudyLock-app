import Foundation
import os

protocol LaunchctlControlling: Sendable {
    func bootstrap(plistURL: URL) throws
    func bootout(label: String, plistURL: URL) throws
}

enum WatchdogError: Error, Equatable, LocalizedError, Sendable {
    case launchctlFailed(String)
    case fileOperationFailed(String)
    case cannotDisableWhileArmed

    var errorDescription: String? {
        switch self {
        case let .launchctlFailed(detail):
            "launchctl operation failed: \(detail)"
        case let .fileOperationFailed(detail):
            "Watchdog file operation failed: \(detail)"
        case .cannotDisableWhileArmed:
            "Force-quit protection cannot be disabled while a locked session is armed."
        }
    }
}

struct SystemLaunchctlController: LaunchctlControlling {
    func bootstrap(plistURL: URL) throws {
        let domain = "gui/\(getuid())"
        try runLaunchctl(arguments: ["bootstrap", domain, plistURL.path], ignoreNotLoadedError: false)
    }

    func bootout(label: String, plistURL: URL) throws {
        let domain = "gui/\(getuid())"
        try runLaunchctl(arguments: ["bootout", "\(domain)/\(label)"], ignoreNotLoadedError: true)
    }

    private func runLaunchctl(arguments: [String], ignoreNotLoadedError: Bool) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        let errPipe = Pipe()
        process.standardError = errPipe
        process.standardOutput = Pipe()

        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errMsg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if ignoreNotLoadedError && (errMsg.contains("Could not find service") || process.terminationStatus == 3 || process.terminationStatus == 113) {
                return
            }
            throw WatchdogError.launchctlFailed(errMsg.isEmpty ? "exit code \(process.terminationStatus)" : errMsg)
        }
    }
}

struct WatchdogStatusSnapshot: Equatable, Sendable {
    let isEnabled: Bool
    let isPlistInstalled: Bool
    let isArmed: Bool
    let didTripLoopBreaker: Bool
    let lastError: String?
}

@MainActor
protocol WatchdogControlling: AnyObject {
    var status: WatchdogStatusSnapshot { get }
    func setEnabled(_ enabled: Bool) throws
    func armForActiveSession()
    func disarm(reason: String)
    func recordLaunchAndCheckLoopBreaker(hasPersistedLock: Bool) -> Bool
    func uninstallCompletely() throws
}

/// macOS LaunchAgent watchdog (`PathState` `KeepAlive` on `watchdog_armed.flag`).
///
/// Force Quit (Cmd+Opt+Esc, Activity Monitor, or `kill -9`) sends `SIGKILL`, so it can never be
/// intercepted by `applicationShouldTerminate`. To close that bypass, StudyLock now installs the
/// LaunchAgent automatically for every locked session and arms it immediately, regardless of the
/// user's "keep installed between sessions" preference. `launchd` relaunches the app after an
/// unexpected kill, and launch recovery restores the lock before the UI becomes usable.
///
/// The persistent opt-in only controls whether the plist remains installed while StudyLock is idle.
/// The rapid-relaunch loop breaker records a broken launch loop but never removes protection
/// while a locked session is persisted.
@MainActor
@Observable
final class WatchdogService: WatchdogControlling {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "WatchdogService")
    static let launchAgentLabel = "com.studylock.watchdog"
    static let throttleIntervalSeconds = 15
    static let maxRelaunchesInWindow = 3
    static let loopWindowSeconds: TimeInterval = 90
    static let maxRelaunchesWithPersistedLock = 8
    static let persistedLockWindowSeconds: TimeInterval = 180

    private(set) var isEnabled: Bool = false
    private(set) var isPlistInstalled: Bool = false
    private(set) var isArmed: Bool = false
    private(set) var didTripLoopBreaker: Bool = false
    private(set) var lastError: String?

    private let launchAgentDirectoryURL: URL
    private let supportDirectoryURL: URL
    private let appBundlePathProvider: @Sendable () -> String
    private let appBundleIdentifierProvider: @Sendable () -> String
    private let launchctl: any LaunchctlControlling
    private let clock: any ClockSource
    private let auditLog: SecurityAuditLog?

    var status: WatchdogStatusSnapshot {
        WatchdogStatusSnapshot(
            isEnabled: isEnabled,
            isPlistInstalled: isPlistInstalled,
            isArmed: isArmed,
            didTripLoopBreaker: didTripLoopBreaker,
            lastError: lastError
        )
    }

    var plistURL: URL {
        launchAgentDirectoryURL.appendingPathComponent("\(Self.launchAgentLabel).plist", isDirectory: false)
    }

    var armedFlagURL: URL {
        supportDirectoryURL.appendingPathComponent("watchdog_armed.flag", isDirectory: false)
    }

    private var relaunchHistoryURL: URL {
        supportDirectoryURL.appendingPathComponent("watchdog_relaunch_history.json", isDirectory: false)
    }

    init(
        launchAgentDirectoryURL: URL? = nil,
        supportDirectoryURL: URL? = nil,
        appBundlePathProvider: @escaping @Sendable () -> String = { Bundle.main.bundlePath },
        appBundleIdentifierProvider: @escaping @Sendable () -> String = { Bundle.main.bundleIdentifier ?? "com.studylock.app" },
        launchctl: any LaunchctlControlling = SystemLaunchctlController(),
        clock: any ClockSource = SystemClockSource(),
        auditLog: SecurityAuditLog? = nil,
        initiallyEnabled: Bool = false
    ) {
        self.launchAgentDirectoryURL = launchAgentDirectoryURL ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        if let supportDirectoryURL {
            self.supportDirectoryURL = supportDirectoryURL
        } else {
            self.supportDirectoryURL = (try? PersistenceContainer.resolveApplicationSupportDirectory())
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/StudyLock", isDirectory: true)
        }
        self.appBundlePathProvider = appBundlePathProvider
        self.appBundleIdentifierProvider = appBundleIdentifierProvider
        self.launchctl = launchctl
        self.clock = clock
        self.auditLog = auditLog
        self.isEnabled = initiallyEnabled
        refreshFileState()
    }

    func refreshFileState() {
        isPlistInstalled = FileManager.default.fileExists(atPath: plistURL.path)
        isArmed = FileManager.default.fileExists(atPath: armedFlagURL.path)
    }

    func setEnabled(_ enabled: Bool) throws {
        lastError = nil
        if enabled {
            try installAndRegisterPlist()
            isEnabled = true
            didTripLoopBreaker = false
            auditLog?.record(
                eventType: .watchdogStateChanged,
                outcome: .success,
                safeContext: "LaunchAgent force-quit protection enabled by user."
            )
        } else {
            guard !isArmed else {
                // This is a deliberate refusal, not a protection failure: do not overwrite
                // lastError and make the status card look broken.
                throw WatchdogError.cannotDisableWhileArmed
            }
            try uninstallCompletely()
            isEnabled = false
            auditLog?.record(
                eventType: .watchdogStateChanged,
                outcome: .success,
                safeContext: "LaunchAgent force-quit protection disabled and removed by user."
            )
        }
        refreshFileState()
    }

    /// Installs (if needed) and arms the LaunchAgent for the lifetime of a locked session.
    ///
    /// This is intentionally independent of `isEnabled`: Force Quit is a SIGKILL and bypasses
    /// `applicationShouldTerminate`, so a session-start arm is the only reliable way to have
    /// launchd resume the lock after an unexpected kill. When the user has not opted into a
    /// permanent install, `disarm` removes the transient plist again when the session ends.
    func armForActiveSession() {
        do {
            if !FileManager.default.fileExists(atPath: supportDirectoryURL.path) {
                try FileManager.default.createDirectory(at: supportDirectoryURL, withIntermediateDirectories: true)
            }
            // Always refresh the registration. A user may have booted the agent out manually,
            // or a previous transient install may exist without being loaded.
            try installAndRegisterPlist()
            try Data("armed\n".utf8).write(to: armedFlagURL, options: [.atomic])
            isArmed = true
            lastError = nil
            auditLog?.record(
                eventType: .watchdogStateChanged,
                outcome: .success,
                safeContext: isEnabled
                    ? "Force-quit protection armed for locked session (persistent install)."
                    : "Force-quit protection armed for locked session (session-only install)."
            )
        } catch {
            Self.logger.error("Failed arming watchdog: \(error.localizedDescription, privacy: .public)")
            lastError = error.localizedDescription
            auditLog?.record(
                eventType: .watchdogStateChanged,
                outcome: .failure,
                safeContext: "Failed to arm force-quit protection: \(error.localizedDescription)"
            )
        }
    }

    func disarm(reason: String) {
        do {
            if FileManager.default.fileExists(atPath: armedFlagURL.path) {
                try FileManager.default.removeItem(at: armedFlagURL)
            }
            isArmed = false
            if !isEnabled {
                try removeTransientInstallationIfNeeded()
            }
        } catch {
            Self.logger.error("Failed disarming watchdog (\(reason, privacy: .public)): \(error.localizedDescription, privacy: .public)")
            lastError = error.localizedDescription
        }
    }

    /// Detects rapid unexpected crash/relaunch loops. A persisted lock is never disarmed by the
    /// loop breaker, otherwise repeatedly force-quitting the app would be a one-step bypass.
    func recordLaunchAndCheckLoopBreaker(hasPersistedLock: Bool) -> Bool {
        refreshFileState()
        guard isArmed else { return false }

        let now = clock.now
        let window = hasPersistedLock ? Self.persistedLockWindowSeconds : Self.loopWindowSeconds
        let limit = hasPersistedLock ? Self.maxRelaunchesWithPersistedLock : Self.maxRelaunchesInWindow
        var timestamps = loadRelaunchTimestamps().filter {
            now.timeIntervalSince($0) >= 0 && now.timeIntervalSince($0) <= window
        }
        timestamps.append(now)
        saveRelaunchTimestamps(timestamps)

        if timestamps.count >= limit {
            didTripLoopBreaker = true
            if hasPersistedLock {
                auditLog?.record(
                    eventType: .watchdogStateChanged,
                    outcome: .warning,
                    safeContext: "Rapid relaunch loop detected (\(timestamps.count) launches within \(Int(window))s). Force-quit protection remains armed because a locked session is persisted."
                )
                return true
            }
            disarm(reason: "Rapid relaunch loop breaker tripped")
            auditLog?.record(
                eventType: .watchdogStateChanged,
                outcome: .warning,
                safeContext: "Watchdog loop breaker tripped (\(timestamps.count) launches within \(Int(window))s); watchdog disarmed."
            )
            return true
        }
        return false
    }

    /// Removes a session-only plist so an idle StudyLock leaves no background item behind.
    private func removeTransientInstallationIfNeeded() throws {
        guard !isEnabled else { return }
        do {
            try launchctl.bootout(label: Self.launchAgentLabel, plistURL: plistURL)
        } catch {
            Self.logger.warning("launchctl bootout warning during transient watchdog removal: \(error.localizedDescription, privacy: .public)")
        }
        if FileManager.default.fileExists(atPath: plistURL.path) {
            try FileManager.default.removeItem(at: plistURL)
        }
        if FileManager.default.fileExists(atPath: relaunchHistoryURL.path) {
            try? FileManager.default.removeItem(at: relaunchHistoryURL)
        }
        isPlistInstalled = false
    }

    func uninstallCompletely() throws {
        disarm(reason: "Watchdog uninstall")
        do {
            try launchctl.bootout(label: Self.launchAgentLabel, plistURL: plistURL)
        } catch {
            Self.logger.warning("launchctl bootout warning during uninstall: \(error.localizedDescription, privacy: .public)")
        }
        do {
            if FileManager.default.fileExists(atPath: plistURL.path) {
                try FileManager.default.removeItem(at: plistURL)
            }
            if FileManager.default.fileExists(atPath: relaunchHistoryURL.path) {
                try FileManager.default.removeItem(at: relaunchHistoryURL)
            }
        } catch {
            lastError = error.localizedDescription
            throw WatchdogError.fileOperationFailed(error.localizedDescription)
        }
        isEnabled = false
        refreshFileState()
    }

    func buildLaunchAgentPlistDictionary() -> [String: Any] {
        // A short-lived "open" command combined with KeepAlive.PathState is restarted every
        // ThrottleInterval for as long as the flag exists, which would steal focus all session.
        // Instead run one long-lived watcher that only opens StudyLock when its process is gone.
        // Launch by bundle identifier first when running from an App Translocation path (that
        // temp path is dead after Force Quit), otherwise prefer the exact recorded app path.
        let bundleID = appBundleIdentifierProvider()
        let appPath = appBundlePathProvider()
        let openCommand = appPath.contains("/AppTranslocation/")
            ? "/usr/bin/open -b \"$2\" >/dev/null 2>&1 || /usr/bin/open -a \"$3\" >/dev/null 2>&1"
            : "/usr/bin/open -a \"$3\" >/dev/null 2>&1 || /usr/bin/open -b \"$2\" >/dev/null 2>&1"
        let watcherScript = [
            "while [ -f \"$1\" ]; do",
            "  if ! /usr/bin/pgrep -x StudyLock >/dev/null 2>&1; then",
            "    \(openCommand)",
            "    exit 0",
            "  fi",
            "  /bin/sleep 2",
            "done"
        ].joined(separator: "\n")
        return [
            "Label": Self.launchAgentLabel,
            "ProgramArguments": [
                "/bin/sh", "-c", watcherScript, "studylock-watchdog",
                armedFlagURL.path, bundleID, appPath
            ],
            "KeepAlive": [
                "PathState": [
                    armedFlagURL.path: true
                ]
            ],
            "ThrottleInterval": Self.throttleIntervalSeconds,
            "ProcessType": "Interactive",
            "RunAtLoad": false
        ]
    }

    private func installAndRegisterPlist() throws {
        do {
            if !FileManager.default.fileExists(atPath: launchAgentDirectoryURL.path) {
                try FileManager.default.createDirectory(at: launchAgentDirectoryURL, withIntermediateDirectories: true)
            }
            if !FileManager.default.fileExists(atPath: supportDirectoryURL.path) {
                try FileManager.default.createDirectory(at: supportDirectoryURL, withIntermediateDirectories: true)
            }
            let plistDict = buildLaunchAgentPlistDictionary()
            let data = try PropertyListSerialization.data(fromPropertyList: plistDict, format: .xml, options: 0)
            try data.write(to: plistURL, options: [.atomic])
        } catch {
            lastError = error.localizedDescription
            throw WatchdogError.fileOperationFailed(error.localizedDescription)
        }

        do {
            try launchctl.bootout(label: Self.launchAgentLabel, plistURL: plistURL)
            try launchctl.bootstrap(plistURL: plistURL)
        } catch {
            lastError = error.localizedDescription
            throw WatchdogError.launchctlFailed(error.localizedDescription)
        }
        isPlistInstalled = true
    }

    private func loadRelaunchTimestamps() -> [Date] {
        guard FileManager.default.fileExists(atPath: relaunchHistoryURL.path) else {
            return []
        }
        do {
            let data = try Data(contentsOf: relaunchHistoryURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode([Date].self, from: data)
        } catch {
            Self.logger.error("Failed reading watchdog relaunch history: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    private func saveRelaunchTimestamps(_ dates: [Date]) {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(dates)
            try data.write(to: relaunchHistoryURL, options: [.atomic])
        } catch {
            Self.logger.error("Failed writing watchdog relaunch history: \(error.localizedDescription, privacy: .public)")
        }
    }
}
