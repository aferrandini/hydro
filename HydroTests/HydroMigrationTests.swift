import Testing
import Foundation
import SwiftData
import SQLite3
@testable import Hydro

@Suite("SwiftData V1 -> V2 Non-Destructive Migration Tests", .serialized)
@MainActor
struct HydroMigrationTests {

    private func makeIsolatedDefaults() throws -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "com.ferrandini.hydro.migration.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        return (defaults, suiteName)
    }

    @Test("Lightweight migration from HydroSchemaV1 to HydroSchemaV2 preserves existing WaterLog data")
    func migrateV1StoreToV2PreservesHistoricalLogs() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hydro-migration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storeURL = tempDir.appendingPathComponent("HydroTest.store")

        let legacyID1 = UUID()
        let legacyID2 = UUID()
        let legacyDate1 = Date(timeIntervalSince1970: 1_700_000_000)
        let legacyDate2 = Date(timeIntervalSince1970: 1_700_086_400)

        // 1. Seed a real SQLite store using HydroSchemaV1
        do {
            let v1Schema = Schema(versionedSchema: HydroSchemaV1.self)
            let v1Config = ModelConfiguration(schema: v1Schema, url: storeURL)
            let v1Container = try ModelContainer(for: v1Schema, configurations: [v1Config])
            let v1Context = v1Container.mainContext

            v1Context.insert(HydroSchemaV1.WaterLog(
                id: legacyID1,
                timestamp: legacyDate1,
                amountMl: 250,
                containerType: "Glass"
            ))
            v1Context.insert(HydroSchemaV1.WaterLog(
                id: legacyID2,
                timestamp: legacyDate2,
                amountMl: 750,
                containerType: "Flask"
            ))
            try v1Context.save()
        }

        // 2. Reopen the exact same SQLite store via HydroModelContainerFactory (V2 + HydroMigrationPlan)
        let v2Container = try HydroModelContainerFactory.makeContainer(url: storeURL, inMemory: false)
        defer { _ = v2Container }
        let v2Context = v2Container.mainContext

        let migratedLogs = try v2Context.fetch(
            FetchDescriptor<WaterLog>(sortBy: [SortDescriptor(\.timestamp, order: .forward)])
        )

        #expect(migratedLogs.count == 2)
        #expect(migratedLogs[0].id == legacyID1)
        #expect(migratedLogs[0].timestamp == legacyDate1)
        #expect(migratedLogs[0].amountMl == 250)
        #expect(migratedLogs[0].containerType == "Glass")
        #expect(migratedLogs[0].source == IntakeSource.iosApp.rawValue)
        #expect(migratedLogs[0].updatedAt == nil)

        #expect(migratedLogs[1].id == legacyID2)
        #expect(migratedLogs[1].timestamp == legacyDate2)
        #expect(migratedLogs[1].amountMl == 750)
        #expect(migratedLogs[1].containerType == "Flask")

        // 3. Seed default containers on top of migrated store and verify coexistence
        let service = HydrationService(modelContext: v2Context, watchSyncManager: nil)
        let containers = service.seedDefaultContainersIfNeeded()
        #expect(containers.count == 4)
    }

    @Test("Incorporates HydroSchemaV1 records into an already-existing V2 store idempotently with zero duplicates")
    func incorporateLegacyV1StoreIntoExistingV2Store() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
            .appendingPathComponent("hydro-incorporate-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let legacyURL = tempDir.appendingPathComponent("default.store")
        let sharedURL = tempDir.appendingPathComponent("Hydro.store")

        let legacyID1 = UUID()
        let legacyID2 = UUID()
        let newV2ID = UUID()
        let now = Date.now

        // 1. Create legacy HydroSchemaV1 store
        do {
            let v1Schema = Schema(versionedSchema: HydroSchemaV1.self)
            let v1Container = try ModelContainer(for: v1Schema, configurations: [ModelConfiguration(schema: v1Schema, url: legacyURL)])
            v1Container.mainContext.insert(HydroSchemaV1.WaterLog(id: legacyID1, timestamp: now.addingTimeInterval(-3600), amountMl: 250, containerType: "Glass"))
            v1Container.mainContext.insert(HydroSchemaV1.WaterLog(id: legacyID2, timestamp: now.addingTimeInterval(-7200), amountMl: 750, containerType: "Flask"))
            try v1Container.mainContext.save()
        }

        // 2. Shared Hydro.store already exists with 1 newer V2 log (simulating Widget or 2.0 first launch)
        let v2Container = try HydroModelContainerFactory.makeContainer(url: sharedURL, inMemory: false)
        defer { _ = v2Container }
        let service = HydrationService(modelContext: v2Container.mainContext, watchSyncManager: nil, defaults: defaults, widgetDefaults: defaults)
        _ = try service.addLog(id: newV2ID, amountMl: 500, containerType: "Bottle", timestamp: now)

        // 3. Incorporate legacy store on startup
        let firstResult = HydroModelContainerFactory.incorporateLegacyStoreIfNeeded(
            from: legacyURL,
            into: v2Container,
            defaults: defaults,
            fileManager: fm
        )
        #expect(firstResult.importedLogsCount == 2)
        #expect(firstResult.didMarkCompleted == true)

        let allLogs = try v2Container.mainContext.fetch(FetchDescriptor<WaterLog>(sortBy: [SortDescriptor(\.timestamp)]))
        #expect(allLogs.count == 3)
        #expect(allLogs.contains { $0.id == legacyID1 && $0.amountMl == 250 && $0.source == IntakeSource.iosApp.rawValue })
        #expect(allLogs.contains { $0.id == legacyID2 && $0.amountMl == 750 })
        #expect(allLogs.contains { $0.id == newV2ID && $0.amountMl == 500 })

        // 4. Refresh widget snapshot immediately and verify today's incorporated total (250 + 750 + 500 = 1500)
        service.refreshWidgetSnapshot(dailyGoalMl: 2000, forceReload: true)
        let snapshot = HydroWidgetStore.loadSnapshot(userDefaults: defaults)
        #expect(snapshot.effectiveTotalMl(referenceDate: now) == 1500)
        #expect(snapshot.lastLog?.amountMl == 500)

        // 5. Repeat call must be an idempotent no-op
        let repeatResult = HydroModelContainerFactory.incorporateLegacyStoreIfNeeded(
            from: legacyURL,
            into: v2Container,
            defaults: defaults,
            fileManager: fm
        )
        #expect(repeatResult.importedLogsCount == 0)
        #expect(repeatResult.didMarkCompleted == false)
        let afterRepeat = try v2Container.mainContext.fetch(FetchDescriptor<WaterLog>())
        #expect(afterRepeat.count == 3)
    }

    @Test("Incorporates unversioned legacy SQLite store via fallback reader and recovers cleanly on disk")
    func unversionedLegacyStoreIncorporationAndDiskRecovery() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
            .appendingPathComponent("hydro-unversioned-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let unversionedURL = tempDir.appendingPathComponent("unversioned.store")
        let targetV2URL = tempDir.appendingPathComponent("targetV2.store")

        let id1 = UUID()
        let id2 = UUID()
        let t1 = Date(timeIntervalSince1970: 1_750_000_000)
        let t2 = Date(timeIntervalSince1970: 1_750_003_600)

        // Seed an unversioned SwiftData store (Schema([HydroSchemaV1.WaterLog.self]) without VersionedSchema)
        do {
            let unversionedSchema = Schema([HydroSchemaV1.WaterLog.self])
            let unversionedConfig = ModelConfiguration(schema: unversionedSchema, url: unversionedURL)
            let unversionedContainer = try ModelContainer(for: unversionedSchema, configurations: [unversionedConfig])
            unversionedContainer.mainContext.insert(HydroSchemaV1.WaterLog(id: id1, timestamp: t1, amountMl: 300, containerType: "Mug"))
            unversionedContainer.mainContext.insert(HydroSchemaV1.WaterLog(id: id2, timestamp: t2, amountMl: 600, containerType: "Bottle"))
            try unversionedContainer.mainContext.save()
        }

        // Scenario B: incorporate unversioned store into an existing V2 container
        let existingV2 = try HydroModelContainerFactory.makeContainer(url: targetV2URL, inMemory: false)
        defer { _ = existingV2 }
        let incorporation = HydroModelContainerFactory.incorporateLegacyStoreIfNeeded(
            from: unversionedURL,
            into: existingV2,
            defaults: defaults,
            fileManager: fm
        )
        #expect(incorporation.importedLogsCount == 2)
        let incorporatedLogs = try existingV2.mainContext.fetch(FetchDescriptor<WaterLog>(sortBy: [SortDescriptor(\.timestamp)]))
        #expect(incorporatedLogs.count == 2)
        #expect(incorporatedLogs[0].id == id1 && incorporatedLogs[0].amountMl == 300)
        #expect(incorporatedLogs[1].id == id2 && incorporatedLogs[1].amountMl == 600)

        // Scenario C: opening the unversioned store directly with makeAppContainer(url:) preserves rows on disk
        let recovered = HydroModelContainerFactory.makeAppContainer(url: unversionedURL, fileManager: fm)
        defer { _ = recovered.container }
        #expect(recovered.loadError == nil)
        let recoveredLogs = try recovered.container.mainContext.fetch(FetchDescriptor<WaterLog>(sortBy: [SortDescriptor(\.timestamp)]))
        #expect(recoveredLogs.count == 2)
        #expect(recoveredLogs[0].id == id1)
        #expect(recoveredLogs[1].id == id2)
    }

    @Test("Shared preference migration preserves existing shared edits while incorporating missing legacy settings")
    func sharedPreferenceMigrationPreservesExistingAndImportsMissing() throws {
        let (legacyDefaults, legacySuite) = try makeIsolatedDefaults()
        let (sharedDefaults, sharedSuite) = try makeIsolatedDefaults()
        defer {
            legacyDefaults.removePersistentDomain(forName: legacySuite)
            sharedDefaults.removePersistentDomain(forName: sharedSuite)
        }

        // Shared store already has a user-edited goal; legacy has older goal + schedule + reminder rules
        sharedDefaults.set(2800.0, forKey: HydroWidgetStore.dailyGoalKey)

        legacyDefaults.set(2200.0, forKey: HydroWidgetStore.dailyGoalKey)
        legacyDefaults.set(7, forKey: HydroWidgetStore.startHourKey)
        legacyDefaults.set(21, forKey: HydroWidgetStore.endHourKey)
        legacyDefaults.set(true, forKey: ReminderPreferencesStore.enabledKey)
        legacyDefaults.set(ReminderMode.manual.rawValue, forKey: ReminderPreferencesStore.modeKey)

        HydroWidgetStore.migrateSharedPreferencesIfNeeded(from: legacyDefaults, to: sharedDefaults)

        #expect(HydroWidgetStore.effectiveDailyGoalMl(userDefaults: sharedDefaults) == 2800.0)
        #expect(HydroWidgetStore.effectiveActiveHours(userDefaults: sharedDefaults) == (7, 21))
        let loadedConfig = ReminderPreferencesStore.load(from: sharedDefaults)
        #expect(loadedConfig.isEnabled == true)
        #expect(loadedConfig.mode == .manual)
    }

    @Test("Shared preference migration still fills newly added keys even when migration flag was already set")
    func sharedPreferenceMigrationFillsNewlyAddedKeysEvenWhenFlagSet() throws {
        let (legacyDefaults, legacySuite) = try makeIsolatedDefaults()
        let (sharedDefaults, sharedSuite) = try makeIsolatedDefaults()
        defer {
            legacyDefaults.removePersistentDomain(forName: legacySuite)
            sharedDefaults.removePersistentDomain(forName: sharedSuite)
        }

        // Simulate prior Phase 5 launch that already marked migration complete
        sharedDefaults.set(true, forKey: "hydro.sharedPreferences.migrated.v1")
        sharedDefaults.set(2400.0, forKey: HydroWidgetStore.dailyGoalKey)

        // Legacy `.standard` still holds reminder rules and Watch pending ops that were not yet migrated
        legacyDefaults.set(2000.0, forKey: HydroWidgetStore.dailyGoalKey)
        legacyDefaults.set(6, forKey: HydroWidgetStore.startHourKey)
        legacyDefaults.set(23, forKey: HydroWidgetStore.endHourKey)
        legacyDefaults.set(ReminderMode.manual.rawValue, forKey: ReminderPreferencesStore.modeKey)

        HydroWidgetStore.migrateSharedPreferencesIfNeeded(from: legacyDefaults, to: sharedDefaults)

        #expect(HydroWidgetStore.effectiveDailyGoalMl(userDefaults: sharedDefaults) == 2400.0)
        #expect(HydroWidgetStore.effectiveActiveHours(userDefaults: sharedDefaults) == (6, 23))
        #expect(ReminderPreferencesStore.load(from: sharedDefaults).mode == .manual)
    }

    @Test("Discovers App Group default.store and Sandbox legacy stores while excluding Hydro.store and backups")
    func legacyCandidateDiscoveryIncludesAppGroupAndSandboxStores() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
            .appendingPathComponent("hydro-discovery-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let groupSupport = tempDir.appendingPathComponent("AppGroup/Library/Application Support", isDirectory: true)
        let sandboxSupport = tempDir.appendingPathComponent("Sandbox/Library/Application Support", isDirectory: true)
        let bundleSubdir = sandboxSupport.appendingPathComponent("com.ferrandini.hydro.app", isDirectory: true)
        try fm.createDirectory(at: groupSupport, withIntermediateDirectories: true)
        try fm.createDirectory(at: bundleSubdir, withIntermediateDirectories: true)

        // Create marker files for discovery filtering
        let filesToCreate = [
            groupSupport.appendingPathComponent("Hydro.store"),
            groupSupport.appendingPathComponent("Hydro.store.v1backup"),
            groupSupport.appendingPathComponent("extra.store"),
            sandboxSupport.appendingPathComponent("legacy_extra.store")
        ]
        for file in filesToCreate {
            try Data().write(to: file)
        }

        let candidates = HydroModelContainerFactory.legacyCandidateStoreURLs(
            bundleIdentifier: "com.ferrandini.hydro.app",
            appGroupSupportDirectory: groupSupport,
            sandboxSupportDirectory: sandboxSupport,
            fileManager: fm
        )
        let names = candidates.map(\.lastPathComponent)

        #expect(candidates.first?.standardizedFileURL.path == groupSupport.appendingPathComponent("default.store").standardizedFileURL.path)
        #expect(names.contains("extra.store"))
        #expect(names.contains("legacy_extra.store"))
        #expect(!names.contains("Hydro.store"))
        #expect(!names.contains("Hydro.store.v1backup"))
    }

    @Test("Recovers App Group default.store logs sitting in uncommitted -wal frames alongside an existing Hydro.store")
    func appGroupDefaultStoreWithUncommittedWALRecovery() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
            .appendingPathComponent("hydro-wal-recovery-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let groupSupport = tempDir.appendingPathComponent("AppGroup/Library/Application Support", isDirectory: true)
        try fm.createDirectory(at: groupSupport, withIntermediateDirectories: true)

        let appGroupDefaultStoreURL = groupSupport.appendingPathComponent("default.store")
        let sharedHydroStoreURL = groupSupport.appendingPathComponent("Hydro.store")

        // 1. Seed an unversioned SQLite ZWATERLOG database in WAL mode with Sun/Mon/Tue rows kept inside `-wal`
        let sunID = UUID()
        let monID = UUID()
        let tueID = UUID()
        let sunDate = Date(timeIntervalSince1970: 1_796_550_000) // Sun
        let monDate = Date(timeIntervalSince1970: 1_796_636_400) // Mon
        let tueDate = Date(timeIntervalSince1970: 1_796_722_800) // Tue

        var db: OpaquePointer?
        #expect(sqlite3_open(appGroupDefaultStoreURL.path, &db) == SQLITE_OK)
        let openedDB = try #require(db)
        sqlite3_exec(openedDB, "PRAGMA journal_mode=WAL;", nil, nil, nil)
        sqlite3_exec(openedDB, "PRAGMA wal_autocheckpoint=0;", nil, nil, nil)
        sqlite3_exec(
            openedDB,
            "CREATE TABLE ZWATERLOG (Z_PK INTEGER PRIMARY KEY, ZID BLOB, ZTIMESTAMP REAL, ZAMOUNTML REAL, ZCONTAINERTYPE TEXT);",
            nil, nil, nil
        )

        // Checkpoint the schema creation first, then insert Sun/Mon/Tue rows WITHOUT checkpointing so they live in `-wal`!
        sqlite3_exec(openedDB, "PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil)

        func insertWALRow(id: UUID, date: Date, amount: Double, container: String) {
            var stmt: OpaquePointer?
            let sql = "INSERT INTO ZWATERLOG (ZID, ZTIMESTAMP, ZAMOUNTML, ZCONTAINERTYPE) VALUES (?, ?, ?, ?);"
            sqlite3_prepare_v2(openedDB, sql, -1, &stmt, nil)
            if let stmt {
                var uuidBytes = id.uuid
                _ = withUnsafeBytes(of: &uuidBytes) { rawPtr in
                    sqlite3_bind_blob(stmt, 1, rawPtr.baseAddress, 16, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                }
                sqlite3_bind_double(stmt, 2, date.timeIntervalSinceReferenceDate)
                sqlite3_bind_double(stmt, 3, amount)
                sqlite3_bind_text(stmt, 4, container, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                sqlite3_step(stmt)
                sqlite3_finalize(stmt)
            }
        }

        insertWALRow(id: sunID, date: sunDate, amount: 1250, container: "Bottle")
        insertWALRow(id: monID, date: monDate, amount: 1500, container: "Glass")
        insertWALRow(id: tueID, date: tueDate, amount: 1750, container: "Flask")

        // Copy raw default.store + default.store-wal + default.store-shm BEFORE closing `openedDB` so WAL frames are strictly uncommitted!
        let snapshotStoreURL = groupSupport.appendingPathComponent("snap_default.store")
        try fm.copyItem(at: appGroupDefaultStoreURL, to: snapshotStoreURL)
        for suffix in ["-wal", "-shm"] {
            let src = URL(fileURLWithPath: appGroupDefaultStoreURL.path + suffix)
            let dst = URL(fileURLWithPath: snapshotStoreURL.path + suffix)
            if fm.fileExists(atPath: src.path) {
                try fm.copyItem(at: src, to: dst)
            }
        }
        sqlite3_close(openedDB)

        // 2. Existing Hydro.store already has Wednesday's log
        let wedID = UUID()
        let wedDate = Date(timeIntervalSince1970: 1_796_809_200)
        let hydroContainer = try HydroModelContainerFactory.makeContainer(url: sharedHydroStoreURL, inMemory: false)
        defer { _ = hydroContainer }
        let service = HydrationService(modelContext: hydroContainer.mainContext, watchSyncManager: nil, defaults: defaults, widgetDefaults: defaults)
        _ = try service.addLog(id: wedID, amountMl: 500, containerType: "Glass", timestamp: wedDate)

        // 3. Incorporate from the uncommitted-WAL `snap_default.store` into existing Hydro.store
        let result = HydroModelContainerFactory.incorporateAllLegacyStoresIfNeeded(
            into: hydroContainer,
            excludingStoreURL: sharedHydroStoreURL,
            legacyCandidates: [snapshotStoreURL],
            defaults: defaults,
            fileManager: fm
        )
        #expect(result.importedLogsCount == 3)

        let allLogs = try hydroContainer.mainContext.fetch(FetchDescriptor<WaterLog>(sortBy: [SortDescriptor(\.timestamp)]))
        #expect(allLogs.count == 4)
        #expect(allLogs.contains { $0.id == sunID && $0.amountMl == 1250 })
        #expect(allLogs.contains { $0.id == monID && $0.amountMl == 1500 })
        #expect(allLogs.contains { $0.id == tueID && $0.amountMl == 1750 })
        #expect(allLogs.contains { $0.id == wedID && $0.amountMl == 500 })
    }
}
