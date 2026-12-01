import Foundation

/// Thread-safe handle allowing nonisolated `deinit` to cancel an active Swift concurrency task.
private final class TaskCancellationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Never>?

    func replace(with newTask: Task<Void, Never>?) {
        lock.lock()
        let previous = task
        task = newTask
        lock.unlock()
        previous?.cancel()
    }

    func cancelAll() {
        replace(with: nil)
    }
}

/// Coordinates a single structured periodic tick task without storing or decrementing counters.
@MainActor
final class SessionClockMonitor {
    private let taskBox = TaskCancellationBox()
    private(set) var isRunning = false

    deinit {
        taskBox.cancelAll()
    }

    func start(
        tickInterval: Duration = .seconds(1),
        onTick: @escaping @MainActor () -> Void
    ) {
        stop()
        isRunning = true

        let task = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: tickInterval)
                } catch {
                    break
                }
                guard !Task.isCancelled, let self, self.isRunning else {
                    break
                }
                onTick()
            }
        }
        taskBox.replace(with: task)
    }

    func stop() {
        isRunning = false
        taskBox.cancelAll()
    }
}
