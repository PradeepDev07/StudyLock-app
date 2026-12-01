import Foundation
import os

protocol LaunchctlControlling: Sendable {
    func bootstrap(plistURL: URL) throws
    func bootout(label: String, plistURL: URL) throws
}

enum WatchdogError: Error, Equatable, LocalizedError, Sendable {
    case launchctlFailed(String)
    case fileOperationFailed(String)

    var errorDescription: String? {
        switch self {
        case let .launchctlFailed(detail):
            "launchctl operation failed: \(detail)"
        case let .fileOperationFailed(detail):
            "Watchdog file operation failed: \(detail)"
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
    func recordLaunchAndCheckLoopBreaker() -> Bool
    func uninstallCompletely() throws
}

/// Optional, opt-in macOS LaunchAgent watchdog (`PathState` `KeepAlive` on `watchdog_armed.flag`).
/// Disabled by default; includes rapid-relaunch loop protection and clean one-click removal.
@MainActor
@Observable
final class WatchdogService: WatchdogControlling {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "WatchdogService")
    static let launchAgentLabel = "com.studylock.watchdog"
    static let throttleIntervalSeconds = 15
    static let maxRelaunchesInWindow = 3
    static let loopWindowSeconds: TimeInterval = 90

    private(set) var isEnabled: Bool = false
    private(set) var isPlistInstalled: Bool = false
    private(set) var isArmed: Bool = false
    private(set) var didTripLoopBreaker: Bool = false
    private(set) var lastError: String?

    private let launchAgentDirectoryURL: URL
    private let supportDirectoryURL: URL
    private let appBundlePathProvider: @Sendable () -> String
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
                safeContext: "Optional LaunchAgent watchdog enabled by user."
            )
        } else {
            try uninstallCompletely()
            isEnabled = false
            auditLog?.record(
                eventType: .watchdogStateChanged,
                outcome: .success,
                safeContext: "Optional LaunchAgent watchdog disabled and removed by user."
            )
        }
        refreshFileState()
    }

    func armForActiveSession() {
        guard isEnabled else {
            disarm(reason: "Watchdog disabled")
            return
        }
        do {
            if !FileManager.default.fileExists(atPath: supportDirectoryURL.path) {
                try FileManager.default.createDirectory(at: supportDirectoryURL, withIntermediateDirectories: true)
            }
            if !FileManager.default.fileExists(atPath: plistURL.path) {
                try installAndRegisterPlist()
            }
            try Data("armed\n".utf8).write(to: armedFlagURL, options: [.atomic])
            isArmed = true
            lastError = nil
        } catch {
            Self.logger.error("Failed arming watchdog: \(error.localizedDescription, privacy: .public)")
            lastError = error.localizedDescription
        }
    }

    func disarm(reason: String) {
        do {
            if FileManager.default.fileExists(atPath: armedFlagURL.path) {
                try FileManager.default.removeItem(at: armedFlagURL)
            }
            isArmed = false
        } catch {
            Self.logger.error("Failed disarming watchdog (\(reason, privacy: .public)): \(error.localizedDescription, privacy: .public)")
            lastError = error.localizedDescription
        }
    }

    /// Detects rapid unexpected crash/relaunch loops and automatically disarms the flag to protect system usability.
    func recordLaunchAndCheckLoopBreaker() -> Bool {
        refreshFileState()
        guard isArmed else { return false }

        let now = clock.now
        var timestamps = loadRelaunchTimestamps().filter {
            now.timeIntervalSince($0) >= 0 && now.timeIntervalSince($0) <= Self.loopWindowSeconds
        }
        timestamps.append(now)
        saveRelaunchTimestamps(timestamps)

        if timestamps.count >= Self.maxRelaunchesInWindow {
            didTripLoopBreaker = true
            disarm(reason: "Rapid relaunch loop breaker tripped")
            auditLog?.record(
                eventType: .watchdogStateChanged,
                outcome: .warning,
                safeContext: "Watchdog loop breaker tripped (\(timestamps.count) launches within \(Int(Self.loopWindowSeconds))s); watchdog disarmed."
            )
            return true
        }
        return false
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
        [
            "Label": Self.launchAgentLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", appBundlePathProvider()],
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
