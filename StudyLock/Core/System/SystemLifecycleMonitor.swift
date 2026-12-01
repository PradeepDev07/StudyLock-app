import AppKit
import Foundation

private final class ObserverTokenBox: @unchecked Sendable {
    private let lock = NSLock()
    private var workspaceCenter: NotificationCenter?
    private var appCenter: NotificationCenter?
    private var workspaceTokens: [NSObjectProtocol] = []
    private var appTokens: [NSObjectProtocol] = []

    func store(
        workspaceCenter: NotificationCenter,
        appCenter: NotificationCenter,
        workspace: [NSObjectProtocol],
        app: [NSObjectProtocol]
    ) {
        lock.lock()
        self.workspaceCenter = workspaceCenter
        self.appCenter = appCenter
        workspaceTokens = workspace
        appTokens = app
        lock.unlock()
    }

    func removeAll() {
        lock.lock()
        let wsCenter = workspaceCenter
        let aCenter = appCenter
        let ws = workspaceTokens
        let app = appTokens
        workspaceCenter = nil
        appCenter = nil
        workspaceTokens = []
        appTokens = []
        lock.unlock()

        if let wsCenter {
            for token in ws {
                wsCenter.removeObserver(token)
            }
        }
        if let aCenter {
            for token in app {
                aCenter.removeObserver(token)
            }
        }
    }
}

/// Bridges macOS system sleep/wake and application lifecycle notifications to `SessionEngine`.
@MainActor
final class SystemLifecycleMonitor {
    private let tokenBox = ObserverTokenBox()
    private weak var engine: SessionEngine?
    private let workspaceNotificationCenter: NotificationCenter
    private let appNotificationCenter: NotificationCenter

    init(
        engine: SessionEngine,
        workspaceNotificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        appNotificationCenter: NotificationCenter = .default
    ) {
        self.engine = engine
        self.workspaceNotificationCenter = workspaceNotificationCenter
        self.appNotificationCenter = appNotificationCenter
        registerObservers()
    }

    deinit {
        tokenBox.removeAll()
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

    private func registerObservers() {
        let willSleep = workspaceNotificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            Self.dispatchToMainActor { [weak self] in
                self?.engine?.handleSystemWillSleep()
            }
        }

        let didWake = workspaceNotificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            Self.dispatchToMainActor { [weak self] in
                self?.engine?.handleSystemDidWake()
            }
        }

        let didBecomeActive = appNotificationCenter.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            Self.dispatchToMainActor { [weak self] in
                self?.engine?.handleAppDidBecomeActive()
            }
        }

        let didResignActive = appNotificationCenter.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            Self.dispatchToMainActor { [weak self] in
                self?.engine?.handleAppWillResignActive()
            }
        }

        let willTerminate = appNotificationCenter.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            Self.dispatchToMainActor { [weak self] in
                self?.engine?.handleAppWillTerminate()
            }
        }

        tokenBox.store(
            workspaceCenter: workspaceNotificationCenter,
            appCenter: appNotificationCenter,
            workspace: [willSleep, didWake],
            app: [didBecomeActive, didResignActive, willTerminate]
        )
    }
}
