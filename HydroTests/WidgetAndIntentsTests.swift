import Testing
import Foundation
import SwiftData
@testable import Hydro

@Suite("Phase 5 Shared Store, Interactive Widgets & Siri Intents Tests")
struct WidgetAndIntentsTests {
    private let spanish = Locale(identifier: "es")

    private func makeIsolatedDefaults() throws -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "com.ferrandini.hydro.phase5.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        return (defaults, suiteName)
    }

    @Test("Legacy SQLite SwiftData store migrates non-destructively into shared App Group path")
    @MainActor
    func legacyStoreNonDestructiveMigration() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("hydro-migration-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let legacyURL = tempRoot.appendingPathComponent("Legacy/default.store")
        let sharedURL = tempRoot.appendingPathComponent("AppGroup/Library/Application Support/Hydro.store")
        try fm.createDirectory(at: legacyURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let fixedDate = Date(timeIntervalSince1970: 1_796_500_000)
        do {
            let legacyContainer = try HydroModelContainerFactory.makeContainer(url: legacyURL, inMemory: false)
            let legacyContext = legacyContainer.mainContext
            legacyContext.insert(WaterLog(timestamp: fixedDate, amountMl: 500, containerType: "Bottle", source: IntakeSource.iosQuickAdd.rawValue))
            legacyContext.insert(WaterLog(timestamp: fixedDate.addingTimeInterval(600), amountMl: 250, containerType: "Glass", source: IntakeSource.iosApp.rawValue))
            try legacyContext.save()
        }

        let didMigrate = try HydroModelContainerFactory.migrateLegacyStoreIfNeeded(from: legacyURL, to: sharedURL, fileManager: fm)
        #expect(didMigrate == true)
        #expect(fm.fileExists(atPath: legacyURL.path))
        #expect(fm.fileExists(atPath: sharedURL.path))

        // Running migration a second time must be a safe no-op
        let didMigrateAgain = try HydroModelContainerFactory.migrateLegacyStoreIfNeeded(from: legacyURL, to: sharedURL, fileManager: fm)
        #expect(didMigrateAgain == false)

        let migratedContainer = try HydroModelContainerFactory.makeContainer(url: sharedURL, inMemory: false)
        defer { _ = migratedContainer }
        let fetched = try migratedContainer.mainContext.fetch(FetchDescriptor<WaterLog>(sortBy: [SortDescriptor(\.timestamp)]))
        #expect(fetched.count == 2)
        #expect(fetched[0].amountMl == 500)
        #expect(fetched[1].amountMl == 250)
    }

    @Test("Shared UserDefaults migrates dailyGoalMl and active schedule hours once without overwriting newer shared values")
    func sharedPreferencesOneTimeMigration() throws {
        let (legacyDefaults, legacySuite) = try makeIsolatedDefaults()
        let (sharedDefaults, sharedSuite) = try makeIsolatedDefaults()
        defer {
            legacyDefaults.removePersistentDomain(forName: legacySuite)
            sharedDefaults.removePersistentDomain(forName: sharedSuite)
        }

        legacyDefaults.set(2750.0, forKey: HydroWidgetStore.dailyGoalKey)
        legacyDefaults.set(7, forKey: HydroWidgetStore.startHourKey)
        legacyDefaults.set(21, forKey: HydroWidgetStore.endHourKey)

        HydroWidgetStore.migrateSharedPreferencesIfNeeded(from: legacyDefaults, to: sharedDefaults)

        #expect(HydroWidgetStore.effectiveDailyGoalMl(userDefaults: sharedDefaults) == 2750.0)
        #expect(HydroWidgetStore.effectiveActiveHours(userDefaults: sharedDefaults) == (7, 21))

        // Subsequent changes in sharedDefaults must NOT be overwritten by legacyDefaults
        sharedDefaults.set(3000.0, forKey: HydroWidgetStore.dailyGoalKey)
        HydroWidgetStore.migrateSharedPreferencesIfNeeded(from: legacyDefaults, to: sharedDefaults)
        #expect(HydroWidgetStore.effectiveDailyGoalMl(userDefaults: sharedDefaults) == 3000.0)
    }

    @Test("Enriched HydroWidgetSnapshot preserves backward-compatible v1 decoding and resets logs at midnight")
    func enrichedSnapshotCompatibilityAndMidnightReset() throws {
        // 1. Legacy v1 JSON payload without recentLogs / lastLog / paceStatus
        let legacyDate = Date(timeIntervalSince1970: 1_796_500_000)
        let encoder = JSONEncoder()
        let legacyStruct = ["todayTotalMl": 1200.0, "dailyGoalMl": 2000.0, "updatedAt": legacyDate.timeIntervalSinceReferenceDate]
        let legacyData = try encoder.encode(legacyStruct)
        let decodedLegacy = try JSONDecoder().decode(HydroWidgetSnapshot.self, from: legacyData)
        #expect(decodedLegacy.todayTotalMl == 1200.0)
        #expect(decodedLegacy.recentLogs.isEmpty)
        #expect(decodedLegacy.lastLog == nil)
        #expect(decodedLegacy.paceStatus == nil)

        // 2. Enriched snapshot clears logs & totals across midnight
        let calendar = Calendar(identifier: .gregorian)
        let yesterday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 21, minute: 0))!
        let today = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 0, minute: 5))!

        let logSummary = WidgetLogSummary(
            id: UUID(),
            amountMl: 500,
            containerName: "Botella",
            containerIcon: "waterbottle.fill",
            timestamp: yesterday
        )
        let enriched = HydroWidgetSnapshot(
            todayTotalMl: 1750,
            dailyGoalMl: 2000,
            updatedAt: yesterday,
            lastLog: logSummary,
            recentLogs: [logSummary],
            paceStatus: .onTrack,
            expectedMl: 1700,
            deltaMl: 50
        )

        #expect(enriched.effectiveRecentLogs(referenceDate: yesterday, calendar: calendar).count == 1)
        #expect(enriched.effectiveLastLog(referenceDate: yesterday, calendar: calendar) == logSummary)
        #expect(enriched.effectiveTotalMl(referenceDate: today, calendar: calendar) == 0)
        #expect(enriched.effectiveRecentLogs(referenceDate: today, calendar: calendar).isEmpty)
        #expect(enriched.effectiveLastLog(referenceDate: today, calendar: calendar) == nil)
    }

    @Test("Interactive Widget & Siri Intent executor logs through HydrationService, updates recent logs + pace, and rejects invalid inputs")
    @MainActor
    func intentExecutorLogsValidatesAndPopulatesSnapshot() throws {
        let container = try HydroModelContainerFactory.makeContainer(inMemory: true)
        let (defaults, suite) = try makeIsolatedDefaults()
        defer {
            _ = container
            defaults.removePersistentDomain(forName: suite)
        }
        defaults.set(2000.0, forKey: HydroWidgetStore.dailyGoalKey)
        defaults.set(8, forKey: HydroWidgetStore.startHourKey)
        defaults.set(22, forKey: HydroWidgetStore.endHourKey)

        let service = HydroIntentExecutor.makeService(modelContext: container.mainContext, defaults: defaults)
        service.seedDefaultContainersIfNeeded()

        let baseTime = Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2026, month: 12, day: 9, hour: 13, minute: 0)
        )!

        // Widget +250ml action
        let widgetOutcome = try HydroIntentExecutor.logWater(
            amountMl: 250,
            containerType: ContainerPreset.glass.rawValue,
            source: .widget,
            modelContext: container.mainContext,
            defaults: defaults,
            referenceDate: baseTime
        )
        #expect(widgetOutcome.addedAmountMl == 250)
        #expect(widgetOutcome.snapshot.recentLogs.count == 1)

        // Siri +500ml, +750ml, and custom +350ml
        _ = try HydroIntentExecutor.logWater(
            amountMl: 500,
            containerType: ContainerPreset.bottle.rawValue,
            source: .siri,
            modelContext: container.mainContext,
            defaults: defaults,
            referenceDate: baseTime.addingTimeInterval(60)
        )
        _ = try HydroIntentExecutor.logWater(
            amountMl: 750,
            containerType: ContainerPreset.flask.rawValue,
            source: .siri,
            modelContext: container.mainContext,
            defaults: defaults,
            referenceDate: baseTime.addingTimeInterval(120)
        )
        let finalOutcome = try HydroIntentExecutor.logWater(
            amountMl: 350,
            containerType: ContainerPreset.mug.rawValue,
            source: .siri,
            modelContext: container.mainContext,
            defaults: defaults,
            referenceDate: baseTime.addingTimeInterval(180)
        )

        // Total is 250 + 500 + 750 + 350 = 1850 ml, recentLogs capped at 3 newest entries
        #expect(finalOutcome.snapshot.todayTotalMl == 1850)
        #expect(finalOutcome.snapshot.recentLogs.count == 3)
        #expect(finalOutcome.snapshot.lastLog?.amountMl == 350)
        #expect(finalOutcome.snapshot.paceStatus != nil)
        #expect(finalOutcome.snapshot.expectedMl != nil)

        let fetched = try container.mainContext.fetch(FetchDescriptor<WaterLog>(sortBy: [SortDescriptor(\.timestamp)]))
        #expect(fetched.count == 4)
        #expect(fetched[0].source == IntakeSource.widget.rawValue)
        #expect(fetched[3].source == IntakeSource.siri.rawValue)

        // Invalid custom amounts must fail validation cleanly
        #expect(throws: HydroIntentError.validation(.amountTooSmall)) {
            try HydroIntentExecutor.logWater(
                amountMl: 0,
                source: .siri,
                modelContext: container.mainContext,
                defaults: defaults,
                referenceDate: baseTime
            )
        }
        #expect(throws: HydroIntentError.validation(.amountTooLarge(maxMl: HydrationCalculator.maxSingleIntakeMl))) {
            try HydroIntentExecutor.logWater(
                amountMl: 9999,
                source: .siri,
                modelContext: container.mainContext,
                defaults: defaults,
                referenceDate: baseTime
            )
        }

        // Siri progress & remaining dialog messages localize cleanly to Spanish
        let progressEs = HydroIntentExecutor.progressSummaryMessage(for: finalOutcome.snapshot, locale: spanish)
        let remainingEs = HydroIntentExecutor.remainingSummaryMessage(for: finalOutcome.snapshot, locale: spanish)
        #expect(progressEs.contains("1850"))
        #expect(progressEs.contains("2000"))
        #expect(remainingEs.contains("150"))
    }

    @Test("Siri AppShortcutsProvider registers 5 shortcuts with Spanish and English phrase files")
    func siriShortcutsAndSpanishStringsValidation() throws {
        #if canImport(AppIntents)
        #expect(HydroShortcutsProvider.appShortcuts.count == 5)
        #endif

        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL.deletingLastPathComponent().deletingLastPathComponent()
        let enStringsURL = repoRoot.appendingPathComponent("Hydro/en.lproj/AppShortcuts.strings")
        let esStringsURL = repoRoot.appendingPathComponent("Hydro/es.lproj/AppShortcuts.strings")

        let enDict = NSDictionary(contentsOf: enStringsURL) as? [String: String]
        let esDict = NSDictionary(contentsOf: esStringsURL) as? [String: String]

        #expect(enDict != nil && (enDict?.count ?? 0) >= 10)
        #expect(esDict != nil && esDict?.keys.count == enDict?.keys.count)
        #expect(esDict?["Log a glass of water in ${applicationName}"] == "Añadir un vaso de agua en ${applicationName}")
        #expect(esDict?["Check remaining water in ${applicationName}"] == "Consultar cantidad pendiente en ${applicationName}")
        #expect(IntakeSource.siri.localizedLabel(locale: spanish) == "Siri")
    }
}
