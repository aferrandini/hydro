import Foundation
import SwiftData
#if canImport(AppIntents)
import AppIntents
#endif

/// Shared `@MainActor` execution layer for watchOS Smart Stack widget actions,
/// persisting into the Watch App Group SwiftData store, updating snapshots, and
/// queuing `PendingSyncOperation` items for WatchConnectivity delivery to iPhone.
@MainActor
enum WatchWidgetExecutor {
    struct LogOutcome: Equatable {
        let logID: UUID
        let addedAmountMl: Int
        let snapshot: HydroWidgetSnapshot
        let queuedPendingCount: Int
    }

    @discardableResult
    static func logQuick250Ml(
        modelContext: ModelContext? = nil,
        defaults: UserDefaults? = nil,
        referenceDate: Date = .now,
        reloadWidgetsHandler: (() -> Void)? = nil
    ) throws -> LogOutcome {
        let resolvedDefaults = defaults ?? HydroWidgetStore.sharedDefaults()
        HydroWidgetStore.migrateSharedPreferencesIfNeeded(to: resolvedDefaults)

        let retainedContainer: ModelContainer?
        let context: ModelContext
        if let modelContext {
            retainedContainer = nil
            context = modelContext
        } else {
            let built = HydroModelContainerFactory.makeSharedAppContainer(defaults: resolvedDefaults)
            retainedContainer = built.container
            context = built.container.mainContext
        }
        defer { _ = retainedContainer }

        let service: HydrationService
        #if HYDRO_WIDGET_EXTENSION
        service = HydrationService(
            modelContext: context,
            defaults: resolvedDefaults,
            widgetDefaults: resolvedDefaults,
            reloadWidgetsHandler: reloadWidgetsHandler
        )
        #else
        service = HydrationService(
            modelContext: context,
            watchSyncManager: nil,
            defaults: resolvedDefaults,
            widgetDefaults: resolvedDefaults,
            reloadWidgetsHandler: reloadWidgetsHandler
        )
        #endif

        let glassContainer = service.fetchContainers(activeOnly: false).first {
            $0.persistenceKey.caseInsensitiveCompare(ContainerPreset.glass.rawValue) == .orderedSame
                || $0.presetKey == ContainerPreset.glass.rawValue
        }

        let log = try service.addLog(
            amountMl: 250.0,
            containerType: ContainerPreset.glass.rawValue,
            timestamp: referenceDate,
            source: .watchWidget,
            container: glassContainer
        )

        let snapshot = service.buildWidgetSnapshot(
            dailyGoalMl: HydroWidgetStore.effectiveDailyGoalMl(userDefaults: resolvedDefaults),
            referenceDate: referenceDate
        )
        HydroWidgetStore.saveSnapshot(
            todayTotalMl: snapshot.todayTotalMl,
            dailyGoalMl: snapshot.dailyGoalMl,
            date: snapshot.updatedAt,
            lastLog: snapshot.lastLog,
            recentLogs: snapshot.recentLogs,
            paceStatus: snapshot.paceStatus,
            expectedMl: snapshot.expectedMl,
            deltaMl: snapshot.deltaMl,
            userDefaults: resolvedDefaults
        )
        if let reloadWidgetsHandler {
            reloadWidgetsHandler()
        } else {
            HydroWidgetStore.reloadWidgets(force: true, throttleDefaults: resolvedDefaults)
        }

        let pendingQueue = WatchSyncPendingStore.enqueue(
            .upsert(WatchWaterLogDTO(from: log)),
            to: resolvedDefaults
        )

        return LogOutcome(
            logID: log.id,
            addedAmountMl: Int(log.amountMl.rounded()),
            snapshot: snapshot,
            queuedPendingCount: pendingQueue.count
        )
    }
}

#if canImport(AppIntents)
/// Fixed zero-config `+250 ml` interactive Smart Stack AppIntent for `HydroWatchWidget`.
@available(iOS 17.0, macOS 14.0, watchOS 10.0, *)
struct LogWatch250MlIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("Log 250 ml from Watch")
    static let description = IntentDescription(LocalizedStringResource("Adds a 250 ml glass of water from your Apple Watch Smart Stack."))
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = try WatchWidgetExecutor.logQuick250Ml()
        return .result()
    }
}
#endif
