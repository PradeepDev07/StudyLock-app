import SwiftData
import SwiftUI

@main
struct StudyLockApp: App {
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
            // Fall back to an in-memory container so the app can still launch and surface the storage error cleanly.
            guard let fallback = try? PersistenceContainer.makeContainer(inMemory: true) else {
                fatalError("Failed to initialize both persistent and in-memory ModelContainer: \(error)")
            }
            do {
                try SeedDataProvider.seedIfNeeded(in: fallback.mainContext)
            } catch {
                // Keep fallback container usable even if seeding fails.
            }
            container = fallback
            initError = error.localizedDescription
        }

        let persistenceService = SwiftDataSessionPersistenceService(modelContext: container.mainContext)
        let engine = SessionEngine(persistenceService: persistenceService)
        let appCoordinator = AppCoordinator(sessionEngine: engine)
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
