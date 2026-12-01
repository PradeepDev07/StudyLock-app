import Foundation
@testable import StudyLock

final class InMemoryKeychainStore: KeychainCredentialStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [KeychainAccount: Data] = [:]
    var simulatedReadError: Error?
    var simulatedWriteError: Error?
    var simulatedDeleteError: Error?

    func readData(for account: KeychainAccount) throws -> Data? {
        lock.lock()
        defer { lock.unlock() }
        if let simulatedReadError { throw simulatedReadError }
        return storage[account]
    }

    func writeData(_ data: Data, for account: KeychainAccount) throws {
        lock.lock()
        defer { lock.unlock() }
        if let simulatedWriteError { throw simulatedWriteError }
        storage[account] = data
    }

    func delete(account: KeychainAccount) throws {
        lock.lock()
        defer { lock.unlock() }
        if let simulatedDeleteError { throw simulatedDeleteError }
        storage.removeValue(forKey: account)
    }

    func exists(account: KeychainAccount) throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let simulatedReadError { throw simulatedReadError }
        return storage[account] != nil
    }
}

final class MockLaunchctlController: LaunchctlControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var _bootstrappedURLs: [URL] = []
    private var _bootedOutLabels: [String] = []
    var shouldFailBootstrap = false

    var bootstrappedURLs: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return _bootstrappedURLs
    }

    var bootedOutLabels: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _bootedOutLabels
    }

    func bootstrap(plistURL: URL) throws {
        lock.lock()
        defer { lock.unlock() }
        if shouldFailBootstrap {
            throw WatchdogError.launchctlFailed("Simulated bootstrap failure")
        }
        _bootstrappedURLs.append(plistURL)
    }

    func bootout(label: String, plistURL: URL) throws {
        lock.lock()
        defer { lock.unlock() }
        _bootedOutLabels.append(label)
    }
}
