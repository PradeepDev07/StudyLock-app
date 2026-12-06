import AppKit
import os
import SwiftData
import SwiftUI

@main
struct StudyLockApp: App {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "StudyLockApp")
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var coordinator: AppCoordinator

    private let modelContainer: ModelContainer
    private let lifecycleMonitor: SystemLifecycleMonitor
    private let startupError: String?

    init() {
        let container: ModelContainer
        let initError: String?

        do {
            let persistent = try PersistenceContainer.makeContainer(inMemory: false)
            try SeedDataProvider.seedIfNeeded(in: persistent.mainContext)
            container = persistent
            initError = nil
        } catch {
            Self.logger.error("Persistent container or seed initialization failed: \(error.localizedDescription, privacy: .public)")
            let fallback: ModelContainer
            do {
                fallback = try PersistenceContainer.makeContainer(inMemory: true)
            } catch let fallbackError {
                fatalError("Failed to initialize both persistent (\(error)) and in-memory (\(fallbackError)) ModelContainer")
            }

            var combinedError = "Local database initialization failed (\(error.localizedDescription)). Running in temporary in-memory mode."
            do {
                try SeedDataProvider.seedIfNeeded(in: fallback.mainContext)
            } catch let seedError {
                Self.logger.error("Fallback seed initialization failed: \(seedError.localizedDescription, privacy: .public)")
                combinedError += " Default presets could not be seeded (\(seedError.localizedDescription))."
            }
            container = fallback
            initError = combinedError
        }

        let keychainStore = LegacyMacOSKeychainStore()
        let integrityService = SessionIntegrityService(keychain: keychainStore)
        let auditLog = SecurityAuditLog(integrityService: integrityService)
        let rateLimiter = AuthorizationRateLimiter(integrityService: integrityService)
        let guardianService = GuardianAuthorizationService(
            keychain: keychainStore,
            rateLimiter: rateLimiter,
            auditLog: auditLog,
            integrityService: integrityService
        )

        var watchdogInitiallyEnabled = false
        var initialAppearance: AppearancePreference = .system
        do {
            let prefs = try container.mainContext.fetch(FetchDescriptor<AppPreferences>())
            watchdogInitiallyEnabled = prefs.first?.watchdogEnabled ?? false
            initialAppearance = prefs.first?.preferredAppearance ?? .system
        } catch {
            Self.logger.error("Failed reading AppPreferences for startup configuration: \(error.localizedDescription, privacy: .public)")
        }
        let watchdogService = WatchdogService(auditLog: auditLog, initiallyEnabled: watchdogInitiallyEnabled)
        let themeManager = ThemeManager(initialPreference: initialAppearance)

        let browserController = BrowserController()
        let restrictionEngine = RestrictionEngine(
            browserController: browserController,
            recoveryStore: RestrictionRecoveryStore(integrityService: integrityService),
            auditLog: auditLog
        )
        let persistenceService = SwiftDataSessionPersistenceService(modelContext: container.mainContext)
        let environmentRepository = SwiftDataStudyEnvironmentRepository(modelContext: container.mainContext)
        let engine = SessionEngine(
            persistenceService: persistenceService,
            snapshotStore: ActiveSessionSnapshotStore(integrityService: integrityService),
            restrictionEngine: restrictionEngine,
            integrityService: integrityService,
            guardianService: guardianService,
            auditLog: auditLog,
            watchdogService: watchdogService
        )
        let appCoordinator = AppCoordinator(
            sessionEngine: engine,
            restrictionEngine: restrictionEngine,
            browserController: browserController,
            environmentRepository: environmentRepository,
            guardianService: guardianService,
            integrityService: integrityService,
            auditLog: auditLog,
            watchdogService: watchdogService,
            themeManager: themeManager
        )
        appCoordinator.performLaunchRecovery()

        self.modelContainer = container
        self.lifecycleMonitor = SystemLifecycleMonitor(engine: engine)
        self.startupError = initError
        self._coordinator = State(initialValue: appCoordinator)
        // Attach before the window appears so an immediate Cmd+Q cannot slip past the
        // applicationShouldTerminate lock check during the first render.
        appDelegate.coordinator = appCoordinator
    }

    var body: some Scene {
        WindowGroup("StudyLock") {
            RootContainerView(
                coordinator: coordinator,
                startupError: startupError
            )
            .frame(minWidth: 760, minHeight: 540)
            .onAppear {
                appDelegate.coordinator = coordinator
            }
        }
        .modelContainer(modelContainer)
        .defaultSize(width: 1180, height: 760)
        .commands {
            SidebarCommands()

            CommandGroup(replacing: .newItem) {
                Button("New Study Session") {
                    coordinator.openNewSession()
                }
                .keyboardShortcut("n", modifiers: .command)
            }

            CommandGroup(after: .sidebar) {
                Divider()
                Button("Quick Open…") {
                    coordinator.isCommandPalettePresented = true
                }
                .keyboardShortcut("k", modifiers: .command)
            }

            CommandMenu("Go") {
                Button("Dashboard") { coordinator.navigate(to: .dashboard) }
                    .keyboardShortcut("1", modifiers: .command)
                    .disabled(!coordinator.visibleSidebarSections.contains(.dashboard))
                Button("New Session") { coordinator.navigate(to: .sessionSetup) }
                    .keyboardShortcut("2", modifiers: .command)
                    .disabled(!coordinator.visibleSidebarSections.contains(.sessionSetup))
                Button("Active Session") { coordinator.navigate(to: .activeSession) }
                    .keyboardShortcut("3", modifiers: .command)
                    .disabled(!coordinator.visibleSidebarSections.contains(.activeSession))
                Button("Study Browser") { coordinator.navigate(to: .browser) }
                    .keyboardShortcut("4", modifiers: .command)
                    .disabled(!coordinator.visibleSidebarSections.contains(.browser))
                Divider()
                Button("Environments") { coordinator.navigate(to: .environments) }
                    .keyboardShortcut("5", modifiers: .command)
                    .disabled(!coordinator.visibleSidebarSections.contains(.environments))
                Button("Presets") { coordinator.navigate(to: .presets) }
                    .keyboardShortcut("6", modifiers: .command)
                    .disabled(!coordinator.visibleSidebarSections.contains(.presets))
                Button("History") { coordinator.navigate(to: .history) }
                    .keyboardShortcut("7", modifiers: .command)
                    .disabled(!coordinator.visibleSidebarSections.contains(.history))
                Divider()
                Button("Settings") { coordinator.navigate(to: .settings) }
                    .keyboardShortcut("8", modifiers: .command)
                    .disabled(!coordinator.visibleSidebarSections.contains(.settings))
            }

            CommandGroup(replacing: .appTermination) {
                Button("Quit StudyLock") {
                    NSApplication.shared.terminate(nil)
                }
                .keyboardShortcut("q", modifiers: .command)
                .disabled(coordinator.isSessionLocked && !coordinator.allowControlledQuit)
            }
        }
    }
}
