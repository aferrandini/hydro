import Testing
import Foundation
import SwiftData
@testable import Hydro

@Suite("Watch Widget Complications & Smart Stack Tests")
struct WatchWidgetAndComplicationsTests {
    private let spanish = Locale(identifier: "es")

    private func makeIsolatedDefaults() throws -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "com.ferrandini.hydro.watchwidget.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        return (defaults, suiteName)
    }

    @Test("Watch Smart Stack +250 ml executor logs through HydrationService, updates snapshot, and enqueues WatchSync pending op")
    @MainActor
    func watchSmartStackQuickAddLogsUpdatesSnapshotAndQueuesSync() throws {
        let container = try HydroModelContainerFactory.makeContainer(inMemory: true)
        let (defaults, suite) = try makeIsolatedDefaults()
        defer {
            _ = container
            defaults.removePersistentDomain(forName: suite)
        }

        defaults.set(2000.0, forKey: HydroWidgetStore.dailyGoalKey)
        defaults.set(8, forKey: HydroWidgetStore.startHourKey)
        defaults.set(22, forKey: HydroWidgetStore.endHourKey)

        let service = HydrationService(
            modelContext: container.mainContext,
            watchSyncManager: nil,
            defaults: defaults,
            widgetDefaults: defaults
        )
        service.seedDefaultContainersIfNeeded()

        var reloadCount = 0
        let now = Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2026, month: 12, day: 12, hour: 12, minute: 0)
        )!

        let outcome = try WatchWidgetExecutor.logQuick250Ml(
            modelContext: container.mainContext,
            defaults: defaults,
            referenceDate: now,
            reloadWidgetsHandler: { reloadCount += 1 }
        )

        #expect(outcome.addedAmountMl == 250)
        #expect(outcome.queuedPendingCount == 1)
        #expect(reloadCount >= 1)
        #expect(outcome.snapshot.effectiveTotalMl(referenceDate: now) == 250)

        let persistedLogs = try container.mainContext.fetch(FetchDescriptor<WaterLog>())
        #expect(persistedLogs.count == 1)
        #expect(persistedLogs[0].id == outcome.logID)
        #expect(persistedLogs[0].amountMl == 250)
        #expect(persistedLogs[0].source == IntakeSource.watchWidget.rawValue)

        // Verify shared WatchSyncManager sees the queued operation and flushes without duplicating UUIDs
        let watchSync = WatchSyncManager(userDefaults: defaults)
        #expect(watchSync.pendingOperationsCount == 1)

        var deliveredPayload: WatchSyncPayload?
        let flushed = watchSync.flushPendingOperations { payload in
            deliveredPayload = payload
            return true
        }
        #expect(flushed == true)
        #expect(watchSync.pendingOperationsCount == 0)
        #expect(deliveredPayload?.logs.count == 1)
        #expect(deliveredPayload?.logs.first?.id == outcome.logID)
        #expect(deliveredPayload?.logs.first?.source == IntakeSource.watchWidget.rawValue)
    }

    @Test("Watch complication snapshot resets to 0 ml at midnight rollover")
    func watchComplicationMidnightReset() {
        let calendar = Calendar(identifier: .gregorian)
        let beforeMidnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 23, minute: 55))!
        let afterMidnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 0, minute: 0))!

        let logSummary = WidgetLogSummary(
            id: UUID(),
            amountMl: 250,
            containerName: "Vaso",
            containerIcon: "drop.fill",
            timestamp: beforeMidnight
        )
        let snapshot = HydroWidgetSnapshot(
            todayTotalMl: 1750,
            dailyGoalMl: 2000,
            updatedAt: beforeMidnight,
            lastLog: logSummary,
            recentLogs: [logSummary],
            paceStatus: .onTrack,
            expectedMl: 1700,
            deltaMl: 50
        )

        #expect(snapshot.effectiveTotalMl(referenceDate: beforeMidnight, calendar: calendar) == 1750)
        #expect(snapshot.percentage(referenceDate: beforeMidnight, calendar: calendar) == 87)

        #expect(snapshot.effectiveTotalMl(referenceDate: afterMidnight, calendar: calendar) == 0)
        #expect(snapshot.percentage(referenceDate: afterMidnight, calendar: calendar) == 0)
        #expect(snapshot.remainingMl(referenceDate: afterMidnight, calendar: calendar) == 2000)
        #expect(snapshot.effectiveRecentLogs(referenceDate: afterMidnight, calendar: calendar).isEmpty)
    }

    @Test("Watch App Group store migration preserves pre-existing Watch default.store logs")
    @MainActor
    func watchLegacyStoreMigrationToAppGroup() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
            .appendingPathComponent("hydro-watch-migration-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let watchSandboxStoreURL = tempDir.appendingPathComponent("default.store")
        let watchGroupStoreURL = tempDir.appendingPathComponent("WatchAppGroup/Hydro.store")

        let legacyID = UUID()
        let timestamp = Date(timeIntervalSince1970: 1_797_000_000)
        do {
            let v2Container = try HydroModelContainerFactory.makeContainer(url: watchSandboxStoreURL, inMemory: false)
            v2Container.mainContext.insert(
                WaterLog(
                    id: legacyID,
                    timestamp: timestamp,
                    amountMl: 500,
                    containerType: "Bottle",
                    source: IntakeSource.watchQuickAdd.rawValue
                )
            )
            try v2Container.mainContext.save()
        }

        let copied = try HydroModelContainerFactory.migrateLegacyStoreIfNeeded(
            from: watchSandboxStoreURL,
            to: watchGroupStoreURL,
            fileManager: fm
        )
        #expect(copied == true)

        let reopenedGroup = try HydroModelContainerFactory.makeContainer(url: watchGroupStoreURL, inMemory: false)
        defer { _ = reopenedGroup }
        let logs = try reopenedGroup.mainContext.fetch(FetchDescriptor<WaterLog>())
        #expect(logs.count == 1)
        #expect(logs[0].id == legacyID)
        #expect(logs[0].amountMl == 500)
        #expect(logs[0].source == IntakeSource.watchQuickAdd.rawValue)
    }

    @Test("Watch Widget complication and watchWidget source strings translate cleanly to Spanish")
    func watchWidgetSpanishLocalization() {
        #expect(IntakeSource.watchWidget.localizedLabel(locale: spanish) == "Apple Watch · Widget")
        #expect(L10n.string("Watch Hydration", locale: spanish) == "Hidratación en Watch")
        #expect(L10n.string("Log 250 ml from Watch", locale: spanish) == "Registrar 250 ml desde el Watch")
        #expect(
            L10n.string("View your hydration progress and log +250 ml from your Watch.", locale: spanish)
                == "Consulta tu progreso de hidratación y registra +250 ml desde tu Watch."
        )
    }
}
