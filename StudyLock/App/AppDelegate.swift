import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var coordinator: AppCoordinator?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let coordinator, coordinator.isSessionLocked else {
            return .terminateNow
        }

        if coordinator.allowDevelopmentQuit {
            return .terminateNow
        }

        coordinator.showingQuitBlockedNotice = true
        NSApp.activate(ignoringOtherApps: true)
        return .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.sessionEngine.handleAppWillTerminate()
    }
}
