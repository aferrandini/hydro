import Testing
import Foundation
import SwiftData
@testable import Hydro

/// Deterministic in-memory mock implementing `HealthKitClientProtocol` for Phase 6 tests.
final class MockHealthKitClient: HealthKitClientProtocol, @unchecked Sendable {
    var isHealthDataAvailable: Bool
    var summary: HealthKitAuthorizationSummary
    var requestedSummary: HealthKitAuthorizationSummary?
    var samples: [HealthKitSampleRecord] = []
    var savedCalls: [(logID: UUID, amountMl: Double, date: Date, syncIdentifier: String, syncVersion: Int)] = []
    var deletedSyncIdentifiers: [String] = []
    var requestAuthorizationCallCount = 0
    var shouldThrowOnRequest = false
    var workoutAuthStatus: HealthKitPermissionStatus = .notDetermined
    var requestedWorkoutAuthStatus: HealthKitPermissionStatus?
    var workouts: [WorkoutActivitySample] = []
    var requestWorkoutAuthCallCount = 0
    var fetchWorkoutsCallCount = 0
    var shouldThrowOnWorkoutRequest = false
    var shouldThrowOnWorkoutFetch = false

    init(
        isAvailable: Bool = true,
        summary: HealthKitAuthorizationSummary = .notDetermined,
        requestedSummary: HealthKitAuthorizationSummary? = nil,
        workoutAuthStatus: HealthKitPermissionStatus = .notDetermined,
        requestedWorkoutAuthStatus: HealthKitPermissionStatus? = nil
    ) {
        self.isHealthDataAvailable = isAvailable
        self.summary = summary
        self.requestedSummary = requestedSummary
        self.workoutAuthStatus = workoutAuthStatus
        self.requestedWorkoutAuthStatus = requestedWorkoutAuthStatus
    }

    func currentAuthorizationSummary() async -> HealthKitAuthorizationSummary {
        guard isHealthDataAvailable else { return .unavailable }
        return summary
    }

    func requestAuthorization() async throws -> HealthKitAuthorizationSummary {
        requestAuthorizationCallCount += 1
        if shouldThrowOnRequest {
            throw NSError(domain: "com.ferrandini.hydro.tests", code: 1, userInfo: [NSLocalizedDescriptionKey: "HealthKit mock error"])
        }
        if let requestedSummary {
            summary = requestedSummary
        }
        return await currentAuthorizationSummary()
    }

    func saveDietaryWaterSample(
        logID: UUID,
        amountMl: Double,
        date: Date,
        syncIdentifier: String,
        syncVersion: Int
    ) async throws {
        savedCalls.append((logID, amountMl, date, syncIdentifier, syncVersion))
        samples.removeAll { $0.syncIdentifier == syncIdentifier }
        samples.append(
            HealthKitSampleRecord(
                id: logID,
                amountMl: amountMl,
                startDate: date,
                sourceBundleIdentifier: "com.ferrandini.hydro.app",
                syncIdentifier: syncIdentifier,
                syncVersion: syncVersion,
                metadataOrigin: HealthKitService.originMetadataValue
            )
        )
    }

    func deleteDietaryWaterSample(syncIdentifier: String) async throws {
        deletedSyncIdentifiers.append(syncIdentifier)
        samples.removeAll { $0.syncIdentifier == syncIdentifier }
    }

    func fetchDietaryWaterSamples(from startDate: Date, to endDate: Date) async throws -> [HealthKitSampleRecord] {
        samples.filter { $0.startDate >= startDate && $0.startDate < endDate }
    }

    func workoutAuthorizationStatus() async -> HealthKitPermissionStatus {
        guard isHealthDataAvailable else { return .unavailable }
        return workoutAuthStatus
    }

    func requestWorkoutAuthorization() async throws -> HealthKitPermissionStatus {
        requestWorkoutAuthCallCount += 1
        if shouldThrowOnWorkoutRequest {
            throw NSError(domain: "com.ferrandini.hydro.tests", code: 2, userInfo: [NSLocalizedDescriptionKey: "HealthKit workout mock error"])
        }
        if let requestedWorkoutAuthStatus {
            workoutAuthStatus = requestedWorkoutAuthStatus
        }
        return await workoutAuthorizationStatus()
    }

    func fetchWorkouts(from startDate: Date, to endDate: Date) async throws -> [WorkoutActivitySample] {
        fetchWorkoutsCallCount += 1
        if shouldThrowOnWorkoutFetch {
            throw NSError(domain: "com.ferrandini.hydro.tests", code: 3, userInfo: [NSLocalizedDescriptionKey: "HealthKit workout fetch error"])
        }
        return workouts.filter { $0.startDate >= startDate && $0.startDate < endDate }
    }
}

@Suite("Phase 6 Apple Watch Offline Sync & HealthKit Integration Tests")
struct HealthKitAndWatchSyncTests {
    private let spanish = Locale(identifier: "es")

    private func makeIsolatedDefaults() throws -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "com.ferrandini.hydro.phase6.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        return (defaults, suiteName)
    }

    // MARK: - 1. Watch Offline Queue, Flush & Conflict Resolution

    @Test("WatchSyncManager persists offline operations, coalesces duplicates, and clears on flush")
    @MainActor
    func watchOfflineQueueCoalescingAndFlush() throws {
        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let manager = WatchSyncManager(userDefaults: defaults)
        #expect(manager.pendingOperationsCount == 0)

        let logID = UUID()
        let baseDate = Date(timeIntervalSince1970: 1_796_600_000)
        let originalLog = WaterLog(
            id: logID,
            timestamp: baseDate,
            amountMl: 250,
            containerType: "Glass",
            source: IntakeSource.watchQuickAdd.rawValue
        )
        manager.syncAddedLog(originalLog)
        #expect(manager.pendingOperationsCount == 1)

        // Updating the same log offline must coalesce instead of duplicating the queue entry
        originalLog.amountMl = 500
        originalLog.updatedAt = baseDate.addingTimeInterval(60)
        manager.syncUpdatedLog(originalLog)
        #expect(manager.pendingOperationsCount == 1)

        // Goal update adds a distinct pending operation
        manager.syncGoalUpdate(2500)
        #expect(manager.pendingOperationsCount == 2)

        // Re-initializing manager restores persisted pending queue from UserDefaults
        let reloadedManager = WatchSyncManager(userDefaults: defaults)
        #expect(reloadedManager.pendingOperationsCount == 2)

        // Failed transport keeps pending items intact
        let failedFlush = reloadedManager.flushPendingOperations { _ in false }
        #expect(failedFlush == false)
        #expect(reloadedManager.pendingOperationsCount == 2)

        // Successful transport delivers coalesced payload and clears queue
        var deliveredPayload: WatchSyncPayload?
        let succeededFlush = reloadedManager.flushPendingOperations { payload in
            deliveredPayload = payload
            return true
        }
        #expect(succeededFlush == true)
        #expect(reloadedManager.pendingOperationsCount == 0)
        #expect(deliveredPayload?.logs.count == 1)
        #expect(deliveredPayload?.logs.first?.amountMl == 500)
        #expect(deliveredPayload?.dailyGoalMl == 2500)
    }

    @Test("WatchSyncMerger resolves simultaneous Watch/iPhone edits by updatedAt and respects tombstone timestamps")
    func watchConflictResolutionAndTombstones() {
        let idA = UUID()
        let idB = UUID()
        let t0 = Date(timeIntervalSince1970: 1_796_600_000)
        let t1 = t0.addingTimeInterval(120)
        let t2 = t0.addingTimeInterval(240)

        let localNewer = WaterLog(id: idA, timestamp: t0, amountMl: 600, containerType: "Bottle", updatedAt: t2)
        let localOlder = WaterLog(id: idB, timestamp: t0, amountMl: 250, containerType: "Glass", updatedAt: t0)

        let incomingOlderForA = WatchWaterLogDTO(id: idA, timestamp: t0, amountMl: 300, containerType: "Glass", updatedAt: t1)
        let incomingNewerForB = WatchWaterLogDTO(id: idB, timestamp: t0, amountMl: 750, containerType: "Flask", updatedAt: t2)

        let deletedID = UUID()
        let staleUpsertForDeleted = WatchWaterLogDTO(id: deletedID, timestamp: t0, amountMl: 400, containerType: "Mug", updatedAt: t1)

        var inserted: [WaterLog] = []
        var deleted: [WaterLog] = []

        let payload = WatchSyncPayload(
            logs: [incomingOlderForA, incomingNewerForB, staleUpsertForDeleted],
            deletedLogIDs: [deletedID],
            deletedLogTimestamps: [deletedID: t2],
            sentAt: t2
        )

        let result = WatchSyncMerger.merge(
            payload: payload,
            into: [localNewer, localOlder],
            knownDeletedTimestamps: [:],
            currentGoalMl: 2000,
            currentGoalUpdatedAt: nil,
            insert: { inserted.append($0) },
            delete: { deleted.append($0) }
        )

        // localNewer (t2) must NOT be overwritten by older remote edit (t1)
        #expect(localNewer.amountMl == 600)
        // localOlder (t0) MUST be updated by newer remote edit (t2)
        #expect(localOlder.amountMl == 750)
        #expect(localOlder.containerType == "Flask")
        // Stale upsert for deletedID (t1 < tombstone t2) must NOT be inserted
        #expect(inserted.isEmpty)
        #expect(deleted.isEmpty)
        #expect(result.updatedCount == 1)
        #expect(result.insertedCount == 0)
        #expect(result.resolvedTombstones[deletedID] == t2)
    }

    // MARK: - 2. HealthKit Integration, Loop/Duplicate Prevention & Permission States

    @Test("HealthKitService stays opt-in at launch, avoids unsolicited prompts, and gracefully handles denied/unavailable states")
    @MainActor
    func healthKitOptInAndPermissionTransitions() async throws {
        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let unavailableClient = MockHealthKitClient(isAvailable: false)
        let unavailableService = HealthKitService(client: unavailableClient, defaults: defaults)
        #expect(unavailableService.isHealthKitEnabled == false)
        await unavailableService.refreshAuthorizationStatus()
        #expect(unavailableService.authorizationSummary == .unavailable)
        #expect(unavailableClient.requestAuthorizationCallCount == 0)

        let unavailableGranted = await unavailableService.enableAndAuthorize()
        #expect(unavailableGranted == false)
        #expect(unavailableService.isHealthKitEnabled == false)

        // Transition: notDetermined -> authorized -> denied -> disabled
        let client = MockHealthKitClient(
            isAvailable: true,
            summary: .notDetermined,
            requestedSummary: HealthKitAuthorizationSummary(isAvailable: true, writeStatus: .authorized, readStatus: .authorized)
        )
        let service = HealthKitService(client: client, defaults: defaults)
        await service.refreshAuthorizationStatus()
        #expect(service.authorizationSummary.writeStatus == .notDetermined)
        #expect(client.requestAuthorizationCallCount == 0)

        let granted = await service.enableAndAuthorize()
        #expect(granted == true)
        #expect(client.requestAuthorizationCallCount == 1)
        #expect(service.isHealthKitEnabled == true)
        #expect(service.authorizationSummary.writeStatus == .authorized)

        // Simulate user revoking permission in iOS Health settings
        client.summary = HealthKitAuthorizationSummary(isAvailable: true, writeStatus: .denied, readStatus: .notDetermined)
        await service.refreshAuthorizationStatus()
        #expect(service.authorizationSummary.writeStatus == .denied)

        // Disabling clears opt-in state cleanly
        service.disableHealthKit()
        #expect(service.isHealthKitEnabled == false)
    }

    @Test("HealthKitService exports Hydro logs with syncIdentifier, prevents duplicates & export loops, and imports external samples cleanly")
    @MainActor
    func healthKitBidirectionalSyncAndLoopPrevention() async throws {
        let container = try HydroModelContainerFactory.makeContainer(inMemory: true)
        let (defaults, suite) = try makeIsolatedDefaults()
        defer {
            _ = container
            defaults.removePersistentDomain(forName: suite)
        }

        let now = Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2026, month: 12, day: 9, hour: 14, minute: 0)
        )!
        let hydrationService = HydrationService(
            modelContext: container.mainContext,
            watchSyncManager: nil,
            defaults: defaults
        )

        let hydroLog = try hydrationService.addLog(
            amountMl: 500,
            containerType: ContainerPreset.bottle.rawValue,
            timestamp: now.addingTimeInterval(-1800),
            source: .iosQuickAdd
        )

        let externalSampleID = UUID()
        let externalSample = HealthKitSampleRecord(
            id: externalSampleID,
            amountMl: 300,
            startDate: now.addingTimeInterval(-900),
            sourceBundleIdentifier: "com.thirdparty.watertracker"
        )
        // Also seed a HealthKit sample that carries Hydro's bundle/syncIdentifier so import skips it
        let hydroMirrorID = UUID()
        let hydroMirrorSample = HealthKitSampleRecord(
            id: hydroMirrorID,
            amountMl: 250,
            startDate: now.addingTimeInterval(-600),
            sourceBundleIdentifier: "com.ferrandini.hydro.app",
            syncIdentifier: HealthKitService.syncIdentifier(for: hydroMirrorID),
            syncVersion: 1,
            metadataOrigin: HealthKitService.originMetadataValue
        )

        let mockClient = MockHealthKitClient(
            isAvailable: true,
            summary: HealthKitAuthorizationSummary(isAvailable: true, writeStatus: .authorized, readStatus: .authorized),
            requestedSummary: HealthKitAuthorizationSummary(isAvailable: true, writeStatus: .authorized, readStatus: .authorized)
        )
        mockClient.samples = [externalSample, hydroMirrorSample]

        let healthKit = HealthKitService(
            client: mockClient,
            defaults: defaults,
            appBundleIdentifier: "com.ferrandini.hydro.app"
        )
        healthKit.configure(modelContainer: container, hydrationService: hydrationService)
        healthKit.isHealthKitEnabled = true

        await healthKit.syncNow(referenceDate: now, calendar: Calendar(identifier: .gregorian))

        // 1. Hydro log was exported once with HKMetadataKeySyncIdentifier
        #expect(mockClient.savedCalls.count == 1)
        #expect(mockClient.savedCalls.first?.logID == hydroLog.id)
        #expect(mockClient.savedCalls.first?.syncIdentifier == HealthKitService.syncIdentifier(for: hydroLog.id))

        // 2. External sample was imported as .healthKitExternal, while hydroMirrorSample was skipped
        let allLogs = try container.mainContext.fetch(FetchDescriptor<WaterLog>(sortBy: [SortDescriptor(\.timestamp)]))
        #expect(allLogs.count == 2)
        let importedLog = try #require(allLogs.first { $0.id == externalSampleID })
        #expect(importedLog.source == IntakeSource.healthKitExternal.rawValue)
        #expect(importedLog.amountMl == 300)
        #expect(allLogs.contains { $0.id == hydroMirrorID } == false)
        #expect(healthKit.externalTodayIntakeMl == 300)
        #expect(healthKit.externalSampleCount == 1)

        // 3. Running syncNow a second time MUST NOT re-export hydroLog, MUST NOT export importedLog, and MUST NOT duplicate externalSample
        await healthKit.syncNow(referenceDate: now, calendar: Calendar(identifier: .gregorian))
        #expect(mockClient.savedCalls.count == 1)
        let logsAfterSecondSync = try container.mainContext.fetch(FetchDescriptor<WaterLog>())
        #expect(logsAfterSecondSync.count == 2)

        // 4. Editing hydroLog bumps syncVersion and updates HealthKit without creating a new log
        try hydrationService.updateLog(
            hydroLog,
            amountMl: 600,
            timestamp: hydroLog.timestamp,
            containerType: hydroLog.containerType
        )
        await healthKit.syncNow(referenceDate: now, calendar: Calendar(identifier: .gregorian))
        #expect(mockClient.savedCalls.count == 2)
        #expect(mockClient.savedCalls.last?.amountMl == 600)

        // 5. Deleting hydroLog removes its HealthKit sample
        try hydrationService.deleteLog(hydroLog)
        await healthKit.syncNow(referenceDate: now, calendar: Calendar(identifier: .gregorian))
        #expect(mockClient.deletedSyncIdentifiers.contains(HealthKitService.syncIdentifier(for: hydroLog.id)))
    }

    @Test("Denied HealthKit write permission prevents HealthKit saves while keeping local Hydro persistence working")
    @MainActor
    func deniedWritePermissionAllowsLocalHydration() async throws {
        let container = try HydroModelContainerFactory.makeContainer(inMemory: true)
        let (defaults, suite) = try makeIsolatedDefaults()
        defer {
            _ = container
            defaults.removePersistentDomain(forName: suite)
        }

        let hydrationService = HydrationService(modelContext: container.mainContext, watchSyncManager: nil, defaults: defaults)
        try hydrationService.addLog(amountMl: 250, containerType: "Glass")

        let deniedClient = MockHealthKitClient(
            isAvailable: true,
            summary: HealthKitAuthorizationSummary(isAvailable: true, writeStatus: .denied, readStatus: .notDetermined)
        )
        let healthKit = HealthKitService(client: deniedClient, defaults: defaults)
        healthKit.configure(modelContainer: container, hydrationService: hydrationService)
        healthKit.isHealthKitEnabled = true

        await healthKit.syncNow()
        #expect(deniedClient.savedCalls.isEmpty)
        #expect(hydrationService.todayTotal() == 250)
    }

    @Test("Phase 6 Apple Watch & HealthKit strings translate cleanly to Spanish")
    func phase6SpanishLocalization() {
        #expect(IntakeSource.healthKitExternal.localizedLabel(locale: spanish) == "Salud de Apple")
        #expect(HealthKitPermissionStatus.authorized.localizedLabel(locale: spanish) == "Autorizado")
        #expect(HealthKitPermissionStatus.denied.localizedLabel(locale: spanish) == "Denegado")
        #expect(HealthKitPermissionStatus.unavailable.localizedLabel(locale: spanish) == "No disponible")
        #expect(L10n.string("Pending Queue", locale: spanish) == "Cola pendiente")
        #expect(L10n.string("\(2) pending", locale: spanish) == "2 pendientes")
        #expect(L10n.string("Sync with Apple Health", locale: spanish) == "Sincronizar con Salud de Apple")
    }
}
