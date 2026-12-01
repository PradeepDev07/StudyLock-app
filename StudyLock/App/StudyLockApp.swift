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

        let browserViewModel = StudyBrowserViewModel()
        let restrictionEngine = RestrictionEngine(browserViewModel: browserViewModel)
        let persistenceService = SwiftDataSessionPersistenceService(modelContext: container.mainContext)
        let environmentRepository = SwiftDataStudyEnvironmentRepository(modelContext: container.mainContext)
        let engine = SessionEngine(
            persistenceService: persistenceService,
            restrictionEngine: restrictionEngine
        )
        let appCoordinator = AppCoordinator(
            sessionEngine: engine,
            restrictionEngine: restrictionEngine,
            browserViewModel: browserViewModel,
            environmentRepository: environmentRepository
        )
        appCoordinator.performLaunchRecovery()

        self.modelContainer = container
        self.lifecycleMonitor = SystemLifecycleMonitor(engine: engine)
        self.startupError = initError
        self._coordinator = State(initialValue: appCoordinator)
    }

    var body: some Scene {
        WindowGroup("StudyLock") {
            RootContainerView(
                coordinator: coordinator,
                startupError: startupError
            )
            .frame(minWidth: 940, minHeight: 640)
            .onAppear {
                appDelegate.coordinator = coordinator
            }
        }
        .modelContainer(modelContainer)
        .defaultSize(width: 1120, height: 740)
    }
}
