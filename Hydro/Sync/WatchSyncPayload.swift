import Foundation

/// Lightweight, platform-independent data transfer representation of a `WaterLog` entry
/// exchanged between the iPhone and Apple Watch apps via `WatchConnectivity`.
struct WatchWaterLogDTO: Codable, Equatable, Hashable, Sendable, Identifiable {
    let id: UUID
    let timestamp: Date
    let amountMl: Double
    let containerType: String
    var source: String?
    var updatedAt: Date?
    var containerID: UUID?
    var containerIconOverride: String?
    var containerColorHex: String?

    init(
        id: UUID,
        timestamp: Date,
        amountMl: Double,
        containerType: String,
        source: String? = nil,
        updatedAt: Date? = nil,
        containerID: UUID? = nil,
        containerIconOverride: String? = nil,
        containerColorHex: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.amountMl = amountMl
        self.containerType = containerType
        self.source = source
        self.updatedAt = updatedAt
        self.containerID = containerID
        self.containerIconOverride = containerIconOverride
        self.containerColorHex = containerColorHex
    }

    init(from log: WaterLog) {
        self.id = log.id
        self.timestamp = log.timestamp
        self.amountMl = log.amountMl
        self.containerType = log.containerType
        self.source = log.source
        self.updatedAt = log.updatedAt
        self.containerID = log.containerID
        self.containerIconOverride = log.containerIconOverride
        self.containerColorHex = log.containerColorHex
    }

    func toWaterLog() -> WaterLog {
        WaterLog(
            id: id,
            timestamp: timestamp,
            amountMl: amountMl,
            containerType: containerType,
            source: source ?? IntakeSource.watchSync.rawValue,
            updatedAt: updatedAt,
            containerID: containerID,
            containerIconOverride: containerIconOverride,
            containerColorHex: containerColorHex
        )
    }
}

/// Persisted offline sync operation queued when the peer device is unreachable.
enum PendingSyncOperation: Codable, Equatable, Sendable {
    case upsert(WatchWaterLogDTO)
    case delete(id: UUID, deletedAt: Date)
    case goalUpdate(goalMl: Double, updatedAt: Date)

    var targetLogID: UUID? {
        switch self {
        case .upsert(let dto):
            return dto.id
        case .delete(let id, _):
            return id
        case .goalUpdate:
            return nil
        }
    }

    var isGoalUpdate: Bool {
        if case .goalUpdate = self { return true }
        return false
    }
}

/// Shared persistence helper for `PendingSyncOperation` entries so both the Watch app
/// and the `HydroWatchWidget` Smart Stack extension share the exact same offline queue.
enum WatchSyncPendingStore {
    static let pendingOpsDefaultsKey = "hydro.watchsync.pendingOps.v1"

    static func load(from defaults: UserDefaults) -> [PendingSyncOperation] {
        guard let data = defaults.data(forKey: pendingOpsDefaultsKey) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([PendingSyncOperation].self, from: data)) ?? []
    }

    static func save(_ operations: [PendingSyncOperation], to defaults: UserDefaults) {
        if operations.isEmpty {
            defaults.removeObject(forKey: pendingOpsDefaultsKey)
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(operations) {
            defaults.set(data, forKey: pendingOpsDefaultsKey)
        }
    }

    @discardableResult
    static func enqueue(_ operation: PendingSyncOperation, to defaults: UserDefaults) -> [PendingSyncOperation] {
        let updated = WatchSyncMerger.coalescingPendingOperations(load(from: defaults), adding: operation)
        save(updated, to: defaults)
        return updated
    }

    static func clear(in defaults: UserDefaults) {
        defaults.removeObject(forKey: pendingOpsDefaultsKey)
    }
}

/// Wire payload sent over `WCSession` (`sendMessage`, `transferUserInfo`, `updateApplicationContext`).
struct WatchSyncPayload: Codable, Equatable, Sendable {
    static let messageDictionaryKey = "hydroSyncPayload"

    var logs: [WatchWaterLogDTO]
    var deletedLogIDs: [UUID]
    var deletedLogTimestamps: [UUID: Date]?
    var dailyGoalMl: Double?
    var dailyGoalUpdatedAt: Date?
    var sentAt: Date

    init(
        logs: [WatchWaterLogDTO] = [],
        deletedLogIDs: [UUID] = [],
        deletedLogTimestamps: [UUID: Date]? = nil,
        dailyGoalMl: Double? = nil,
        dailyGoalUpdatedAt: Date? = nil,
        sentAt: Date = .now
    ) {
        self.logs = logs
        self.deletedLogIDs = deletedLogIDs
        self.deletedLogTimestamps = deletedLogTimestamps
        self.dailyGoalMl = dailyGoalMl
        self.dailyGoalUpdatedAt = dailyGoalUpdatedAt
        self.sentAt = sentAt
    }

    /// Encodes the payload into a Property-List-compatible dictionary for `WatchConnectivity`.
    func toDictionary() -> [String: Any] {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(self) else {
            return [:]
        }
        return [Self.messageDictionaryKey: data]
    }

    /// Decodes a `WatchSyncPayload` from a `WatchConnectivity` message or context dictionary.
    static func from(dictionary: [String: Any]) -> WatchSyncPayload? {
        guard let data = dictionary[messageDictionaryKey] as? Data else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WatchSyncPayload.self, from: data)
    }
}

/// Pure, deterministic merge, offline-queue coalescing, and deduplication engine for iPhone <-> Apple Watch sync.
enum WatchSyncMerger {
    struct MergeResult: Equatable, Sendable {
        let insertedCount: Int
        let updatedCount: Int
        let deletedCount: Int
        let affectedLogIDs: Set<UUID>
        let resolvedGoalMl: Double?
        let resolvedGoalUpdatedAt: Date?
        let knownDeletedIDs: Set<UUID>
        let resolvedTombstones: [UUID: Date]
    }

    /// Appends a pending sync operation while coalescing/deduplicating prior operations for the same log UUID or goal update.
    static func coalescingPendingOperations(
        _ existing: [PendingSyncOperation],
        adding operation: PendingSyncOperation
    ) -> [PendingSyncOperation] {
        var filtered = existing
        if let targetID = operation.targetLogID {
            filtered.removeAll { $0.targetLogID == targetID }
        } else if operation.isGoalUpdate {
            filtered.removeAll { $0.isGoalUpdate }
        }
        filtered.append(operation)
        return filtered
    }

    /// Builds a combined `WatchSyncPayload` from queued `PendingSyncOperation` items.
    static func buildPayload(
        from operations: [PendingSyncOperation],
        sentAt: Date = .now
    ) -> WatchSyncPayload? {
        guard !operations.isEmpty else { return nil }

        var upserts: [WatchWaterLogDTO] = []
        var deletedTimestamps: [UUID: Date] = [:]
        var latestGoal: (ml: Double, updatedAt: Date)?

        for op in operations {
            switch op {
            case .upsert(let dto):
                deletedTimestamps.removeValue(forKey: dto.id)
                upserts.append(dto)
            case .delete(let id, let deletedAt):
                upserts.removeAll { $0.id == id }
                if let existing = deletedTimestamps[id] {
                    deletedTimestamps[id] = max(existing, deletedAt)
                } else {
                    deletedTimestamps[id] = deletedAt
                }
            case .goalUpdate(let goalMl, let updatedAt):
                if let current = latestGoal {
                    if updatedAt >= current.updatedAt {
                        latestGoal = (goalMl, updatedAt)
                    }
                } else {
                    latestGoal = (goalMl, updatedAt)
                }
            }
        }

        let sortedDeletedIDs = deletedTimestamps.keys.sorted { $0.uuidString < $1.uuidString }
        return WatchSyncPayload(
            logs: deduplicateDTOs(upserts),
            deletedLogIDs: sortedDeletedIDs,
            deletedLogTimestamps: deletedTimestamps.isEmpty ? nil : deletedTimestamps,
            dailyGoalMl: latestGoal?.ml,
            dailyGoalUpdatedAt: latestGoal?.updatedAt,
            sentAt: sentAt
        )
    }

    /// Deduplicates an array of `WatchWaterLogDTO` by `id`. When duplicates exist, prefers the one with the latest `updatedAt`.
    static func deduplicateDTOs(_ dtos: [WatchWaterLogDTO]) -> [WatchWaterLogDTO] {
        var indexByID: [UUID: Int] = [:]
        var result: [WatchWaterLogDTO] = []
        result.reserveCapacity(dtos.count)

        for dto in dtos {
            if let existingIndex = indexByID[dto.id] {
                let existing = result[existingIndex]
                let incomingVersion = dto.updatedAt ?? dto.timestamp
                let existingVersion = existing.updatedAt ?? existing.timestamp
                if (dto.updatedAt != nil && existing.updatedAt == nil) || incomingVersion > existingVersion {
                    result[existingIndex] = dto
                }
            } else {
                indexByID[dto.id] = result.count
                result.append(dto)
            }
        }
        return result
    }

    /// Prunes a `[UUID: Date]` tombstone map deterministically, keeping the `maxCount` most recent deletions.
    static func pruneTombstones(_ tombstones: [UUID: Date], maxCount: Int) -> [UUID: Date] {
        guard maxCount > 0 else { return [:] }
        guard tombstones.count > maxCount else { return tombstones }
        let sortedNewestFirst = tombstones.sorted { lhs, rhs in
            if lhs.value != rhs.value {
                return lhs.value > rhs.value
            }
            return lhs.key.uuidString < rhs.key.uuidString
        }
        return Dictionary(uniqueKeysWithValues: Array(sortedNewestFirst.prefix(maxCount)))
    }

    /// Merges an incoming `WatchSyncPayload` against local `WaterLog` entries, untimestamped tombstones, and daily goal state.
    @discardableResult
    static func merge(
        payload: WatchSyncPayload,
        into existingLogs: [WaterLog],
        knownDeletedIDs: Set<UUID>,
        currentGoalMl: Double,
        currentGoalUpdatedAt: Date?,
        insert: (WaterLog) -> Void,
        update: ((WaterLog, WatchWaterLogDTO) -> Void)? = nil,
        delete: (WaterLog) -> Void
    ) -> MergeResult {
        let legacyMap = Dictionary(uniqueKeysWithValues: knownDeletedIDs.map { ($0, Date.distantPast) })
        return merge(
            payload: payload,
            into: existingLogs,
            knownDeletedTimestamps: legacyMap,
            currentGoalMl: currentGoalMl,
            currentGoalUpdatedAt: currentGoalUpdatedAt,
            insert: insert,
            update: update,
            delete: delete
        )
    }

    /// Timestamp-aware merge handling simultaneous Watch/iPhone edits and deletion tombstones deterministically.
    @discardableResult
    static func merge(
        payload: WatchSyncPayload,
        into existingLogs: [WaterLog],
        knownDeletedTimestamps: [UUID: Date],
        currentGoalMl: Double,
        currentGoalUpdatedAt: Date?,
        insert: (WaterLog) -> Void,
        update: ((WaterLog, WatchWaterLogDTO) -> Void)? = nil,
        delete: (WaterLog) -> Void
    ) -> MergeResult {
        var resolvedTombstones = knownDeletedTimestamps
        for deletedID in payload.deletedLogIDs {
            let incomingDeletedAt = payload.deletedLogTimestamps?[deletedID] ?? payload.sentAt
            if let existingDeletedAt = resolvedTombstones[deletedID] {
                resolvedTombstones[deletedID] = max(existingDeletedAt, incomingDeletedAt)
            } else {
                resolvedTombstones[deletedID] = incomingDeletedAt
            }
        }

        var affectedIDs = Set<UUID>()

        // 1. Apply deletions where tombstone is at least as recent as the local log's last mutation.
        var deletedCount = 0
        var survivingByID: [UUID: WaterLog] = [:]
        for log in existingLogs {
            if let tombstoneDate = resolvedTombstones[log.id] {
                let localVersionDate = log.updatedAt ?? log.timestamp
                // Un-timestamped legacy tombstones (distantPast) always delete unless log has explicit newer edit.
                if tombstoneDate == .distantPast || tombstoneDate >= localVersionDate {
                    delete(log)
                    deletedCount += 1
                    affectedIDs.insert(log.id)
                    continue
                }
            }
            survivingByID[log.id] = log
        }

        // 2. Insert new unique logs or apply newer remote edits.
        var insertedCount = 0
        var updatedCount = 0
        for dto in deduplicateDTOs(payload.logs) {
            guard dto.amountMl.isFinite,
                  dto.amountMl > 0,
                  dto.amountMl <= HydrationCalculator.maxSingleIntakeMl else {
                continue
            }

            if let tombstoneDate = resolvedTombstones[dto.id] {
                let dtoVersionDate = dto.updatedAt ?? dto.timestamp
                // Block stale upserts predating or matching deletion tombstone.
                if tombstoneDate == .distantPast || tombstoneDate >= dtoVersionDate {
                    continue
                }
                // Newer edit supersedes older tombstone.
                resolvedTombstones.removeValue(forKey: dto.id)
            }

            if let existing = survivingByID[dto.id] {
                if let incomingUpdatedAt = dto.updatedAt {
                    let shouldOverwrite: Bool
                    if let existingUpdatedAt = existing.updatedAt {
                        shouldOverwrite = incomingUpdatedAt > existingUpdatedAt
                    } else {
                        shouldOverwrite = true
                    }

                    if shouldOverwrite {
                        if let update {
                            update(existing, dto)
                        } else {
                            existing.timestamp = dto.timestamp
                            existing.amountMl = dto.amountMl
                            existing.containerType = dto.containerType
                            existing.updatedAt = incomingUpdatedAt
                            if let source = dto.source {
                                existing.source = source
                            }
                            existing.containerID = dto.containerID
                            existing.containerIconOverride = dto.containerIconOverride
                            existing.containerColorHex = dto.containerColorHex
                        }
                        updatedCount += 1
                        affectedIDs.insert(dto.id)
                    }
                }
                continue
            }

            let newLog = dto.toWaterLog()
            insert(newLog)
            survivingByID[dto.id] = newLog
            insertedCount += 1
            affectedIDs.insert(dto.id)
        }

        // 3. Resolve daily goal using latest-write-wins timestamp comparison.
        var resolvedGoalMl: Double?
        var resolvedGoalUpdatedAt: Date?
        if let incomingGoal = payload.dailyGoalMl, incomingGoal > 0 {
            let incomingDate = payload.dailyGoalUpdatedAt ?? payload.sentAt
            let shouldAccept: Bool
            if let currentGoalUpdatedAt {
                shouldAccept = incomingDate > currentGoalUpdatedAt
            } else {
                shouldAccept = abs(incomingGoal - currentGoalMl) > 0.001
            }
            if shouldAccept {
                resolvedGoalMl = incomingGoal
                resolvedGoalUpdatedAt = incomingDate
            }
        }

        return MergeResult(
            insertedCount: insertedCount,
            updatedCount: updatedCount,
            deletedCount: deletedCount,
            affectedLogIDs: affectedIDs,
            resolvedGoalMl: resolvedGoalMl,
            resolvedGoalUpdatedAt: resolvedGoalUpdatedAt,
            knownDeletedIDs: Set(resolvedTombstones.keys),
            resolvedTombstones: resolvedTombstones
        )
    }

    /// Builds a full-state snapshot payload for initial activation or reachability recovery.
    static func makeFullSnapshotPayload(
        logs: [WaterLog],
        deletedLogIDs: Set<UUID>,
        deletedLogTimestamps: [UUID: Date]? = nil,
        dailyGoalMl: Double,
        dailyGoalUpdatedAt: Date?,
        sentAt: Date = .now
    ) -> WatchSyncPayload {
        let sortedDeletedIDs = deletedLogIDs.sorted { $0.uuidString < $1.uuidString }
        let logDTOs = logs
            .filter { !deletedLogIDs.contains($0.id) }
            .map(WatchWaterLogDTO.init(from:))
        return WatchSyncPayload(
            logs: deduplicateDTOs(logDTOs),
            deletedLogIDs: sortedDeletedIDs,
            deletedLogTimestamps: deletedLogTimestamps,
            dailyGoalMl: dailyGoalMl > 0 ? dailyGoalMl : nil,
            dailyGoalUpdatedAt: dailyGoalUpdatedAt,
            sentAt: sentAt
        )
    }
}
