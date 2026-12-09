import SwiftUI
import SwiftData

/// HydroWatch: watchOS 10+ Companion & Standalone Hydration Tracker
@main
struct HydroWatchApp: App {
    private let sharedModelContainer: ModelContainer
    @StateObject private var hydrationService: HydrationService

    init() {
        let (container, _) = HydroModelContainerFactory.makeAppContainer()
        self.sharedModelContainer = container
        WatchSyncManager.shared.configure(modelContainer: container)
        WatchSyncManager.shared.activate()

        let service = HydrationService(modelContext: container.mainContext)
        service.seedDefaultContainersIfNeeded()
        _hydrationService = StateObject(wrappedValue: service)
    }

    var body: some Scene {
        WindowGroup {
            WatchMainView()
                .environmentObject(hydrationService)
        }
        .modelContainer(sharedModelContainer)
    }
}

/// Vertical-paged root container for Apple Watch navigation across Dashboard, Logs, and Settings.
struct WatchMainView: View {
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            WatchContentView()
            WatchLogsView()
            WatchSettingsView()
        }
        .tabViewStyle(.verticalPage)
        .tint(Color.blue)
        .task {
            WatchSyncManager.shared.activate()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                WatchSyncManager.shared.syncFullState()
            }
        }
    }
}

#Preview {
    let container = try! HydroModelContainerFactory.makeContainer(inMemory: true)
    let service = HydrationService(modelContext: container.mainContext, watchSyncManager: nil)
    service.seedDefaultContainersIfNeeded()
    return WatchMainView()
        .modelContainer(container)
        .environmentObject(service)
}
