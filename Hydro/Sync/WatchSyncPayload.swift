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

/// Lightweight, platform-independent data transfer representation of a `CustomContainer`
/// synchronized authoritatively from iPhone (`Hydro`) to Apple Watch (`HydroWatch`).
struct WatchCustomContainerDTO: Codable, Equatable, Hashable, Sendable, Identifiable {
    let id: UUID
    var name: String
    var amountMl: Double
    var icon: String
    var colorHex: String
    var sortOrder: Int
    var isActive: Bool
    var presetKey: String?

    init(
        id: UUID,
        name: String,
        amountMl: Double,
        icon: String,
        colorHex: String,
        sortOrder: Int,
        isActive: Bool,
        presetKey: String? = nil
    ) {
        self.id = id
        self.name = name
        self.amountMl = amountMl
        self.icon = icon
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.isActive = isActive
        self.presetKey = presetKey
    }

    init(from container: CustomContainer) {
        self.id = container.id
        self.name = container.name
        self.amountMl = container.amountMl
        self.icon = container.icon
        self.colorHex = container.colorHex
        self.sortOrder = container.sortOrder
        self.isActive = container.isActive
        self.presetKey = container.presetKey
    }

    func toCustomContainer() -> CustomContainer {
        CustomContainer(
            id: id,
            name: name,
            amountMl: amountMl,
            icon: icon,
            colorHex: colorHex,
            sortOrder: sortOrder,
            isActive: isActive,
            presetKey: presetKey
        )
    }
}

/// Persisted offline sync operation queued when the peer device is unreachable.
enum PendingSyncOperation: Codable, Equatable, Sendable {
    case upsert(WatchWaterLogDTO)
    case delete(id: UUID, deletedAt: Date)
    case goalUpdate(goalMl: Double, updatedAt: Date)
    case containerCatalog(containers: [WatchCustomContainerDTO], updatedAt: Date)
    case preferredVolumeUnit(rawValue: String, updatedAt: Date)

    var targetLogID: UUID? {
        switch self {
        case .upsert(let dto):
            return dto.id
        case .delete(let id, _):
            return id
        case .goalUpdate, .containerCatalog, .preferredVolumeUnit:
            return nil
        }
    }

    var isGoalUpdate: Bool {
        if case .goalUpdate = self { return true }
        return false
    }

    var isContainerCatalog: Bool {
        if case .containerCatalog = self { return true }
        return false
    }

    var isPreferredVolumeUnit: Bool {
        if case .preferredVolumeUnit = self { return true }
        return false
    }
}

private enum WatchSyncDateCodec {
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var container = encoder.singleValueContainer()
            try container.encode(formatter.string(from: date))
        }
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)

            let fractionalFormatter = ISO8601DateFormatter()
            fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractionalFormatter.date(from: string) {
                return date
            }

            let standardFormatter = ISO8601DateFormatter()
            standardFormatter.formatOptions = [.withInternetDateTime]
            if let date = standardFormatter.date(from: string) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO8601 date string: \(string)"
            )
        }
        return decoder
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
        return (try? WatchSyncDateCodec.makeDecoder().decode([PendingSyncOperation].self, from: data)) ?? []
    }

    static func save(_ operations: [PendingSyncOperation], to defaults: UserDefaults) {
        if operations.isEmpty {
            defaults.removeObject(forKey: pendingOpsDefaultsKey)
            return
        }
        if let data = try? WatchSyncDateCodec.makeEncoder().encode(operations) {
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
    var containers: [WatchCustomContainerDTO]?
    var containersUpdatedAt: Date?
    var preferredVolumeUnit: String?
    var preferredVolumeUnitUpdatedAt: Date?
    var sentAt: Date

    init(
        logs: [WatchWaterLogDTO] = [],
        deletedLogIDs: [UUID] = [],
        deletedLogTimestamps: [UUID: Date]? = nil,
        dailyGoalMl: Double? = nil,
        dailyGoalUpdatedAt: Date? = nil,
        containers: [WatchCustomContainerDTO]? = nil,
        containersUpdatedAt: Date? = nil,
        preferredVolumeUnit: String? = nil,
        preferredVolumeUnitUpdatedAt: Date? = nil,
        sentAt: Date = .now
    ) {
        self.logs = logs
        self.deletedLogIDs = deletedLogIDs
        self.deletedLogTimestamps = deletedLogTimestamps
        self.dailyGoalMl = dailyGoalMl
        self.dailyGoalUpdatedAt = dailyGoalUpdatedAt
        self.containers = containers
        self.containersUpdatedAt = containersUpdatedAt
        self.preferredVolumeUnit = preferredVolumeUnit
        self.preferredVolumeUnitUpdatedAt = preferredVolumeUnitUpdatedAt
        self.sentAt = sentAt
    }

    /// Encodes the payload into a Property-List-compatible dictionary for `WatchConnectivity`.
    func toDictionary() -> [String: Any] {
        guard let data = try? WatchSyncDateCodec.makeEncoder().encode(self) else {
            return [:]
        }
        return [Self.messageDictionaryKey: data]
    }

    /// Decodes a `WatchSyncPayload` from a `WatchConnectivity` message or context dictionary.
    static func from(dictionary: [String: Any]) -> WatchSyncPayload? {
        guard let data = dictionary[messageDictionaryKey] as? Data else {
            return nil
        }
        return try? WatchSyncDateCodec.makeDecoder().decode(WatchSyncPayload.self, from: data)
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
        let resolvedPreferredVolumeUnit: String?
        let resolvedPreferredVolumeUnitUpdatedAt: Date?
        let knownDeletedIDs: Set<UUID>
        let resolvedTombstones: [UUID: Date]

        init(
            insertedCount: Int,
            updatedCount: Int,
            deletedCount: Int,
            affectedLogIDs: Set<UUID>,
            resolvedGoalMl: Double?,
            resolvedGoalUpdatedAt: Date?,
            resolvedPreferredVolumeUnit: String? = nil,
            resolvedPreferredVolumeUnitUpdatedAt: Date? = nil,
            knownDeletedIDs: Set<UUID>,
            resolvedTombstones: [UUID: Date]
        ) {
            self.insertedCount = insertedCount
            self.updatedCount = updatedCount
            self.deletedCount = deletedCount
            self.affectedLogIDs = affectedLogIDs
            self.resolvedGoalMl = resolvedGoalMl
            self.resolvedGoalUpdatedAt = resolvedGoalUpdatedAt
            self.resolvedPreferredVolumeUnit = resolvedPreferredVolumeUnit
            self.resolvedPreferredVolumeUnitUpdatedAt = resolvedPreferredVolumeUnitUpdatedAt
            self.knownDeletedIDs = knownDeletedIDs
            self.resolvedTombstones = resolvedTombstones
        }
    }

    struct ContainerMergeResult: Equatable, Sendable {
        let insertedCount: Int
        let updatedCount: Int
        let deletedCount: Int
        let resolvedContainersUpdatedAt: Date?

        var hasChanges: Bool {
            insertedCount > 0 || updatedCount > 0 || deletedCount > 0
        }
    }

    /// Appends a pending sync operation while coalescing/deduplicating prior operations for the same log UUID, goal update, or container catalog.
    static func coalescingPendingOperations(
        _ existing: [PendingSyncOperation],
        adding operation: PendingSyncOperation
    ) -> [PendingSyncOperation] {
        var filtered = existing
        if let targetID = operation.targetLogID {
            filtered.removeAll { $0.targetLogID == targetID }
        } else if operation.isGoalUpdate {
            filtered.removeAll { $0.isGoalUpdate }
        } else if operation.isContainerCatalog {
            filtered.removeAll { $0.isContainerCatalog }
        } else if operation.isPreferredVolumeUnit {
            filtered.removeAll { $0.isPreferredVolumeUnit }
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
        var latestContainers: (dtos: [WatchCustomContainerDTO], updatedAt: Date)?
        var latestVolumeUnit: (rawValue: String, updatedAt: Date)?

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
            case .containerCatalog(let containers, let updatedAt):
                if let current = latestContainers {
                    if updatedAt >= current.updatedAt {
                        latestContainers = (containers, updatedAt)
                    }
                } else {
                    latestContainers = (containers, updatedAt)
                }
            case .preferredVolumeUnit(let rawValue, let updatedAt):
                if let current = latestVolumeUnit {
                    if updatedAt >= current.updatedAt {
                        latestVolumeUnit = (rawValue, updatedAt)
                    }
                } else {
                    latestVolumeUnit = (rawValue, updatedAt)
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
            containers: latestContainers?.dtos,
            containersUpdatedAt: latestContainers?.updatedAt,
            preferredVolumeUnit: latestVolumeUnit?.rawValue,
            preferredVolumeUnitUpdatedAt: latestVolumeUnit?.updatedAt,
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
        currentPreferredVolumeUnit: String? = nil,
        currentPreferredVolumeUnitUpdatedAt: Date? = nil,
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
            currentPreferredVolumeUnit: currentPreferredVolumeUnit,
            currentPreferredVolumeUnitUpdatedAt: currentPreferredVolumeUnitUpdatedAt,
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
        currentPreferredVolumeUnit: String? = nil,
        currentPreferredVolumeUnitUpdatedAt: Date? = nil,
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

        // 4. Resolve preferred volume unit using latest-write-wins timestamp comparison.
        var resolvedUnit: String?
        var resolvedUnitUpdatedAt: Date?
        if let incomingUnit = payload.preferredVolumeUnit,
           VolumeUnitPreference(rawValue: incomingUnit) != nil {
            let incomingDate = payload.preferredVolumeUnitUpdatedAt ?? payload.sentAt
            let shouldAccept: Bool
            if let currentPreferredVolumeUnitUpdatedAt {
                shouldAccept = incomingDate > currentPreferredVolumeUnitUpdatedAt
            } else {
                shouldAccept = incomingUnit != (currentPreferredVolumeUnit ?? VolumeUnitPreference.automatic.rawValue)
            }
            if shouldAccept {
                resolvedUnit = incomingUnit
                resolvedUnitUpdatedAt = incomingDate
            }
        }

        return MergeResult(
            insertedCount: insertedCount,
            updatedCount: updatedCount,
            deletedCount: deletedCount,
            affectedLogIDs: affectedIDs,
            resolvedGoalMl: resolvedGoalMl,
            resolvedGoalUpdatedAt: resolvedGoalUpdatedAt,
            resolvedPreferredVolumeUnit: resolvedUnit,
            resolvedPreferredVolumeUnitUpdatedAt: resolvedUnitUpdatedAt,
            knownDeletedIDs: Set(resolvedTombstones.keys),
            resolvedTombstones: resolvedTombstones
        )
    }

    /// Merges an authoritative iPhone `CustomContainer` catalog snapshot into local Watch containers.
    /// Matches by `id` first, then case-insensitive non-empty `presetKey`, preserving historical `WaterLog` rows untouched.
    @discardableResult
    static func mergeContainers(
        payload: WatchSyncPayload,
        into existingContainers: [CustomContainer],
        lastAppliedCatalogUpdatedAt: Date?,
        insert: (CustomContainer) -> Void,
        delete: (CustomContainer) -> Void
    ) -> ContainerMergeResult {
        guard let incomingRaw = payload.containers else {
            return ContainerMergeResult(
                insertedCount: 0,
                updatedCount: 0,
                deletedCount: 0,
                resolvedContainersUpdatedAt: nil
            )
        }

        let incomingUpdatedAt = payload.containersUpdatedAt ?? payload.sentAt
        if let lastAppliedCatalogUpdatedAt, incomingUpdatedAt <= lastAppliedCatalogUpdatedAt {
            return ContainerMergeResult(
                insertedCount: 0,
                updatedCount: 0,
                deletedCount: 0,
                resolvedContainersUpdatedAt: nil
            )
        }

        var validIncoming: [WatchCustomContainerDTO] = []
        var seenIDs = Set<UUID>()
        for dto in incomingRaw {
            let trimmedName = dto.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty,
                  dto.amountMl.isFinite,
                  dto.amountMl > 0,
                  dto.amountMl <= HydrationCalculator.maxSingleIntakeMl,
                  !seenIDs.contains(dto.id) else {
                continue
            }
            seenIDs.insert(dto.id)
            validIncoming.append(dto)
        }

        var unmatchedExisting = existingContainers
        var matchedPairs: [(existing: CustomContainer, dto: WatchCustomContainerDTO)] = []
        var unmatchedDTOs: [WatchCustomContainerDTO] = []

        // Pass 1: exact UUID match.
        for dto in validIncoming {
            if let index = unmatchedExisting.firstIndex(where: { $0.id == dto.id }) {
                let existing = unmatchedExisting.remove(at: index)
                matchedPairs.append((existing, dto))
            } else {
                unmatchedDTOs.append(dto)
            }
        }

        // Pass 2: built-in presetKey match (case-insensitive) for seeded defaults with differing UUIDs.
        var toInsert: [WatchCustomContainerDTO] = []
        for dto in unmatchedDTOs {
            if let incomingPresetKey = dto.presetKey, !incomingPresetKey.isEmpty,
               let index = unmatchedExisting.firstIndex(where: { existing in
                   guard let existingPresetKey = existing.presetKey, !existingPresetKey.isEmpty else {
                       return false
                   }
                   return existingPresetKey.caseInsensitiveCompare(incomingPresetKey) == .orderedSame
               }) {
                let existing = unmatchedExisting.remove(at: index)
                matchedPairs.append((existing, dto))
            } else {
                toInsert.append(dto)
            }
        }

        var updatedCount = 0
        for (existing, dto) in matchedPairs {
            let changed =
                existing.id != dto.id ||
                existing.name != dto.name ||
                abs(existing.amountMl - dto.amountMl) > 0.001 ||
                existing.icon != dto.icon ||
                existing.colorHex != dto.colorHex ||
                existing.sortOrder != dto.sortOrder ||
                existing.isActive != dto.isActive ||
                existing.presetKey != dto.presetKey

            if changed {
                existing.id = dto.id
                existing.name = dto.name
                existing.amountMl = dto.amountMl
                existing.icon = dto.icon
                existing.colorHex = dto.colorHex
                existing.sortOrder = dto.sortOrder
                existing.isActive = dto.isActive
                existing.presetKey = dto.presetKey
                updatedCount += 1
            }
        }

        var insertedCount = 0
        for dto in toInsert {
            insert(dto.toCustomContainer())
            insertedCount += 1
        }

        var deletedCount = 0
        for removed in unmatchedExisting {
            delete(removed)
            deletedCount += 1
        }

        return ContainerMergeResult(
            insertedCount: insertedCount,
            updatedCount: updatedCount,
            deletedCount: deletedCount,
            resolvedContainersUpdatedAt: incomingUpdatedAt
        )
    }

    /// Builds a full-state snapshot payload for initial activation or reachability recovery.
    static func makeFullSnapshotPayload(
        logs: [WaterLog],
        deletedLogIDs: Set<UUID>,
        deletedLogTimestamps: [UUID: Date]? = nil,
        dailyGoalMl: Double,
        dailyGoalUpdatedAt: Date?,
        containers: [CustomContainer]? = nil,
        containersUpdatedAt: Date? = nil,
        preferredVolumeUnit: String? = nil,
        preferredVolumeUnitUpdatedAt: Date? = nil,
        sentAt: Date = .now
    ) -> WatchSyncPayload {
        let sortedDeletedIDs = deletedLogIDs.sorted { $0.uuidString < $1.uuidString }
        let logDTOs = logs
            .filter { !deletedLogIDs.contains($0.id) }
            .map(WatchWaterLogDTO.init(from:))
        let containerDTOs = containers?
            .sorted { $0.sortOrder < $1.sortOrder }
            .map(WatchCustomContainerDTO.init(from:))
        return WatchSyncPayload(
            logs: deduplicateDTOs(logDTOs),
            deletedLogIDs: sortedDeletedIDs,
            deletedLogTimestamps: deletedLogTimestamps,
            dailyGoalMl: dailyGoalMl > 0 ? dailyGoalMl : nil,
            dailyGoalUpdatedAt: dailyGoalUpdatedAt,
            containers: containerDTOs,
            containersUpdatedAt: containerDTOs != nil ? (containersUpdatedAt ?? sentAt) : nil,
            preferredVolumeUnit: preferredVolumeUnit,
            preferredVolumeUnitUpdatedAt: preferredVolumeUnitUpdatedAt,
            sentAt: sentAt
        )
    }
}
