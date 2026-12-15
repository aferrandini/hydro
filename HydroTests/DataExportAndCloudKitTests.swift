import Testing
import Foundation
import SwiftData
@testable import Hydro

/// Deterministic in-memory mock implementing `CloudKitClientProtocol` for P4 tests.
final class MockCloudKitClient: CloudKitClientProtocol, @unchecked Sendable {
    var state: CloudKitAccountState
    var checkCallCount = 0

    init(state: CloudKitAccountState = .available) {
        self.state = state
    }

    func currentAccountState() async -> CloudKitAccountState {
        checkCallCount += 1
        return state
    }
}

@Suite("Data Export, JSON Backup Import & CloudKit Sync Tests")
struct DataExportAndCloudKitTests {
    private let spanish = Locale(identifier: "es")

    private func makeIsolatedDefaults() throws -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "com.ferrandini.hydro.p4.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    // MARK: - 1. CSV RFC 4180 Escaping & Formula Injection Neutralization

    @Test("CSV export escapes commas, quotes, newlines and neutralizes formula injection prefixes")
    func csvEscapingAndFormulaProtection() {
        let id = UUID()
        let timestamp = Date(timeIntervalSince1970: 1_765_800_000)
        let trickyLogs = [
            WaterLog(id: id, timestamp: timestamp, amountMl: 300, containerType: "=SUM(A1:A2)", source: IntakeSource.iosCustom.rawValue),
            WaterLog(timestamp: timestamp.addingTimeInterval(60), amountMl: 250, containerType: "+1+1", source: IntakeSource.iosQuickAdd.rawValue),
            WaterLog(timestamp: timestamp.addingTimeInterval(120), amountMl: 400, containerType: "-cmd", source: IntakeSource.iosQuickAdd.rawValue),
            WaterLog(timestamp: timestamp.addingTimeInterval(180), amountMl: 500, containerType: "@mention", source: IntakeSource.iosQuickAdd.rawValue),
            WaterLog(timestamp: timestamp.addingTimeInterval(240), amountMl: 350, containerType: "Tea, \"Green\"\nHot", source: IntakeSource.iosCustom.rawValue)
        ]

        let csv = DataExportService.generateCSV(logs: trickyLogs, range: .allTime)
        let lines = csv.components(separatedBy: "\n")

        #expect(lines.first == DataExportService.csvHeader)
        #expect(csv.contains(",'=SUM(A1:A2),"))
        #expect(csv.contains(",'+1+1,"))
        #expect(csv.contains(",'-cmd,"))
        #expect(csv.contains(",'@mention,"))
        #expect(csv.contains(",\"Tea, \"\"Green\"\"\nHot\","))
        #expect(!csv.contains(",=SUM(A1:A2),"))
    }

    // MARK: - 2. Export Time Range Filtering

    @Test("ExportTimeRange filters .allTime, .last30Days, and .last12Months accurately")
    func exportTimeRangeFiltering() {
        let cal = Calendar(identifier: .gregorian)
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12))!
        let fiveDaysAgo = cal.date(byAdding: .day, value: -5, to: now)!
        let fortyFiveDaysAgo = cal.date(byAdding: .day, value: -45, to: now)!
        let fourteenMonthsAgo = cal.date(byAdding: .month, value: -14, to: now)!

        let logs = [
            WaterLog(timestamp: fourteenMonthsAgo, amountMl: 250, containerType: "Glass"),
            WaterLog(timestamp: fortyFiveDaysAgo, amountMl: 500, containerType: "Bottle"),
            WaterLog(timestamp: fiveDaysAgo, amountMl: 750, containerType: "Flask")
        ]

        #expect(ExportTimeRange.allTime.filter(logs, referenceDate: now, calendar: cal).count == 3)
        #expect(ExportTimeRange.last12Months.filter(logs, referenceDate: now, calendar: cal).count == 2)
        #expect(ExportTimeRange.last30Days.filter(logs, referenceDate: now, calendar: cal).count == 1)
    }

    // MARK: - 3. JSON Backup Round-Trip & Duplicate-Free Safe Merge Import

    @Test("JSON backup round-trips and merges missing logs/containers idempotently without duplicates")
    @MainActor
    func jsonBackupRoundTripAndIdempotentImport() throws {
        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let sourceContainer = try HydroModelContainerFactory.makeContainer(inMemory: true)
        let sourceService = HydrationService(modelContext: sourceContainer.mainContext, watchSyncManager: nil, defaults: defaults)
        sourceService.seedDefaultContainersIfNeeded()
        let matcha = try sourceService.createContainer(name: "Matcha", amountMl: 300, icon: "mug.fill", colorHex: "#34C759")
        let log1 = try sourceService.addLog(amountMl: 250, containerType: "Glass", source: .iosQuickAdd)
        let log2 = try sourceService.addLog(amountMl: 300, containerType: "Matcha", source: .iosQuickAdd, container: matcha)

        let jsonData = try DataExportService.generateJSON(
            logs: [log1, log2],
            containers: sourceService.fetchContainers(),
            dailyGoalMl: 2400,
            appVersion: "1.5.0 (6)"
        )

        // Destination store already has the 4 seeded defaults (with different UUIDs!) + log1.
        let destContainer = try HydroModelContainerFactory.makeContainer(inMemory: true)
        let destService = HydrationService(modelContext: destContainer.mainContext, watchSyncManager: nil, defaults: defaults)
        destService.seedDefaultContainersIfNeeded()
        try destService.addLog(id: log1.id, amountMl: 250, containerType: "Glass", source: .iosQuickAdd)

        let firstImport = try DataExportService.importJSONBackup(
            data: jsonData,
            into: destContainer.mainContext,
            widgetDefaults: defaults
        )
        #expect(firstImport.importedLogsCount == 1) // log2 added
        #expect(firstImport.skippedDuplicateLogsCount == 1) // log1 skipped
        #expect(firstImport.importedContainersCount == 1) // Matcha added
        #expect(firstImport.skippedDuplicateContainersCount == 4) // 4 default presets deduplicated by presetKey
        #expect(firstImport.backupDailyGoalMl == 2400)

        // Re-importing the exact same backup must skip everything (100% idempotent).
        let secondImport = try DataExportService.importJSONBackup(
            data: jsonData,
            into: destContainer.mainContext,
            widgetDefaults: defaults
        )
        #expect(secondImport.importedLogsCount == 0)
        #expect(secondImport.skippedDuplicateLogsCount == 2)
        #expect(secondImport.importedContainersCount == 0)
        #expect(secondImport.skippedDuplicateContainersCount == 5)
        #expect(destService.fetchContainers().count == 5)
    }

    // MARK: - 4. CloudKit Schema Defaults & Safe Local Store Fallback

    @Test("HydroModelContainerFactory falls back safely to local Hydro.store when CloudKit is unavailable")
    @MainActor
    func cloudKitFallbackPreservesLocalDiskStore() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("hydro-ck-fallback-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let storeURL = tempDir.appendingPathComponent("Hydro.store")
        let seededLogID = UUID()

        // Create and populate local disk store first.
        do {
            let local = try HydroModelContainerFactory.makeContainer(url: storeURL, inMemory: false, cloudKitSyncEnabled: false)
            local.mainContext.insert(WaterLog(id: seededLogID, amountMl: 500, containerType: "Bottle"))
            try local.mainContext.save()
        }

        // Open same disk URL with CloudKit requested; test environment lacks CloudKit entitlements -> falls back cleanly to `.none` on same file!
        let opened = HydroModelContainerFactory.makeAppContainer(url: storeURL, cloudKitSyncEnabled: true, fileManager: fm)
        defer { _ = opened.container }
        #expect(opened.loadError == nil)
        #expect(opened.didFallbackFromCloudKit)

        let logs = try opened.container.mainContext.fetch(FetchDescriptor<WaterLog>())
        #expect(logs.count == 1)
        #expect(logs.first?.id == seededLogID)
        #expect(logs.first?.amountMl == 500)
    }

    // MARK: - 5. CloudKitSyncService Opt-In State, Account Status & Restart Flag

    @Test("CloudKitSyncService stays opt-in by default, tracks requiresRestartToApply, and refreshes account state")
    @MainActor
    func cloudKitSyncServiceOptInAndRestartState() async throws {
        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let mockClient = MockCloudKitClient(state: .available)
        let service = CloudKitSyncService(client: mockClient, defaults: defaults)

        #expect(!service.isEnabled)
        #expect(!service.requiresRestartToApply)
        #expect(mockClient.checkCallCount == 0)

        service.setSyncEnabled(true)
        #expect(service.isEnabled)
        #expect(defaults.bool(forKey: CloudKitSyncService.syncEnabledDefaultsKey))
        #expect(service.requiresRestartToApply)

        await service.refreshAccountState()
        #expect(service.accountState == .available)
        #expect(mockClient.checkCallCount == 1)

        mockClient.state = .noAccount
        await service.refreshAccountState()
        #expect(service.accountState == .noAccount)
    }

    // MARK: - 6. Spanish Localization

    @Test("iCloud Sync and Export/Backup strings localize cleanly to Spanish")
    func spanishLocalization() {
        #expect(L10n.string("iCloud & Backups", locale: spanish) == "iCloud y copias")
        #expect(L10n.string("iCloud Sync", locale: spanish) == "Sincronización con iCloud")
        #expect(L10n.string("Export & Backup", locale: spanish) == "Exportar y copia")
        #expect(L10n.string("Export CSV", locale: spanish) == "Exportar CSV")
        #expect(L10n.string("Export JSON Backup", locale: spanish) == "Exportar copia JSON")
        #expect(L10n.string("Import JSON Backup", locale: spanish) == "Importar copia JSON")
        #expect(L10n.string("All History", locale: spanish) == "Todo el historial")
        #expect(L10n.string("iCloud Available", locale: spanish) == "iCloud disponible")
        #expect(L10n.string("Restart Required", locale: spanish) == "Requiere reinicio")
    }
}
