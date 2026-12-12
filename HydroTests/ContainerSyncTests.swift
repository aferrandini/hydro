import Testing
import Foundation
import SwiftData
@testable import Hydro

@Suite("iPhone -> Apple Watch Container Catalog Sync Tests")
@MainActor
struct ContainerSyncTests {
    @Test("WatchSyncPayload decodes legacy payloads without containers and round-trips container catalogs")
    func backwardCompatiblePayloadDecodeAndRoundTrip() throws {
        // 1. Legacy JSON payload without `containers` or `containersUpdatedAt`.
        let legacyID = UUID()
        let legacyJSON = """
        {
          "logs": [
            {
              "id": "\(legacyID.uuidString)",
              "timestamp": "2026-12-12T10:00:00Z",
              "amountMl": 250,
              "containerType": "Glass"
            }
          ],
          "deletedLogIDs": [],
          "dailyGoalMl": 2000,
          "sentAt": "2026-12-12T10:00:00Z"
        }
        """
        let legacyData = try #require(legacyJSON.data(using: .utf8))
        let decodedLegacy = try #require(WatchSyncPayload.from(dictionary: [
            WatchSyncPayload.messageDictionaryKey: legacyData
        ]))
        #expect(decodedLegacy.logs.count == 1)
        #expect(decodedLegacy.logs.first?.id == legacyID)
        #expect(decodedLegacy.containers == nil)
        #expect(decodedLegacy.containersUpdatedAt == nil)

        // 2. Modern payload carrying `containers` and `containersUpdatedAt`.
        let containerID = UUID()
        let updatedAt = Date(timeIntervalSince1970: 1_765_555_200)
        let dto = WatchCustomContainerDTO(
            id: containerID,
            name: "Matcha Cup",
            amountMl: 300,
            icon: "cup.and.saucer.fill",
            colorHex: "#34C759",
            sortOrder: 0,
            isActive: true,
            presetKey: nil
        )
        let modernPayload = WatchSyncPayload(
            containers: [dto],
            containersUpdatedAt: updatedAt,
            sentAt: updatedAt
        )

        let decodedModern = try #require(WatchSyncPayload.from(dictionary: modernPayload.toDictionary()))
        #expect(decodedModern.containers == [dto])
        #expect(decodedModern.containersUpdatedAt == updatedAt)
    }

    @Test("PendingSyncOperation.containerCatalog coalesces to latest snapshot without dropping log or goal ops")
    func containerCatalogOfflineCoalescing() throws {
        let logID = UUID()
        let t1 = Date(timeIntervalSince1970: 1_765_555_000)
        let t2 = Date(timeIntervalSince1970: 1_765_555_100)
        let t3 = Date(timeIntervalSince1970: 1_765_555_200)

        let firstCatalog = [
            WatchCustomContainerDTO(
                id: UUID(),
                name: "Glass",
                amountMl: 250,
                icon: "drop.fill",
                colorHex: "#00BADD",
                sortOrder: 0,
                isActive: true,
                presetKey: "Glass"
            )
        ]
        let latestCatalog = [
            WatchCustomContainerDTO(
                id: UUID(),
                name: "Sport Bottle",
                amountMl: 700,
                icon: "waterbottle.fill",
                colorHex: "#007AE6",
                sortOrder: 0,
                isActive: true,
                presetKey: nil
            )
        ]

        var ops: [PendingSyncOperation] = []
        ops = WatchSyncMerger.coalescingPendingOperations(
            ops,
            adding: .upsert(WatchWaterLogDTO(id: logID, timestamp: t1, amountMl: 250, containerType: "Glass"))
        )
        ops = WatchSyncMerger.coalescingPendingOperations(
            ops,
            adding: .containerCatalog(containers: firstCatalog, updatedAt: t1)
        )
        ops = WatchSyncMerger.coalescingPendingOperations(
            ops,
            adding: .goalUpdate(goalMl: 2400, updatedAt: t2)
        )
        ops = WatchSyncMerger.coalescingPendingOperations(
            ops,
            adding: .containerCatalog(containers: latestCatalog, updatedAt: t3)
        )

        #expect(ops.count == 3)
        let payload = try #require(WatchSyncMerger.buildPayload(from: ops, sentAt: t3))
        #expect(payload.logs.map(\.id) == [logID])
        #expect(payload.dailyGoalMl == 2400)
        #expect(payload.containers == latestCatalog)
        #expect(payload.containersUpdatedAt == t3)
    }

    @Test("WatchSyncMerger.mergeContainers deduplicates seeded presets, applies updates/deletes, ignores stale timestamps, and preserves WaterLogs")
    func mergeContainersDeduplicatesAndRespectsTimestamps() throws {
        let watchContainer = try HydroModelContainerFactory.makeContainer(inMemory: true)
        let watchContext = watchContainer.mainContext

        // Seed 4 defaults on Watch with Watch-specific UUIDs.
        let watchGlass = CustomContainer(id: UUID(), name: "Glass", amountMl: 250, icon: "drop.fill", colorHex: "#00BADD", sortOrder: 0, isActive: true, presetKey: "Glass")
        let watchBottle = CustomContainer(id: UUID(), name: "Bottle", amountMl: 500, icon: "waterbottle.fill", colorHex: "#007AE6", sortOrder: 1, isActive: true, presetKey: "Bottle")
        let watchFlask = CustomContainer(id: UUID(), name: "Flask", amountMl: 750, icon: "flask.fill", colorHex: "#1AC7BF", sortOrder: 2, isActive: true, presetKey: "Flask")
        let watchMug = CustomContainer(id: UUID(), name: "Mug", amountMl: 350, icon: "mug.fill", colorHex: "#34C759", sortOrder: 3, isActive: true, presetKey: "Mug")
        let staleWatchOnly = CustomContainer(id: UUID(), name: "Old Cup", amountMl: 200, icon: "cup.and.saucer.fill", colorHex: "#FF9500", sortOrder: 4, isActive: true, presetKey: nil)
        [watchGlass, watchBottle, watchFlask, watchMug, staleWatchOnly].forEach { watchContext.insert($0) }

        // Historical WaterLog referencing `Old Cup` should remain completely untouched when `Old Cup` is removed.
        let historicalLog = WaterLog(
            timestamp: Date(timeIntervalSince1970: 1_765_500_000),
            amountMl: 200,
            containerType: "Old Cup",
            source: IntakeSource.watchCustom.rawValue,
            containerID: staleWatchOnly.id,
            containerIconOverride: "cup.and.saucer.fill",
            containerColorHex: "#FF9500"
        )
        watchContext.insert(historicalLog)
        try watchContext.save()

        // iPhone has different UUIDs for the 4 seeded presets (case-insensitive presetKey match), deactivates Mug, reorders Bottle first, and adds Tea.
        let iphoneGlassID = UUID()
        let iphoneBottleID = UUID()
        let iphoneFlaskID = UUID()
        let iphoneMugID = UUID()
        let iphoneTeaID = UUID()
        let syncTime1 = Date(timeIntervalSince1970: 1_765_560_000)

        let payload1 = WatchSyncPayload(
            containers: [
                WatchCustomContainerDTO(id: iphoneBottleID, name: "Bottle", amountMl: 600, icon: "waterbottle.fill", colorHex: "#007AE6", sortOrder: 0, isActive: true, presetKey: "bottle"),
                WatchCustomContainerDTO(id: iphoneGlassID, name: "Glass", amountMl: 250, icon: "drop.fill", colorHex: "#00BADD", sortOrder: 1, isActive: true, presetKey: "glass"),
                WatchCustomContainerDTO(id: iphoneFlaskID, name: "Flask", amountMl: 750, icon: "flask.fill", colorHex: "#1AC7BF", sortOrder: 2, isActive: true, presetKey: "flask"),
                WatchCustomContainerDTO(id: iphoneMugID, name: "Mug", amountMl: 350, icon: "mug.fill", colorHex: "#34C759", sortOrder: 3, isActive: false, presetKey: "mug"),
                WatchCustomContainerDTO(id: iphoneTeaID, name: "Tea", amountMl: 320, icon: "cup.and.saucer.fill", colorHex: "#5856D6", sortOrder: 4, isActive: true, presetKey: nil)
            ],
            containersUpdatedAt: syncTime1,
            sentAt: syncTime1
        )

        let result1 = WatchSyncMerger.mergeContainers(
            payload: payload1,
            into: (try? watchContext.fetch(FetchDescriptor<CustomContainer>())) ?? [],
            lastAppliedCatalogUpdatedAt: nil,
            insert: { watchContext.insert($0) },
            delete: { watchContext.delete($0) }
        )
        try watchContext.save()

        #expect(result1.insertedCount == 1) // Tea
        #expect(result1.updatedCount == 4)  // 4 seeded defaults re-keyed/updated
        #expect(result1.deletedCount == 1)  // Old Cup removed
        #expect(result1.resolvedContainersUpdatedAt == syncTime1)

        let mergedContainers = try watchContext.fetch(
            FetchDescriptor<CustomContainer>(sortBy: [SortDescriptor(\.sortOrder, order: .forward)])
        )
        #expect(mergedContainers.count == 5)
        #expect(mergedContainers.map(\.id) == [iphoneBottleID, iphoneGlassID, iphoneFlaskID, iphoneMugID, iphoneTeaID])
        #expect(mergedContainers.first?.amountMl == 600)
        #expect(mergedContainers.first(where: { $0.id == iphoneMugID })?.isActive == false)

        // Historical log remains untouched.
        let logs = try watchContext.fetch(FetchDescriptor<WaterLog>())
        #expect(logs.count == 1)
        #expect(logs.first?.containerType == "Old Cup")
        #expect(logs.first?.containerIconOverride == "cup.and.saucer.fill")
        #expect(logs.first?.containerColorHex == "#FF9500")

        // Stale or equal timestamp payload must be ignored.
        let stalePayload = WatchSyncPayload(
            containers: [
                WatchCustomContainerDTO(id: UUID(), name: "Stale", amountMl: 999, icon: "drop.fill", colorHex: "#000000", sortOrder: 0, isActive: true, presetKey: nil)
            ],
            containersUpdatedAt: syncTime1,
            sentAt: syncTime1
        )
        let staleResult = WatchSyncMerger.mergeContainers(
            payload: stalePayload,
            into: mergedContainers,
            lastAppliedCatalogUpdatedAt: result1.resolvedContainersUpdatedAt,
            insert: { watchContext.insert($0) },
            delete: { watchContext.delete($0) }
        )
        #expect(!staleResult.hasChanges)
        #expect(staleResult.resolvedContainersUpdatedAt == nil)
    }

    @Test("End-to-end HydrationService container CRUD syncs via WatchSyncManager into Watch ModelContext")
    func endToEndHydrationServiceToWatchModelContext() throws {
        let iosSuite = "com.ferrandini.hydro.tests.ios.\(UUID().uuidString)"
        let watchSuite = "com.ferrandini.hydro.tests.watch.\(UUID().uuidString)"
        let iosDefaults = UserDefaults(suiteName: iosSuite)!
        let watchDefaults = UserDefaults(suiteName: watchSuite)!
        iosDefaults.removePersistentDomain(forName: iosSuite)
        watchDefaults.removePersistentDomain(forName: watchSuite)
        defer {
            iosDefaults.removePersistentDomain(forName: iosSuite)
            watchDefaults.removePersistentDomain(forName: watchSuite)
        }

        let iosContainer = try HydroModelContainerFactory.makeContainer(inMemory: true)
        let watchContainer = try HydroModelContainerFactory.makeContainer(inMemory: true)

        let iosSyncManager = WatchSyncManager(userDefaults: iosDefaults, appliesRemoteContainerCatalog: false)
        iosSyncManager.configure(modelContainer: iosContainer)

        let watchSyncManager = WatchSyncManager(userDefaults: watchDefaults, appliesRemoteContainerCatalog: true)
        watchSyncManager.configure(modelContainer: watchContainer)

        let iosService = HydrationService(
            modelContext: iosContainer.mainContext,
            watchSyncManager: iosSyncManager,
            defaults: iosDefaults
        )
        let watchService = HydrationService(
            modelContext: watchContainer.mainContext,
            watchSyncManager: watchSyncManager,
            defaults: watchDefaults
        )

        iosService.seedDefaultContainersIfNeeded()
        watchService.seedDefaultContainersIfNeeded()

        // Create, update, toggle active, and reorder on iOS -> queues container catalog in iOS WatchSyncManager.
        let tea = try iosService.createContainer(
            name: "Green Tea",
            amountMl: 300,
            icon: "cup.and.saucer.fill",
            colorHex: "#34C759",
            isActive: true
        )
        try iosService.updateContainer(
            tea,
            name: "Iced Matcha",
            amountMl: 350,
            icon: "cup.and.saucer.fill",
            colorHex: "#1AC7BF",
            isActive: true
        )
        if let mug = iosService.fetchContainers().first(where: { $0.presetKey == "Mug" }) {
            try iosService.setContainerActive(mug, isActive: false)
        }
        var reordered = iosService.fetchContainers()
        if let idx = reordered.firstIndex(where: { $0.id == tea.id }) {
            let item = reordered.remove(at: idx)
            reordered.insert(item, at: 0)
            try iosService.reorderContainers(reordered)
        }

        // Flush iOS WatchSyncManager through full WatchSyncPayload dictionary round-trip into WatchSyncManager.applyIncomingPayload.
        var deliveredPayloads: [WatchSyncPayload] = []
        let flushed = iosSyncManager.flushPendingOperations { payload in
            deliveredPayloads.append(payload)
            if let roundTripped = WatchSyncPayload.from(dictionary: payload.toDictionary()) {
                watchSyncManager.applyIncomingPayload(roundTripped)
            }
            return true
        }
        #expect(flushed)
        #expect(deliveredPayloads.count == 1)

        let watchContainers = watchService.fetchContainers(activeOnly: false)
        let watchActive = watchService.fetchContainers(activeOnly: true)
        #expect(watchContainers.count == 5) // 4 deduplicated defaults + Iced Matcha
        #expect(watchActive.count == 4)     // Mug deactivated
        #expect(watchActive.first?.id == tea.id)
        #expect(watchActive.first?.name == "Iced Matcha")
        #expect(watchActive.first?.amountMl == 350)

        // Delete Iced Matcha on iOS within the same second and flush again through wire encoding.
        let teaID = tea.id
        try iosService.deleteContainer(tea)
        let flushedDelete = iosSyncManager.flushPendingOperations { payload in
            if let roundTripped = WatchSyncPayload.from(dictionary: payload.toDictionary()) {
                watchSyncManager.applyIncomingPayload(roundTripped)
            }
            return true
        }
        #expect(flushedDelete)

        let afterDelete = watchService.fetchContainers(activeOnly: false)
        #expect(afterDelete.count == 4)
        #expect(!afterDelete.contains(where: { $0.id == teaID }))

        // Verify iPhone WatchSyncManager (`appliesRemoteContainerCatalog == false`) ignores any incoming container catalog.
        let roguePayload = WatchSyncPayload(containers: [], containersUpdatedAt: .now.addingTimeInterval(60), sentAt: .now.addingTimeInterval(60))
        iosSyncManager.applyIncomingPayload(roguePayload)
        #expect(iosService.fetchContainers(activeOnly: false).count == 4)
    }

    @Test("Watch container sync UI strings translate cleanly to Spanish")
    func spanishLocalization() {
        let spanish = Locale(identifier: "es")
        #expect(L10n.string("Active Containers", locale: spanish) == "Recipientes activos")
    }
}
