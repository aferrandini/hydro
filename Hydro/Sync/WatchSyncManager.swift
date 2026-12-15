import Foundation
import SwiftData
#if canImport(WatchConnectivity) && !os(macOS)
import WatchConnectivity
#endif

/// Manages bidirectional synchronization between iPhone (`Hydro`) and Apple Watch (`HydroWatch`)
/// using `WatchConnectivity` (`WCSession`) and SwiftData deduplication.
@MainActor
final class WatchSyncManager: NSObject, ObservableObject {
    static let shared = WatchSyncManager()
    nonisolated static let didApplyRemoteChangesNotification = Notification.Name("hydro.watchSync.didApplyRemoteChanges")
    nonisolated static let affectedLogIDsUserInfoKey = "affectedLogIDs"

    @Published private(set) var isReachable: Bool = false
    @Published private(set) var isCompanionAvailable: Bool = false
    @Published private(set) var isActivated: Bool = false
    @Published private(set) var lastSyncDate: Date?
    @Published private(set) var pendingOperationsCount: Int = 0

    nonisolated static let containersUpdatedAtDefaultsKey = "hydro.watchsync.containersUpdatedAt.v1"

    private static let tombstonesDefaultsKey = "hydro.watchsync.deletedTimestamps.v2"
    private static let legacyTombstonesDefaultsKey = "hydro.watchsync.deletedIDs.v1"
    private static let goalUpdatedAtDefaultsKey = "hydro.watchsync.goalUpdatedAt.v1"
    private static let preferredVolumeUnitUpdatedAtDefaultsKey = "hydro.watchsync.preferredVolumeUnitUpdatedAt.v1"
    private static let pendingOpsDefaultsKey = "hydro.watchsync.pendingOps.v1"
    private static let dailyGoalDefaultsKey = "dailyGoalMl"
    private static let maxStoredTombstones = 500

    private var modelContainer: ModelContainer?
    private let defaults: UserDefaults
    private let appliesRemoteContainerCatalog: Bool
    private var lastAppliedPeerGoal: (value: Double, appliedAt: Date)?
    private var lastAppliedPeerVolumeUnit: (value: String, appliedAt: Date)?

    init(
        userDefaults: UserDefaults? = nil,
        appliesRemoteContainerCatalog: Bool? = nil
    ) {
        #if os(iOS) || os(watchOS)
        self.defaults = userDefaults ?? HydroWidgetStore.sharedDefaults()
        #else
        self.defaults = userDefaults ?? .standard
        #endif
        #if os(watchOS)
        self.appliesRemoteContainerCatalog = appliesRemoteContainerCatalog ?? true
        #else
        self.appliesRemoteContainerCatalog = appliesRemoteContainerCatalog ?? false
        #endif
        super.init()
        self.pendingOperationsCount = loadPendingOperations().count
    }

    /// Registers the SwiftData `ModelContainer` used to read and persist synced `WaterLog` entries.
    func configure(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
    }

    /// Activates the underlying `WCSession` when supported on the current platform.
    func activate() {
        #if canImport(WatchConnectivity) && !os(macOS)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        if session.activationState != .activated {
            session.activate()
        } else {
            refreshSessionState(session)
        }
        #endif
    }

    // MARK: - Outbound Sync API

    /// Broadcasts a newly logged `WaterLog` entry to the paired device, queuing offline if unreachable.
    func syncAddedLog(_ log: WaterLog) {
        let dto = WatchWaterLogDTO(from: log)
        let payload = WatchSyncPayload(
            logs: [dto],
            deletedLogIDs: [],
            dailyGoalMl: currentGoalMl,
            dailyGoalUpdatedAt: goalUpdatedAt
        )
        dispatchPayload(
            payload,
            pendingOperationsOnFailure: [.upsert(dto)],
            includeApplicationContext: false
        )
        pushApplicationContextSnapshot()
    }

    /// Broadcasts an edited `WaterLog` entry (carrying `updatedAt`) to the paired device, queuing offline if unreachable.
    func syncUpdatedLog(_ log: WaterLog) {
        var dto = WatchWaterLogDTO(from: log)
        if dto.updatedAt == nil {
            dto.updatedAt = .now
        }
        let payload = WatchSyncPayload(
            logs: [dto],
            deletedLogIDs: [],
            dailyGoalMl: currentGoalMl,
            dailyGoalUpdatedAt: goalUpdatedAt
        )
        dispatchPayload(
            payload,
            pendingOperationsOnFailure: [.upsert(dto)],
            includeApplicationContext: false
        )
        pushApplicationContextSnapshot()
    }

    /// Records a timestamped tombstone and notifies the paired device of a deleted `WaterLog` ID.
    func syncDeletedLog(id: UUID) {
        let now = Date.now
        var tombstones = loadTombstones()
        tombstones[id] = now
        saveTombstones(tombstones)

        let payload = WatchSyncPayload(
            logs: [],
            deletedLogIDs: [id],
            deletedLogTimestamps: [id: now],
            dailyGoalMl: currentGoalMl,
            dailyGoalUpdatedAt: goalUpdatedAt,
            sentAt: now
        )
        dispatchPayload(
            payload,
            pendingOperationsOnFailure: [.delete(id: id, deletedAt: now)],
            includeApplicationContext: false
        )
        pushApplicationContextSnapshot()
    }

    /// Records timestamped tombstones for cleared logs and notifies the paired device.
    func syncClearedLogs(ids: [UUID]) {
        guard !ids.isEmpty else { return }
        let now = Date.now
        var tombstones = loadTombstones()
        var deletedTimestamps: [UUID: Date] = [:]
        var pendingOps: [PendingSyncOperation] = []
        for id in ids {
            tombstones[id] = now
            deletedTimestamps[id] = now
            pendingOps.append(.delete(id: id, deletedAt: now))
        }
        saveTombstones(tombstones)

        let payload = WatchSyncPayload(
            logs: [],
            deletedLogIDs: ids,
            deletedLogTimestamps: deletedTimestamps,
            dailyGoalMl: currentGoalMl,
            dailyGoalUpdatedAt: goalUpdatedAt,
            sentAt: now
        )
        dispatchPayload(
            payload,
            pendingOperationsOnFailure: pendingOps,
            includeApplicationContext: false
        )
        pushApplicationContextSnapshot()
    }

    /// Broadcasts a daily goal update (`dailyGoalMl`) with timestamp resolution.
    func syncGoalUpdate(_ newGoalMl: Double) {
        guard newGoalMl > 0 else { return }
        if let peerGoal = lastAppliedPeerGoal,
           abs(peerGoal.value - newGoalMl) < 0.001,
           Date.now.timeIntervalSince(peerGoal.appliedAt) < 2.0 {
            return
        }
        let now = Date.now
        saveGoalUpdatedAt(now)

        let payload = WatchSyncPayload(
            logs: [],
            deletedLogIDs: [],
            dailyGoalMl: newGoalMl,
            dailyGoalUpdatedAt: now,
            sentAt: now
        )
        dispatchPayload(
            payload,
            pendingOperationsOnFailure: [.goalUpdate(goalMl: newGoalMl, updatedAt: now)],
            includeApplicationContext: false
        )
        pushApplicationContextSnapshot()
    }

    /// Broadcasts the user's volume unit preference (`preferredVolumeUnit`) with latest-write-wins timestamp resolution.
    func syncPreferredVolumeUnit(_ rawValue: String) {
        guard VolumeUnitPreference(rawValue: rawValue) != nil else { return }
        if let peerUnit = lastAppliedPeerVolumeUnit,
           peerUnit.value == rawValue,
           Date.now.timeIntervalSince(peerUnit.appliedAt) < 2.0 {
            return
        }
        let nowMs = (Date.now.timeIntervalSince1970 * 1000.0).rounded()
        var now = Date(timeIntervalSince1970: nowMs / 1000.0)
        if let previous = preferredVolumeUnitUpdatedAt, now <= previous {
            let nextMs = (previous.timeIntervalSince1970 * 1000.0).rounded() + 1.0
            now = Date(timeIntervalSince1970: nextMs / 1000.0)
        }
        savePreferredVolumeUnitUpdatedAt(now)

        let payload = WatchSyncPayload(
            logs: [],
            deletedLogIDs: [],
            preferredVolumeUnit: rawValue,
            preferredVolumeUnitUpdatedAt: now,
            sentAt: now
        )
        dispatchPayload(
            payload,
            pendingOperationsOnFailure: [.preferredVolumeUnit(rawValue: rawValue, updatedAt: now)],
            includeApplicationContext: false
        )
        pushApplicationContextSnapshot()
    }

    /// Broadcasts the authoritative iPhone `CustomContainer` catalog to Apple Watch, queuing offline if unreachable.
    func syncContainers(_ containers: [CustomContainer]) {
        let nowMs = (Date.now.timeIntervalSince1970 * 1000.0).rounded()
        var now = Date(timeIntervalSince1970: nowMs / 1000.0)
        if let previous = containersUpdatedAt, now <= previous {
            let nextMs = (previous.timeIntervalSince1970 * 1000.0).rounded() + 1.0
            now = Date(timeIntervalSince1970: nextMs / 1000.0)
        }
        saveContainersUpdatedAt(now)
        let dtos = containers
            .sorted { $0.sortOrder < $1.sortOrder }
            .map(WatchCustomContainerDTO.init(from:))

        let payload = WatchSyncPayload(
            logs: [],
            deletedLogIDs: [],
            dailyGoalMl: currentGoalMl,
            dailyGoalUpdatedAt: goalUpdatedAt,
            containers: dtos,
            containersUpdatedAt: now,
            sentAt: now
        )
        dispatchPayload(
            payload,
            pendingOperationsOnFailure: [.containerCatalog(containers: dtos, updatedAt: now)],
            includeApplicationContext: false
        )
        pushApplicationContextSnapshot()
    }

    /// Refreshes `pendingOperationsCount` from shared `UserDefaults` (e.g. after Watch Smart Stack quick-add).
    func refreshPendingOperationsCount() {
        pendingOperationsCount = loadPendingOperations().count
    }

    /// Flushes any queued offline sync operations and pushes a full snapshot when reachable.
    func syncFullState() {
        refreshPendingOperationsCount()
        _ = flushPendingOperations()
        guard let payload = buildFullSnapshotPayload() else { return }
        dispatchPayload(payload, pendingOperationsOnFailure: [], includeApplicationContext: true)
    }

    /// Attempts to deliver all queued offline `PendingSyncOperation` items.
    /// Returns `true` when the queue was emptied (or already empty).
    @discardableResult
    func flushPendingOperations(transportHandler: ((WatchSyncPayload) -> Bool)? = nil) -> Bool {
        let pending = loadPendingOperations()
        guard !pending.isEmpty else { return true }
        guard let payload = WatchSyncMerger.buildPayload(from: pending) else {
            clearPendingOperations()
            return true
        }

        if let transportHandler {
            guard transportHandler(payload) else { return false }
            clearPendingOperations()
            lastSyncDate = .now
            return true
        }

        #if canImport(WatchConnectivity) && !os(macOS)
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        guard session.activationState == .activated else { return false }
        let dict = payload.toDictionary()
        guard !dict.isEmpty else { return false }

        if session.isReachable {
            session.sendMessage(dict, replyHandler: nil) { [weak self] _ in
                Task { @MainActor [weak self] in
                    for op in pending {
                        self?.enqueuePendingOperation(op)
                    }
                }
            }
            clearPendingOperations()
            lastSyncDate = .now
            return true
        } else {
            session.transferUserInfo(dict)
            try? session.updateApplicationContext(dict)
            return false
        }
        #else
        return false
        #endif
    }

    /// Returns a snapshot of currently queued offline sync operations (for testing and diagnostics).
    func pendingOperationsSnapshot() -> [PendingSyncOperation] {
        loadPendingOperations()
    }

    /// Queues an offline sync operation, coalescing/deduplicating prior operations for the same log UUID.
    func enqueuePendingOperation(_ operation: PendingSyncOperation) {
        let updated = WatchSyncMerger.coalescingPendingOperations(loadPendingOperations(), adding: operation)
        savePendingOperations(updated)
    }

    // MARK: - Merge Execution

    func applyIncomingPayload(_ payload: WatchSyncPayload) {
        guard let modelContainer else { return }
        let context = modelContainer.mainContext
        let existingLogs = (try? context.fetch(FetchDescriptor<WaterLog>())) ?? []
        let tombstones = loadTombstones()

        let result = WatchSyncMerger.merge(
            payload: payload,
            into: existingLogs,
            knownDeletedTimestamps: tombstones,
            currentGoalMl: currentGoalMl,
            currentGoalUpdatedAt: goalUpdatedAt,
            currentPreferredVolumeUnit: currentPreferredVolumeUnit,
            currentPreferredVolumeUnitUpdatedAt: preferredVolumeUnitUpdatedAt,
            insert: { newLog in
                context.insert(newLog)
            },
            update: { existingLog, dto in
                existingLog.timestamp = dto.timestamp
                existingLog.amountMl = dto.amountMl
                existingLog.containerType = dto.containerType
                existingLog.updatedAt = dto.updatedAt ?? .now
                if let source = dto.source {
                    existingLog.source = source
                }
                existingLog.containerID = dto.containerID
                existingLog.containerIconOverride = dto.containerIconOverride
                existingLog.containerColorHex = dto.containerColorHex
            },
            delete: { logToDelete in
                context.delete(logToDelete)
            }
        )

        saveTombstones(result.resolvedTombstones)

        if let resolvedGoal = result.resolvedGoalMl {
            lastAppliedPeerGoal = (resolvedGoal, .now)
            defaults.set(resolvedGoal, forKey: Self.dailyGoalDefaultsKey)
            saveGoalUpdatedAt(result.resolvedGoalUpdatedAt ?? .now)
        }

        if let resolvedUnit = result.resolvedPreferredVolumeUnit,
           let preference = VolumeUnitPreference(rawValue: resolvedUnit) {
            lastAppliedPeerVolumeUnit = (resolvedUnit, .now)
            HydroWidgetStore.setPreferredVolumeUnit(preference, userDefaults: defaults)
            savePreferredVolumeUnitUpdatedAt(result.resolvedPreferredVolumeUnitUpdatedAt ?? .now)
        }

        let containerResult: WatchSyncMerger.ContainerMergeResult
        if appliesRemoteContainerCatalog {
            let existingContainers = (try? context.fetch(FetchDescriptor<CustomContainer>())) ?? []
            containerResult = WatchSyncMerger.mergeContainers(
                payload: payload,
                into: existingContainers,
                lastAppliedCatalogUpdatedAt: containersUpdatedAt,
                insert: { newContainer in
                    context.insert(newContainer)
                },
                delete: { containerToDelete in
                    context.delete(containerToDelete)
                }
            )
            if let resolvedCatalogDate = containerResult.resolvedContainersUpdatedAt {
                saveContainersUpdatedAt(resolvedCatalogDate)
            }
        } else {
            containerResult = WatchSyncMerger.ContainerMergeResult(
                insertedCount: 0,
                updatedCount: 0,
                deletedCount: 0,
                resolvedContainersUpdatedAt: nil
            )
        }

        let hasLogChanges = result.insertedCount > 0 || result.updatedCount > 0 || result.deletedCount > 0
        let hasContainerChanges = containerResult.hasChanges
        if hasLogChanges || hasContainerChanges {
            try? context.save()
            NotificationCenter.default.post(
                name: Self.didApplyRemoteChangesNotification,
                object: self,
                userInfo: [Self.affectedLogIDsUserInfoKey: result.affectedLogIDs]
            )
        }

        lastSyncDate = .now

        #if os(iOS) || os(watchOS)
        if hasLogChanges || result.resolvedGoalMl != nil || result.resolvedPreferredVolumeUnit != nil {
            let refreshedLogs = (try? context.fetch(FetchDescriptor<WaterLog>())) ?? existingLogs
            let todayTotal = HydrationCalculator.totalIntake(in: refreshedLogs)
            HydroWidgetStore.saveSnapshot(
                todayTotalMl: todayTotal,
                dailyGoalMl: currentGoalMl,
                userDefaults: defaults
            )
            HydroWidgetStore.reloadWidgets(force: true, throttleDefaults: defaults)
        }
        #endif
    }

    // MARK: - Private Helpers

    private var currentGoalMl: Double {
        let stored = defaults.double(forKey: Self.dailyGoalDefaultsKey)
        return stored > 0 ? stored : 2000.0
    }

    private var goalUpdatedAt: Date? {
        defaults.object(forKey: Self.goalUpdatedAtDefaultsKey) as? Date
    }

    private func saveGoalUpdatedAt(_ date: Date) {
        defaults.set(date, forKey: Self.goalUpdatedAtDefaultsKey)
    }

    private var containersUpdatedAt: Date? {
        defaults.object(forKey: Self.containersUpdatedAtDefaultsKey) as? Date
    }

    private func saveContainersUpdatedAt(_ date: Date) {
        defaults.set(date, forKey: Self.containersUpdatedAtDefaultsKey)
    }

    private var currentPreferredVolumeUnit: String? {
        defaults.string(forKey: HydroWidgetStore.preferredVolumeUnitKey)
    }

    private var preferredVolumeUnitUpdatedAt: Date? {
        defaults.object(forKey: Self.preferredVolumeUnitUpdatedAtDefaultsKey) as? Date
    }

    private func savePreferredVolumeUnitUpdatedAt(_ date: Date) {
        defaults.set(date, forKey: Self.preferredVolumeUnitUpdatedAtDefaultsKey)
    }

    private func loadTombstones() -> [UUID: Date] {
        var result: [UUID: Date] = [:]

        if let rawDict = defaults.dictionary(forKey: Self.tombstonesDefaultsKey) as? [String: Double] {
            for (uuidString, timestamp) in rawDict {
                if let uuid = UUID(uuidString: uuidString) {
                    result[uuid] = Date(timeIntervalSince1970: timestamp)
                }
            }
        }

        // Migrate any v1 untimestamped tombstones smoothly if present.
        if let legacyIDs = defaults.stringArray(forKey: Self.legacyTombstonesDefaultsKey), !legacyIDs.isEmpty {
            let fallbackDate = Date.distantPast
            for uuidString in legacyIDs {
                if let uuid = UUID(uuidString: uuidString), result[uuid] == nil {
                    result[uuid] = fallbackDate
                }
            }
            defaults.removeObject(forKey: Self.legacyTombstonesDefaultsKey)
            saveTombstones(result)
        }

        return result
    }

    private func saveTombstones(_ tombstones: [UUID: Date]) {
        let pruned = WatchSyncMerger.pruneTombstones(tombstones, maxCount: Self.maxStoredTombstones)
        var encoded: [String: Double] = [:]
        encoded.reserveCapacity(pruned.count)
        for (id, date) in pruned {
            encoded[id.uuidString] = date.timeIntervalSince1970
        }
        defaults.set(encoded, forKey: Self.tombstonesDefaultsKey)
    }

    private func buildFullSnapshotPayload() -> WatchSyncPayload? {
        guard let modelContainer else { return nil }
        let context = modelContainer.mainContext
        let logs = (try? context.fetch(FetchDescriptor<WaterLog>())) ?? []
        let tombstones = loadTombstones()
        #if !os(watchOS)
        let containers = (try? context.fetch(
            FetchDescriptor<CustomContainer>(sortBy: [SortDescriptor(\.sortOrder, order: .forward)])
        )) ?? []
        let includeContainers = !containers.isEmpty || containersUpdatedAt != nil
        return WatchSyncMerger.makeFullSnapshotPayload(
            logs: logs,
            deletedLogIDs: Set(tombstones.keys),
            deletedLogTimestamps: tombstones,
            dailyGoalMl: currentGoalMl,
            dailyGoalUpdatedAt: goalUpdatedAt,
            containers: includeContainers ? containers : nil,
            containersUpdatedAt: containersUpdatedAt,
            preferredVolumeUnit: currentPreferredVolumeUnit,
            preferredVolumeUnitUpdatedAt: preferredVolumeUnitUpdatedAt
        )
        #else
        return WatchSyncMerger.makeFullSnapshotPayload(
            logs: logs,
            deletedLogIDs: Set(tombstones.keys),
            deletedLogTimestamps: tombstones,
            dailyGoalMl: currentGoalMl,
            dailyGoalUpdatedAt: goalUpdatedAt,
            preferredVolumeUnit: currentPreferredVolumeUnit,
            preferredVolumeUnitUpdatedAt: preferredVolumeUnitUpdatedAt
        )
        #endif
    }

    private func loadPendingOperations() -> [PendingSyncOperation] {
        WatchSyncPendingStore.load(from: defaults)
    }

    private func savePendingOperations(_ operations: [PendingSyncOperation]) {
        WatchSyncPendingStore.save(operations, to: defaults)
        pendingOperationsCount = operations.count
    }

    private func clearPendingOperations() {
        WatchSyncPendingStore.clear(in: defaults)
        pendingOperationsCount = 0
    }

    private func pushApplicationContextSnapshot() {
        #if canImport(WatchConnectivity) && !os(macOS)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated,
              let payload = buildFullSnapshotPayload() else { return }
        let dict = payload.toDictionary()
        guard !dict.isEmpty else { return }
        try? session.updateApplicationContext(dict)
        #endif
    }

    private func dispatchPayload(
        _ payload: WatchSyncPayload,
        pendingOperationsOnFailure: [PendingSyncOperation],
        includeApplicationContext: Bool
    ) {
        #if canImport(WatchConnectivity) && !os(macOS)
        guard WCSession.isSupported() else {
            for op in pendingOperationsOnFailure {
                enqueuePendingOperation(op)
            }
            return
        }
        let session = WCSession.default
        guard session.activationState == .activated else {
            for op in pendingOperationsOnFailure {
                enqueuePendingOperation(op)
            }
            return
        }
        let dict = payload.toDictionary()
        guard !dict.isEmpty else { return }

        if session.isReachable {
            session.sendMessage(dict, replyHandler: nil) { [weak self] _ in
                session.transferUserInfo(dict)
                Task { @MainActor [weak self] in
                    for op in pendingOperationsOnFailure {
                        self?.enqueuePendingOperation(op)
                    }
                }
            }
            lastSyncDate = .now
        } else {
            for op in pendingOperationsOnFailure {
                enqueuePendingOperation(op)
            }
            session.transferUserInfo(dict)
        }

        if includeApplicationContext {
            try? session.updateApplicationContext(dict)
        }
        #else
        for op in pendingOperationsOnFailure {
            enqueuePendingOperation(op)
        }
        #endif
    }

    #if canImport(WatchConnectivity) && !os(macOS)
    private func refreshSessionState(_ session: WCSession) {
        isActivated = (session.activationState == .activated)
        isReachable = session.isReachable
        #if os(iOS)
        isCompanionAvailable = session.isPaired && session.isWatchAppInstalled
        #elseif os(watchOS)
        isCompanionAvailable = session.isCompanionAppInstalled
        #endif
    }
    #endif
}

// MARK: - WCSessionDelegate

#if canImport(WatchConnectivity) && !os(macOS)
extension WatchSyncManager: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let contextDict = session.receivedApplicationContext
        Task { @MainActor in
            refreshSessionState(session)
            if let payload = WatchSyncPayload.from(dictionary: contextDict) {
                applyIncomingPayload(payload)
            }
            if activationState == .activated {
                syncFullState()
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            refreshSessionState(session)
            if session.isReachable {
                syncFullState()
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let payload = WatchSyncPayload.from(dictionary: message) else { return }
        Task { @MainActor in
            applyIncomingPayload(payload)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        replyHandler([:])
        guard let payload = WatchSyncPayload.from(dictionary: message) else { return }
        Task { @MainActor in
            applyIncomingPayload(payload)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let payload = WatchSyncPayload.from(dictionary: userInfo) else { return }
        Task { @MainActor in
            applyIncomingPayload(payload)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let payload = WatchSyncPayload.from(dictionary: applicationContext) else { return }
        Task { @MainActor in
            applyIncomingPayload(payload)
        }
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif
}
#endif
