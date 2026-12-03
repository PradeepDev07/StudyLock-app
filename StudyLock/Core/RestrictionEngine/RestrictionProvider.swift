import AppKit
import Foundation
import os

struct WorkspaceApplicationSnapshot: Equatable, Sendable {
    let pid: Int32
    let bundleIdentifier: String?
    let localizedName: String
    let isRegularActivationPolicy: Bool
    let isTerminated: Bool
    let isCurrentApplication: Bool
}

enum AppGuardEvaluation: Equatable, Sendable {
    case protectedSystemProcess
    case nonRegularBackgroundHelper
    case allowedByEnvironment
    case blockedExternalBrowser(reason: String)
    case blockedApplication(reason: String)

    var shouldBlock: Bool {
        switch self {
        case .blockedExternalBrowser, .blockedApplication: true
        case .protectedSystemProcess, .nonRegularBackgroundHelper, .allowedByEnvironment: false
        }
    }
}

struct BlockedAppEvent: Identifiable, Equatable, Sendable {
    let id: UUID
    let bundleIdentifier: String
    let displayName: String
    let action: String
    let timestamp: Date

    init(
        id: UUID = UUID(),
        bundleIdentifier: String,
        displayName: String,
        action: String,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.action = action
        self.timestamp = timestamp
    }
}

/// Pure evaluator deciding whether a running or launched application is allowed under a snapshot.
enum MacOSAppGuardPolicy {
    static let protectedSystemBundleIdentifiers: Set<String> = [
        "com.apple.finder",
        "com.apple.dock",
        "com.apple.loginwindow",
        "com.apple.systemuiserver",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.securityagent",
        "com.apple.usernotificationcenter",
        "com.apple.coreservices.uiagent",
        "com.apple.windowmanager",
        "com.apple.spotlight",
        "com.apple.alf.useragent",
        "com.apple.screencaptureui",
        "com.apple.universalcontrol"
    ]

    static func evaluate(
        application: WorkspaceApplicationSnapshot,
        snapshot: EnvironmentSnapshot,
        selfBundleIdentifier: String?
    ) -> AppGuardEvaluation {
        if application.isCurrentApplication {
            return .protectedSystemProcess
        }

        let normalizedID = application.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if let selfBundleIdentifier, !selfBundleIdentifier.isEmpty, normalizedID == selfBundleIdentifier.lowercased() {
            return .protectedSystemProcess
        }

        if protectedSystemBundleIdentifiers.contains(normalizedID) {
            return .protectedSystemProcess
        }

        guard application.isRegularActivationPolicy else {
            return .nonRegularBackgroundHelper
        }

        let allowedIDs = Set(snapshot.allowedApplications.map(\.normalizedBundleIdentifier))
        if !normalizedID.isEmpty && allowedIDs.contains(normalizedID) {
            return .allowedByEnvironment
        }

        let isExternalBrowser = AllowedApplicationEntry.isKnownBrowser(
            bundleIdentifier: normalizedID,
            displayName: application.localizedName
        )

        if isExternalBrowser {
            if snapshot.restrictionPolicy.blockExternalBrowsers || snapshot.restrictionPolicy.enforceAppGuard {
                return .blockedExternalBrowser(
                    reason: "External browser '\(application.localizedName)' is not in '\(snapshot.environmentName)' allowed apps."
                )
            }
            return .allowedByEnvironment
        }

        if snapshot.restrictionPolicy.enforceAppGuard {
            return .blockedApplication(
                reason: "'\(application.localizedName)' is not in '\(snapshot.environmentName)' allowed apps."
            )
        }

        return .allowedByEnvironment
    }
}

@MainActor
protocol WorkspaceControlling: AnyObject {
    var selfBundleIdentifier: String? { get }
    var isSelfActive: Bool { get }
    var isObserving: Bool { get }
    var currentPresentationOptions: NSApplication.PresentationOptions { get }

    func runningApplications() -> [WorkspaceApplicationSnapshot]
    @discardableResult
    func hideApplication(pid: Int32) -> Bool
    @discardableResult
    func terminateApplication(pid: Int32, force: Bool) -> Bool
    func activateSelf()
    func setPresentationOptions(_ options: NSApplication.PresentationOptions) throws
    func startObserving(
        onLaunch: @escaping @MainActor (WorkspaceApplicationSnapshot) -> Void,
        onActivate: @escaping @MainActor (WorkspaceApplicationSnapshot) -> Void
    )
    func stopObserving()
}

private final class WorkspaceObserverBox: @unchecked Sendable {
    private let lock = NSLock()
    private weak var center: NotificationCenter?
    private var tokens: [NSObjectProtocol] = []
    private var generation: UInt64 = 0

    var hasActiveObservers: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !tokens.isEmpty
    }

    func beginGeneration() -> UInt64 {
        removeAll()
        lock.lock()
        generation &+= 1
        let next = generation
        lock.unlock()
        return next
    }

    func store(center: NotificationCenter, tokens: [NSObjectProtocol], forGeneration expectedGeneration: UInt64) {
        lock.lock()
        guard generation == expectedGeneration else {
            lock.unlock()
            for token in tokens {
                center.removeObserver(token)
            }
            return
        }
        self.center = center
        self.tokens = tokens
        lock.unlock()
    }

    func isActive(generation expectedGeneration: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generation == expectedGeneration && !tokens.isEmpty
    }

    func removeAll() {
        lock.lock()
        generation &+= 1
        let oldCenter = center
        let oldTokens = tokens
        center = nil
        tokens = []
        lock.unlock()

        if let oldCenter {
            for token in oldTokens {
                oldCenter.removeObserver(token)
            }
        }
    }
}

@MainActor
final class LiveWorkspaceController: WorkspaceControlling {
    private let workspace: NSWorkspace
    private let observerBox = WorkspaceObserverBox()

    init(workspace: NSWorkspace = .shared) {
        self.workspace = workspace
    }

    deinit {
        observerBox.removeAll()
    }

    var selfBundleIdentifier: String? {
        Bundle.main.bundleIdentifier
    }

    var isSelfActive: Bool {
        NSApplication.shared.isActive
    }

    var currentPresentationOptions: NSApplication.PresentationOptions {
        NSApplication.shared.presentationOptions
    }

    var isObserving: Bool {
        observerBox.hasActiveObservers
    }

    func runningApplications() -> [WorkspaceApplicationSnapshot] {
        workspace.runningApplications.map(Self.snapshot(from:))
    }

    func hideApplication(pid: Int32) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        return app.hide()
    }

    func terminateApplication(pid: Int32, force: Bool) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else {
            return true
        }
        return force ? app.forceTerminate() : app.terminate()
    }

    func activateSelf() {
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func setPresentationOptions(_ options: NSApplication.PresentationOptions) throws {
        NSApplication.shared.presentationOptions = options
    }

    func startObserving(
        onLaunch: @escaping @MainActor (WorkspaceApplicationSnapshot) -> Void,
        onActivate: @escaping @MainActor (WorkspaceApplicationSnapshot) -> Void
    ) {
        let gen = observerBox.beginGeneration()
        let box = observerBox
        let center = workspace.notificationCenter
        let launchToken = center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: nil
        ) { notification in
            guard box.isActive(generation: gen) else { return }
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let snapshot = app.map(Self.snapshot(from:))
            Self.dispatchToMainActor {
                guard box.isActive(generation: gen), let snapshot else { return }
                onLaunch(snapshot)
            }
        }

        let activateToken = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: nil
        ) { notification in
            guard box.isActive(generation: gen) else { return }
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let snapshot = app.map(Self.snapshot(from:))
            Self.dispatchToMainActor {
                guard box.isActive(generation: gen), let snapshot else { return }
                onActivate(snapshot)
            }
        }

        observerBox.store(center: center, tokens: [launchToken, activateToken], forGeneration: gen)
    }

    func stopObserving() {
        observerBox.removeAll()
    }

    nonisolated private static func snapshot(from app: NSRunningApplication) -> WorkspaceApplicationSnapshot {
        WorkspaceApplicationSnapshot(
            pid: app.processIdentifier,
            bundleIdentifier: app.bundleIdentifier,
            localizedName: app.localizedName ?? app.bundleIdentifier ?? "Unknown App",
            isRegularActivationPolicy: app.activationPolicy == .regular,
            isTerminated: app.isTerminated,
            isCurrentApplication: app == NSRunningApplication.current
        )
    }

    nonisolated private static func dispatchToMainActor(_ action: @escaping @MainActor @Sendable () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                action()
            }
        } else {
            Task { @MainActor in
                action()
            }
        }
    }
}

struct ProviderActivationResult: Equatable, Sendable {
    let providerID: String
    let isActive: Bool
    let detail: String
}

enum ProviderHealthStatus: Equatable, Sendable {
    case inactive
    case active
    case degraded(String)
}

@MainActor
protocol RestrictionProvider: AnyObject {
    var providerID: String { get }
    var isActive: Bool { get }
    var hasResidualEnforcementState: Bool { get }
    var residualEnforcementDetails: [String] { get }
    func isApplicable(for policy: RestrictionPolicy) -> Bool
    func activate(using snapshot: EnvironmentSnapshot) throws -> ProviderActivationResult
    func deactivate() throws
    func healthStatus() -> ProviderHealthStatus
}

extension RestrictionProvider {
    var hasResidualEnforcementState: Bool {
        isActive
    }

    var residualEnforcementDetails: [String] {
        isActive ? ["Provider enforcement remains active."] : []
    }
}

/// Real restriction provider enforcing website allowlists inside StudyLock's WKWebView browser.
@MainActor
final class BrowserRestrictionProvider: RestrictionProvider {
    let providerID = "study_browser_allowlist"
    private(set) var isActive: Bool = false

    private let browserViewModel: StudyBrowserViewModel

    init(browserViewModel: StudyBrowserViewModel) {
        self.browserViewModel = browserViewModel
    }

    func isApplicable(for policy: RestrictionPolicy) -> Bool {
        policy.enforceBrowserAllowlist
    }

    func activate(using snapshot: EnvironmentSnapshot) throws -> ProviderActivationResult {
        browserViewModel.updateConfiguration(
            allowedWebsites: snapshot.allowedWebsites,
            browserSettings: snapshot.browserSettings,
            isEnforcingAllowlist: snapshot.restrictionPolicy.enforceBrowserAllowlist,
            scopeName: snapshot.environmentName,
            isSessionSnapshotLocked: true
        )
        isActive = true
        return ProviderActivationResult(
            providerID: providerID,
            isActive: true,
            detail: "StudyLock browser allowlist active (\(snapshot.allowedWebsites.count) rule(s))."
        )
    }

    func deactivate() throws {
        let shouldClearData = browserViewModel.browserSettings.clearWebsiteDataOnSessionEnd
        isActive = false
        browserViewModel.updateConfiguration(
            allowedWebsites: browserViewModel.allowedWebsites,
            browserSettings: browserViewModel.browserSettings,
            isEnforcingAllowlist: false,
            scopeName: "Open Browser",
            isSessionSnapshotLocked: false
        )
        if shouldClearData {
            browserViewModel.resetBrowserState(clearWebsiteData: true)
        }
    }

    func healthStatus() -> ProviderHealthStatus {
        isActive ? .active : .inactive
    }
}

/// Real unsandboxed macOS App Guard + foreground kiosk presentation provider backed by NSWorkspace.
@MainActor
final class MacOSAppRestrictionProvider: RestrictionProvider {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "MacOSAppRestrictionProvider")
    private static let kioskPresentationOptions: NSApplication.PresentationOptions = [
        .hideDock,
        .disableProcessSwitching,
        .disableForceQuit
    ]

    let providerID = "macos_nsworkspace_app_guard"
    private(set) var lifecycleState: LifecycleState = .inactive
    private(set) var isKioskPresentationEngaged: Bool = false

    var onBlockedAppEvent: (@MainActor (BlockedAppEvent) -> Void)?

    private let workspace: any WorkspaceControlling
    private var activeSnapshot: EnvironmentSnapshot?
    private var activeActivationToken: UUID?
    private var originalPresentationOptions: NSApplication.PresentationOptions?
    private var studyLockAddedPresentationOptions: NSApplication.PresentationOptions = []

    enum LifecycleState: String, Sendable {
        case inactive
        case activating
        case active
        case deactivating
        case cleanupFailed
    }

    var isActive: Bool {
        lifecycleState == .activating || lifecycleState == .active
    }

    var isDeactivating: Bool {
        lifecycleState == .deactivating
    }

    var hasResidualEnforcementState: Bool {
        lifecycleState != .inactive
            || workspace.isObserving
            || isKioskPresentationEngaged
            || !presentationEnforcementDetails.isEmpty
    }

    var residualEnforcementDetails: [String] {
        var details = activeEnforcementDetails
        if lifecycleState != .inactive && details.isEmpty {
            details.append("App Guard cleanup is unverified (state: \(lifecycleState.rawValue)).")
        }
        return details
    }

    private var activeEnforcementDetails: [String] {
        var details: [String] = []
        if workspace.isObserving {
            details.append("NSWorkspace launch/activation observers remain registered.")
        }
        details.append(contentsOf: presentationEnforcementDetails)
        return details
    }

    private var presentationEnforcementDetails: [String] {
        var details: [String] = []
        let presentationOptions = workspace.currentPresentationOptions
        let remainingStudyLockOptions = presentationOptions.intersection(studyLockAddedPresentationOptions)
        if !remainingStudyLockOptions.isEmpty {
            details.append(
                "StudyLock-added NSApplication presentation options remain active: \(Self.describe(remainingStudyLockOptions))."
            )
        }
        if let originalPresentationOptions {
            let missingOriginalOptions = originalPresentationOptions.subtracting(presentationOptions)
            if !missingOriginalOptions.isEmpty {
                details.append(
                    "Original NSApplication presentation options were not restored: \(Self.describe(missingOriginalOptions))."
                )
            }
        }
        return details
    }

    init(workspace: any WorkspaceControlling = LiveWorkspaceController()) {
        self.workspace = workspace
    }

    func isApplicable(for policy: RestrictionPolicy) -> Bool {
        policy.enforceAppGuard || policy.blockExternalBrowsers || policy.enableForegroundKioskOptions
    }

    func activate(using snapshot: EnvironmentSnapshot) throws -> ProviderActivationResult {
        guard lifecycleState == .inactive, !hasResidualEnforcementState else {
            let detail = residualEnforcementDetails.joined(separator: " ")
            throw RestrictionEngineError.activationFailed(
                "Cannot activate App Guard while previous enforcement remains: \(detail)"
            )
        }

        let token = UUID()
        originalPresentationOptions = snapshot.restrictionPolicy.enableForegroundKioskOptions
            ? workspace.currentPresentationOptions
            : nil
        studyLockAddedPresentationOptions = []
        activeActivationToken = token
        activeSnapshot = snapshot
        lifecycleState = .activating

        Self.logger.info("[UnlockTrace] op=appGuardActivate provider=\(self.providerID, privacy: .public) snapshot=\(snapshot.environmentName, privacy: .public) token=\(token.uuidString, privacy: .public)")

        if snapshot.restrictionPolicy.enforceAppGuard || snapshot.restrictionPolicy.blockExternalBrowsers {
            workspace.startObserving(
                onLaunch: { [weak self] app in
                    self?.enforceIfNeeded(for: app, expectedToken: token)
                },
                onActivate: { [weak self] app in
                    self?.enforceIfNeeded(for: app, expectedToken: token)
                }
            )
            for runningApp in workspace.runningApplications() {
                enforceIfNeeded(for: runningApp, expectedToken: token)
            }
        }

        try syncForegroundKioskPresentation()
        lifecycleState = .active

        return ProviderActivationResult(
            providerID: providerID,
            isActive: true,
            detail: "NSWorkspace App Guard active for '\(snapshot.environmentName)'."
        )
    }

    func deactivate() throws {
        let wasActive = isActive
        let wasObserving = workspace.isObserving
        let wasKiosk = isKioskPresentationEngaged
        let presentationOptionsBeforeCleanup = workspace.currentPresentationOptions
        lifecycleState = .deactivating

        activeActivationToken = nil
        activeSnapshot = nil
        workspace.stopObserving()

        var failures: [String] = []

        do {
            try restoreOriginalPresentationOptions()
        } catch {
            failures.append(error.localizedDescription)
        }

        let presentationOptionsAfterCleanup = workspace.currentPresentationOptions
        failures.append(contentsOf: activeEnforcementDetails.filter { detail in
            !failures.contains(where: { $0 == detail })
        })

        guard failures.isEmpty else {
            lifecycleState = .cleanupFailed
            let detail = failures.joined(separator: " ")
            Self.logger.error("[UnlockTrace] op=appGuardDeactivate provider=\(self.providerID, privacy: .public) result=failed observersBefore=\(wasObserving, privacy: .public) observersAfter=\(self.workspace.isObserving, privacy: .public) presentationOptionsBefore=\(presentationOptionsBeforeCleanup.rawValue, privacy: .public) presentationOptionsAfter=\(presentationOptionsAfterCleanup.rawValue, privacy: .public) detail=\(detail, privacy: .public)")
            throw RestrictionEngineError.deactivationFailed(detail)
        }

        lifecycleState = .inactive
        Self.logger.info("[UnlockTrace] op=appGuardDeactivate provider=\(self.providerID, privacy: .public) prevActive=\(wasActive, privacy: .public) prevObserving=\(wasObserving, privacy: .public) nowObserving=\(self.workspace.isObserving, privacy: .public) prevKiosk=\(wasKiosk, privacy: .public) presentationOptionsBefore=\(presentationOptionsBeforeCleanup.rawValue, privacy: .public) presentationOptionsAfter=\(presentationOptionsAfterCleanup.rawValue, privacy: .public) result=deactivated")
    }

    func healthStatus() -> ProviderHealthStatus {
        guard isActive else { return .inactive }
        if let snapshot = activeSnapshot,
           (snapshot.restrictionPolicy.enforceAppGuard || snapshot.restrictionPolicy.blockExternalBrowsers),
           !workspace.isObserving {
            return .degraded("NSWorkspace observer is unexpectedly inactive.")
        }
        return .active
    }

    func syncForegroundKioskPresentation() throws {
        guard isActive, !isDeactivating, let snapshot = activeSnapshot else {
            if originalPresentationOptions != nil {
                try restoreOriginalPresentationOptions()
            }
            return
        }

        if snapshot.restrictionPolicy.enableForegroundKioskOptions && workspace.isSelfActive {
            try applyKioskPresentationOptions()
        } else if isKioskPresentationEngaged {
            try restoreOriginalPresentationOptions()
        }
    }

    private func applyKioskPresentationOptions() throws {
        let original = originalPresentationOptions ?? workspace.currentPresentationOptions
        originalPresentationOptions = original

        studyLockAddedPresentationOptions = Self.kioskPresentationOptions.subtracting(original)
        isKioskPresentationEngaged = true
        var desired = workspace.currentPresentationOptions
        desired.formUnion(original)
        desired.formUnion(Self.kioskPresentationOptions)
        if desired != workspace.currentPresentationOptions {
            try workspace.setPresentationOptions(desired)
        }

        let actual = workspace.currentPresentationOptions
        let missing = desired.subtracting(actual)
        guard missing.isEmpty else {
            throw RestrictionEngineError.activationFailed(
                "NSApplication did not apply required presentation options: \(Self.describe(missing))."
            )
        }

    }

    private func restoreOriginalPresentationOptions() throws {
        guard let originalPresentationOptions else {
            isKioskPresentationEngaged = false
            studyLockAddedPresentationOptions = []
            return
        }

        let current = workspace.currentPresentationOptions
        var desired = current
        desired.subtract(studyLockAddedPresentationOptions)
        desired.formUnion(originalPresentationOptions)
        var writeFailure: String?
        if desired != current {
            do {
                try workspace.setPresentationOptions(desired)
            } catch {
                writeFailure = error.localizedDescription
            }
        }

        let actual = workspace.currentPresentationOptions
        let remainingStudyLockOptions = actual.intersection(studyLockAddedPresentationOptions)
        let missingOriginalOptions = originalPresentationOptions.subtracting(actual)
        guard remainingStudyLockOptions.isEmpty, missingOriginalOptions.isEmpty else {
            isKioskPresentationEngaged = !remainingStudyLockOptions.isEmpty
            throw RestrictionEngineError.deactivationFailed(
                "NSApplication presentation options restore failed\(writeFailure.map { ": \($0)" } ?? ""). \(activeEnforcementDetails.joined(separator: " "))"
            )
        }

        isKioskPresentationEngaged = false
        studyLockAddedPresentationOptions = []
        self.originalPresentationOptions = nil
    }

    private static func describe(_ options: NSApplication.PresentationOptions) -> String {
        var names: [String] = []
        if options.contains(.hideDock) { names.append(".hideDock") }
        if options.contains(.disableProcessSwitching) { names.append(".disableProcessSwitching") }
        if options.contains(.disableForceQuit) { names.append(".disableForceQuit") }
        let knownOptions: NSApplication.PresentationOptions = [
            .hideDock,
            .disableProcessSwitching,
            .disableForceQuit
        ]
        let unknownOptions = options.subtracting(knownOptions)
        if !unknownOptions.isEmpty {
            names.append("other option bits (raw value \(unknownOptions.rawValue))")
        }
        return names.isEmpty ? "none" : names.joined(separator: ", ")
    }

    private func enforceIfNeeded(for app: WorkspaceApplicationSnapshot, expectedToken: UUID) {
        guard !isDeactivating,
              isActive,
              activeActivationToken == expectedToken,
              let snapshot = activeSnapshot,
              !app.isTerminated else {
            let bundleID = app.bundleIdentifier ?? "unknown.bundle"
            Self.logger.debug("[UnlockTrace] op=appGuardIgnoredStaleCallback bundleID=\(bundleID, privacy: .public) isActive=\(self.isActive, privacy: .public) isDeactivating=\(self.isDeactivating, privacy: .public)")
            return
        }
        let evaluation = MacOSAppGuardPolicy.evaluate(
            application: app,
            snapshot: snapshot,
            selfBundleIdentifier: workspace.selfBundleIdentifier
        )

        guard evaluation.shouldBlock else { return }

        let hidden = workspace.hideApplication(pid: app.pid)
        var terminated = workspace.terminateApplication(pid: app.pid, force: false)
        if !terminated {
            terminated = workspace.terminateApplication(pid: app.pid, force: true)
        }

        let actionDescription = terminated
            ? "Terminated"
            : (hidden ? "Hidden (Termination Requested)" : "Flagged")

        let bundleID = app.bundleIdentifier ?? "unknown.bundle"
        Self.logger.info("[UnlockTrace] op=appGuardEnforce bundleID=\(bundleID, privacy: .public) action=\(actionDescription, privacy: .public) pid=\(app.pid, privacy: .public)")
        onBlockedAppEvent?(
            BlockedAppEvent(
                bundleIdentifier: bundleID,
                displayName: app.localizedName,
                action: actionDescription
            )
        )
        workspace.activateSelf()
    }
}
