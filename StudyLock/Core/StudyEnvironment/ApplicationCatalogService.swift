import AppKit
import Foundation
import os
import UniformTypeIdentifiers

struct DiscoveredApplication: Identifiable, Hashable, Sendable {
    var id: String { bundleIdentifier.lowercased() }
    let bundleIdentifier: String
    let displayName: String
    let bundlePath: String
    let isBrowser: Bool

    func toAllowedEntry() -> AllowedApplicationEntry {
        AllowedApplicationEntry(
            bundleIdentifier: bundleIdentifier,
            displayName: displayName,
            bundlePath: bundlePath,
            isBrowser: isBrowser
        )
    }
}

enum ApplicationValidationStatus: Equatable, Sendable {
    case valid(resolvedPath: String)
    case relocated(oldPath: String?, newPath: String)
    case missing(reason: String)
    case invalid(reason: String)

    var isAvailable: Bool {
        switch self {
        case .valid, .relocated: true
        case .missing, .invalid: false
        }
    }

    var statusLabel: String {
        switch self {
        case .valid: "Installed"
        case .relocated: "Moved (Relocated)"
        case .missing: "Missing"
        case .invalid: "Invalid"
        }
    }
}

struct ValidatedApplicationResult: Identifiable, Equatable, Sendable {
    var id: UUID { entry.id }
    let entry: AllowedApplicationEntry
    let status: ApplicationValidationStatus
}

enum ApplicationCatalogError: Error, Equatable, LocalizedError, Sendable {
    case invalidBundle(String)
    case duplicateApplication(String)
    case cannotAddSelf

    var errorDescription: String? {
        switch self {
        case let .invalidBundle(detail):
            detail
        case let .duplicateApplication(name):
            "'\(name)' is already in the allowed applications list."
        case .cannotAddSelf:
            "StudyLock is always permitted during study sessions and does not need to be added."
        }
    }
}

/// Discovers, resolves, validates, and selects native macOS `.app` bundles.
@MainActor
final class ApplicationCatalogService {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "ApplicationCatalogService")

    typealias BundleInspector = @Sendable (URL) -> DiscoveredApplication?
    typealias BundleIDResolver = @Sendable (String) -> URL?
    typealias FileExistsChecker = @Sendable (String) -> Bool

    private let inspectBundle: BundleInspector
    private let resolveBundleID: BundleIDResolver
    private let fileExists: FileExistsChecker
    private let selfBundleIdentifier: String?

    init(
        inspectBundle: @escaping BundleInspector = ApplicationCatalogService.defaultInspectBundle,
        resolveBundleID: @escaping BundleIDResolver = { bundleID in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        },
        fileExists: @escaping FileExistsChecker = { path in
            FileManager.default.fileExists(atPath: path)
        },
        selfBundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) {
        self.inspectBundle = inspectBundle
        self.resolveBundleID = resolveBundleID
        self.fileExists = fileExists
        self.selfBundleIdentifier = selfBundleIdentifier?.lowercased()
    }

    nonisolated static func defaultInspectBundle(at url: URL) -> DiscoveredApplication? {
        guard url.pathExtension.lowercased() == "app" else { return nil }
        guard let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
              !bundleID.isEmpty else {
            return nil
        }

        let displayName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent

        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty ? url.deletingPathExtension().lastPathComponent : trimmedName

        return DiscoveredApplication(
            bundleIdentifier: bundleID,
            displayName: resolvedName,
            bundlePath: url.path,
            isBrowser: AllowedApplicationEntry.isKnownBrowser(bundleIdentifier: bundleID, displayName: resolvedName)
        )
    }

    nonisolated static func defaultSearchDirectories() -> [URL] {
        let userApps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        return [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            userApps,
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true)
        ]
    }

    /// Scans standard macOS application directories asynchronously and returns deduplicated installed apps.
    func discoverInstalledApplications(directories: [URL]? = nil) async -> [DiscoveredApplication] {
        let roots = directories ?? Self.defaultSearchDirectories()
        let selfID = selfBundleIdentifier
        let inspector = inspectBundle

        return await Task.detached(priority: .userInitiated) {
            var seenBundleIDs = Set<String>()
            var results: [DiscoveredApplication] = []
            let fm = FileManager.default

            for root in roots {
                guard fm.fileExists(atPath: root.path) else { continue }
                let urls = Self.enumerateAppBundles(in: root, maxDepth: 2, fileManager: fm)
                for appURL in urls {
                    guard let info = inspector(appURL) else { continue }
                    let normalizedID = info.bundleIdentifier.lowercased()
                    if let selfID, normalizedID == selfID { continue }
                    if seenBundleIDs.insert(normalizedID).inserted {
                        results.append(info)
                    }
                }
            }

            return results.sorted {
                $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        }.value
    }

    nonisolated private static func enumerateAppBundles(
        in directory: URL,
        maxDepth: Int,
        fileManager: FileManager
    ) -> [URL] {
        guard maxDepth >= 0 else { return [] }
        var collected: [URL] = []
        let keys: [URLResourceKey] = [.isDirectoryKey]
        guard let children = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        for child in children {
            if child.pathExtension.lowercased() == "app" {
                collected.append(child)
            } else if maxDepth > 0 {
                let isDir = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir {
                    collected.append(contentsOf: enumerateAppBundles(in: child, maxDepth: maxDepth - 1, fileManager: fileManager))
                }
            }
        }
        return collected
    }

    /// Presents a native macOS `NSOpenPanel` filtered to `.app` bundles.
    func pickApplicationsWithOpenPanel() -> Result<[AllowedApplicationEntry], ApplicationCatalogError> {
        let panel = NSOpenPanel()
        panel.title = "Select Allowed Applications"
        panel.message = "Choose one or more macOS applications to allow during study sessions."
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK else {
            return .success([])
        }

        var entries: [AllowedApplicationEntry] = []
        for url in panel.urls {
            switch entry(fromBundleURL: url) {
            case let .success(appEntry):
                entries.append(appEntry)
            case let .failure(error):
                return .failure(error)
            }
        }
        return .success(entries)
    }

    func entry(fromBundleURL url: URL) -> Result<AllowedApplicationEntry, ApplicationCatalogError> {
        guard let discovered = inspectBundle(url) else {
            return .failure(.invalidBundle("'\(url.lastPathComponent)' is not a valid macOS application bundle with a bundle identifier."))
        }
        if let selfBundleIdentifier, discovered.bundleIdentifier.lowercased() == selfBundleIdentifier {
            return .failure(.cannotAddSelf)
        }
        return .success(discovered.toAllowedEntry())
    }

    /// Appends unique applications while rejecting duplicates (case-insensitive bundle ID) and self.
    func addApplications(
        _ incoming: [AllowedApplicationEntry],
        to existing: [AllowedApplicationEntry]
    ) -> Result<[AllowedApplicationEntry], ApplicationCatalogError> {
        var updated = existing
        var seen = Set(existing.map(\.normalizedBundleIdentifier))

        for item in incoming {
            let trimmedID = item.bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedID.isEmpty else {
                return .failure(.invalidBundle("Application '\(item.displayName)' does not have a valid bundle identifier."))
            }
            if let selfBundleIdentifier, trimmedID.lowercased() == selfBundleIdentifier {
                return .failure(.cannotAddSelf)
            }
            let key = trimmedID.lowercased()
            guard seen.insert(key).inserted else {
                return .failure(.duplicateApplication(item.displayName))
            }
            updated.append(item)
        }

        return .success(updated)
    }

    /// Validates an existing entry against disk and LaunchServices, detecting moved or deleted apps.
    func validate(_ entry: AllowedApplicationEntry) -> ValidatedApplicationResult {
        let trimmedID = entry.bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else {
            return ValidatedApplicationResult(entry: entry, status: .invalid(reason: "Missing bundle identifier."))
        }

        if let storedPath = entry.bundlePath, !storedPath.isEmpty {
            let storedURL = URL(fileURLWithPath: storedPath)
            if fileExists(storedPath), let inspected = inspectBundle(storedURL) {
                if inspected.bundleIdentifier.caseInsensitiveCompare(trimmedID) == .orderedSame {
                    var updated = entry
                    updated.displayName = inspected.displayName
                    updated.isBrowser = inspected.isBrowser
                    return ValidatedApplicationResult(entry: updated, status: .valid(resolvedPath: storedPath))
                }
            }
        }

        // Stored path is missing or mismatched — try locating via LaunchServices bundle ID.
        if let relocatedURL = resolveBundleID(trimmedID),
           fileExists(relocatedURL.path),
           let inspected = inspectBundle(relocatedURL) {
            var updated = entry
            updated.bundlePath = relocatedURL.path
            updated.displayName = inspected.displayName
            updated.isBrowser = inspected.isBrowser
            return ValidatedApplicationResult(
                entry: updated,
                status: .relocated(oldPath: entry.bundlePath, newPath: relocatedURL.path)
            )
        }

        let detail: String
        if let storedPath = entry.bundlePath, !storedPath.isEmpty {
            detail = "Application not found at '\(storedPath)' and could not be located by bundle ID '\(trimmedID)'."
        } else {
            detail = "Application '\(trimmedID)' is not currently installed on this Mac."
        }
        Self.logger.warning("Application validation failed for \(trimmedID, privacy: .public): \(detail, privacy: .public)")
        return ValidatedApplicationResult(entry: entry, status: .missing(reason: detail))
    }

    func validateAll(_ entries: [AllowedApplicationEntry]) -> [ValidatedApplicationResult] {
        entries.map(validate)
    }

    /// Resolves the live application icon on macOS, returning a safe generic fallback when unavailable.
    func icon(for entry: AllowedApplicationEntry) -> NSImage {
        if let path = entry.bundlePath, fileExists(path) {
            return NSWorkspace.shared.icon(forFile: path)
        }
        if let resolved = resolveBundleID(entry.bundleIdentifier), fileExists(resolved.path) {
            return NSWorkspace.shared.icon(forFile: resolved.path)
        }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }
}
