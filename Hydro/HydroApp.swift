import SwiftUI
import SwiftData
#if canImport(AppIntents)
import AppIntents
#endif
#if os(iOS) && canImport(BackgroundTasks)
import BackgroundTasks
#endif

/// Hydro: iOS 17+ Hydration Tracking App
#if !SWIFT_PACKAGE
@main
struct HydroApp: App {
    private let sharedModelContainer: ModelContainer
    @StateObject private var hydrationService: HydrationService
    @StateObject private var reminderManager = ReminderNotificationManager.shared
    @State private var showingSplashScreen = true

    init() {
        HydroWidgetStore.migrateSharedPreferencesIfNeeded()
        let (container, _) = HydroModelContainerFactory.makeSharedAppContainer(defaults: HydroWidgetStore.sharedDefaults())
        self.sharedModelContainer = container
        WatchSyncManager.shared.configure(modelContainer: container)
        WatchSyncManager.shared.activate()

        let service = HydrationService(modelContext: container.mainContext)
        service.seedDefaultContainersIfNeeded()
        service.refreshWidgetSnapshot(dailyGoalMl: HydroWidgetStore.effectiveDailyGoalMl(), forceReload: true)
        _hydrationService = StateObject(wrappedValue: service)

        ReminderNotificationManager.shared.configure(modelContainer: container, hydrationService: service)
        ReminderNotificationManager.shared.registerCategoriesAndDelegate()
        HealthKitService.shared.configure(modelContainer: container, hydrationService: service)
        AdaptiveGoalCoordinator.shared.configure(hydrationService: service)
        #if canImport(AppIntents)
        HydroShortcutsProvider.updateAppShortcutParameters()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                MainTabView()
                    .environmentObject(hydrationService)
                    .environmentObject(reminderManager)
                    .environmentObject(AdaptiveGoalCoordinator.shared)
                    .defaultAppStorage(HydroWidgetStore.sharedDefaults())

                if showingSplashScreen {
                    SplashScreenView {
                        showingSplashScreen = false
                    }
                    .zIndex(1)
                    .transition(.opacity)
                }
            }
        }
        .modelContainer(sharedModelContainer)
        #if os(iOS) && canImport(BackgroundTasks)
        .backgroundTask(.appRefresh(ReminderNotificationManager.refreshTaskIdentifier)) {
            await Self.handleBackgroundRefresh()
        }
        #endif
    }

    #if os(iOS) && canImport(BackgroundTasks)
    @MainActor
    private static func handleBackgroundRefresh() async {
        scheduleNextBackgroundRefresh()
        await ReminderNotificationManager.shared.evaluateAndSchedule()
    }

    static func scheduleNextBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: ReminderNotificationManager.refreshTaskIdentifier)
        request.earliestBeginDate = Date.now.addingTimeInterval(3600)
        try? BGTaskScheduler.shared.submit(request)
    }
    #endif
}
#endif

/// Root tab navigation container for Hydro.
struct MainTabView: View {
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            ContentView()
                .tabItem {
                    Label(L10n.string("Today"), systemImage: "drop.fill")
                }

            HistoryView()
                .tabItem {
                    Label(L10n.string("History"), systemImage: "chart.bar.fill")
                }

            SettingsView()
                .tabItem {
                    Label(L10n.string("Settings"), systemImage: "gearshape.fill")
                }
        }
        .tint(Color.blue)
        .task {
            WatchSyncManager.shared.activate()
            await ReminderNotificationManager.shared.evaluateAndSchedule()
            await HealthKitService.shared.refreshAuthorizationStatus()
            if HealthKitService.shared.isHealthKitEnabled {
                await HealthKitService.shared.syncNow()
            }
            await AdaptiveGoalCoordinator.shared.refreshIfEnabled()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                WatchSyncManager.shared.syncFullState()
                Task {
                    await ReminderNotificationManager.shared.evaluateAndSchedule()
                    await HealthKitService.shared.refreshAuthorizationStatus()
                    if HealthKitService.shared.isHealthKitEnabled {
                        await HealthKitService.shared.syncNow()
                    }
                    await AdaptiveGoalCoordinator.shared.refreshIfEnabled()
                }
            } else if newPhase == .background {
                #if !SWIFT_PACKAGE && os(iOS) && canImport(BackgroundTasks)
                HydroApp.scheduleNextBackgroundRefresh()
                #endif
            }
        }
    }
}

#Preview {
    let container = try! HydroModelContainerFactory.makeContainer(inMemory: true)
    let service = HydrationService(modelContext: container.mainContext, watchSyncManager: nil)
    service.seedDefaultContainersIfNeeded()
    return MainTabView()
        .modelContainer(container)
        .environmentObject(service)
        .environmentObject(ReminderNotificationManager.shared)
        .environmentObject(AdaptiveGoalCoordinator.shared)
}
