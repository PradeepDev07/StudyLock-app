import AppKit
import Foundation

private final class ObserverTokenBox: @unchecked Sendable {
    private let lock = NSLock()
    private var workspaceTokens: [NSObjectProtocol] = []
    private var appTokens: [NSObjectProtocol] = []

    func store(workspace: [NSObjectProtocol], app: [NSObjectProtocol]) {
        lock.lock()
        workspaceTokens = workspace
        appTokens = app
        lock.unlock()
    }

    func removeAll() {
        lock.lock()
        let ws = workspaceTokens
        let app = appTokens
        workspaceTokens = []
        appTokens = []
        lock.unlock()

        let wsCenter = NSWorkspace.shared.notificationCenter
        for token in ws {
            wsCenter.removeObserver(token)
        }
        let appCenter = NotificationCenter.default
        for token in app {
            appCenter.removeObserver(token)
        }
    }
}

/// Bridges macOS system sleep/wake and application lifecycle notifications to `SessionEngine`.
@MainActor
final class SystemLifecycleMonitor {
    private let tokenBox = ObserverTokenBox()
    private weak var engine: SessionEngine?

    init(engine: SessionEngine) {
        self.engine = engine
        registerObservers()
    }

    deinit {
        tokenBox.removeAll()
    }

    private func registerObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        let appCenter = NotificationCenter.default

        let willSleep = wsCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.engine?.handleSystemWillSleep()
            }
        }

        let didWake = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.engine?.handleSystemDidWake()
            }
        }

        let didBecomeActive = appCenter.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.engine?.handleAppDidBecomeActive()
            }
        }

        let willTerminate = appCenter.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.engine?.handleAppWillTerminate()
            }
        }

        tokenBox.store(workspace: [willSleep, didWake], app: [didBecomeActive, willTerminate])
    }
}
