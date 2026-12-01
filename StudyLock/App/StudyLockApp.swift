import SwiftData
import SwiftUI

@main
struct StudyLockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var coordinator = AppCoordinator()

    private let modelContainer: ModelContainer
    private let startupError: String?

    init() {
        do {
            let container = try PersistenceContainer.makeContainer(inMemory: false)
            try SeedDataProvider.seedIfNeeded(in: container.mainContext)
            self.modelContainer = container
            self.startupError = nil
        } catch {
            // Fall back to an in-memory container so the app can still launch and surface the storage error cleanly.
            guard let fallback = try? PersistenceContainer.makeContainer(inMemory: true) else {
                fatalError("Failed to initialize both persistent and in-memory ModelContainer: \(error)")
            }
            try? SeedDataProvider.seedIfNeeded(in: fallback.mainContext)
            self.modelContainer = fallback
            self.startupError = error.localizedDescription
        }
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
