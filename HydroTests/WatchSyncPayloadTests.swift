import Testing
import Foundation
@testable import Hydro

@Suite("Watch Sync Payload, Merge & Localization Tests")
struct WatchSyncPayloadTests {
    private let spanish = Locale(identifier: "es")

    @Test("WatchSyncPayload encodes and decodes cleanly via WatchConnectivity dictionary")
    func payloadRoundTrip() throws {
        let logID = UUID()
        let deletedID = UUID()
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let goalUpdatedAt = Date(timeIntervalSince1970: 1_700_000_500)

        let payload = WatchSyncPayload(
            logs: [
                WatchWaterLogDTO(
                    id: logID,
                    timestamp: timestamp,
                    amountMl: 500,
                    containerType: "Bottle"
                )
            ],
            deletedLogIDs: [deletedID],
            dailyGoalMl: 2500,
            dailyGoalUpdatedAt: goalUpdatedAt,
            sentAt: timestamp
        )

        let dictionary = payload.toDictionary()
        let decoded = try #require(WatchSyncPayload.from(dictionary: dictionary))

        #expect(decoded.logs.count == 1)
        #expect(decoded.logs.first?.id == logID)
        #expect(decoded.logs.first?.amountMl == 500)
        #expect(decoded.logs.first?.containerType == "Bottle")
        #expect(decoded.deletedLogIDs == [deletedID])
        #expect(decoded.dailyGoalMl == 2500)
        #expect(decoded.dailyGoalUpdatedAt == goalUpdatedAt)
    }

    @Test("WatchSyncMerger deduplicates incoming logs by UUID against existing records and duplicates")
    func deduplicationByUUID() {
        let existingID = UUID()
        let newID = UUID()
        let existingLog = WaterLog(id: existingID, amountMl: 250, containerType: "Glass")

        let payload = WatchSyncPayload(
            logs: [
                WatchWaterLogDTO(id: existingID, timestamp: .now, amountMl: 250, containerType: "Glass"),
                WatchWaterLogDTO(id: newID, timestamp: .now, amountMl: 500, containerType: "Bottle"),
                WatchWaterLogDTO(id: newID, timestamp: .now, amountMl: 500, containerType: "Bottle")
            ]
        )

        var inserted: [WaterLog] = []
        var deleted: [WaterLog] = []

        let result = WatchSyncMerger.merge(
            payload: payload,
            into: [existingLog],
            knownDeletedIDs: [],
            currentGoalMl: 2000,
            currentGoalUpdatedAt: nil,
            insert: { inserted.append($0) },
            delete: { deleted.append($0) }
        )

        #expect(result.insertedCount == 1)
        #expect(result.deletedCount == 0)
        #expect(inserted.count == 1)
        #expect(inserted.first?.id == newID)
        #expect(deleted.isEmpty)
    }

    @Test("WatchSyncMerger applies deletion tombstones and prevents deleted IDs from re-inserting")
    func deletionTombstones() {
        let deletedID = UUID()
        let keptID = UUID()
        let logToDelete = WaterLog(id: deletedID, amountMl: 750, containerType: "Flask")
        let logToKeep = WaterLog(id: keptID, amountMl: 250, containerType: "Glass")

        // First payload deletes `deletedID`
        let deletePayload = WatchSyncPayload(deletedLogIDs: [deletedID])
        var deletedLogs: [WaterLog] = []

        let firstResult = WatchSyncMerger.merge(
            payload: deletePayload,
            into: [logToDelete, logToKeep],
            knownDeletedIDs: [],
            currentGoalMl: 2000,
            currentGoalUpdatedAt: nil,
            insert: { _ in },
            delete: { deletedLogs.append($0) }
        )

        #expect(firstResult.deletedCount == 1)
        #expect(deletedLogs.map(\.id) == [deletedID])
        #expect(firstResult.knownDeletedIDs.contains(deletedID))

        // Stale snapshot still containing `deletedID` must NOT re-insert it
        let stalePayload = WatchSyncPayload(
            logs: [
                WatchWaterLogDTO(id: deletedID, timestamp: .now, amountMl: 750, containerType: "Flask")
            ]
        )
        var reinserted: [WaterLog] = []
        let secondResult = WatchSyncMerger.merge(
            payload: stalePayload,
            into: [logToKeep],
            knownDeletedIDs: firstResult.knownDeletedIDs,
            currentGoalMl: 2000,
            currentGoalUpdatedAt: nil,
            insert: { reinserted.append($0) },
            delete: { _ in }
        )

        #expect(secondResult.insertedCount == 0)
        #expect(reinserted.isEmpty)
    }

    @Test("WatchSyncMerger resolves daily goal using latest timestamp")
    func goalSyncLatestWriteWins() {
        let olderDate = Date(timeIntervalSince1970: 1_700_000_000)
        let newerDate = Date(timeIntervalSince1970: 1_700_000_600)

        let olderPayload = WatchSyncPayload(dailyGoalMl: 1800, dailyGoalUpdatedAt: olderDate, sentAt: olderDate)
        let ignoredResult = WatchSyncMerger.merge(
            payload: olderPayload,
            into: [],
            knownDeletedIDs: [],
            currentGoalMl: 2200,
            currentGoalUpdatedAt: newerDate,
            insert: { _ in },
            delete: { _ in }
        )
        #expect(ignoredResult.resolvedGoalMl == nil)

        let newerPayload = WatchSyncPayload(dailyGoalMl: 2800, dailyGoalUpdatedAt: newerDate, sentAt: newerDate)
        let acceptedResult = WatchSyncMerger.merge(
            payload: newerPayload,
            into: [],
            knownDeletedIDs: [],
            currentGoalMl: 2000,
            currentGoalUpdatedAt: olderDate,
            insert: { _ in },
            delete: { _ in }
        )
        #expect(acceptedResult.resolvedGoalMl == 2800)
        #expect(acceptedResult.resolvedGoalUpdatedAt == newerDate)

        // When currentGoalUpdatedAt == nil and goal already matches, do NOT churn goal timestamp
        let identicalPayload = WatchSyncPayload(dailyGoalMl: 2000, dailyGoalUpdatedAt: olderDate, sentAt: olderDate)
        let unchangedResult = WatchSyncMerger.merge(
            payload: identicalPayload,
            into: [],
            knownDeletedIDs: [],
            currentGoalMl: 2000,
            currentGoalUpdatedAt: nil,
            insert: { _ in },
            delete: { _ in }
        )
        #expect(unchangedResult.resolvedGoalMl == nil)
    }

    @Test("WatchSyncMerger applies remote log edits with newer updatedAt and prunes tombstones deterministically")
    func remoteEditAndDeterministicTombstonePruning() {
        let logID = UUID()
        let olderEdit = Date(timeIntervalSince1970: 1_700_000_100)
        let newerEdit = Date(timeIntervalSince1970: 1_700_000_900)
        let localLog = WaterLog(
            id: logID,
            timestamp: olderEdit,
            amountMl: 250,
            containerType: "Glass",
            source: IntakeSource.iosQuickAdd.rawValue,
            updatedAt: olderEdit
        )

        let editPayload = WatchSyncPayload(
            logs: [
                WatchWaterLogDTO(
                    id: logID,
                    timestamp: newerEdit,
                    amountMl: 600,
                    containerType: "Bottle",
                    source: IntakeSource.watchEdit.rawValue,
                    updatedAt: newerEdit
                )
            ]
        )

        let mergeResult = WatchSyncMerger.merge(
            payload: editPayload,
            into: [localLog],
            knownDeletedIDs: [],
            currentGoalMl: 2000,
            currentGoalUpdatedAt: nil,
            insert: { _ in },
            delete: { _ in }
        )

        #expect(mergeResult.updatedCount == 1)
        #expect(mergeResult.insertedCount == 0)
        #expect(mergeResult.affectedLogIDs.contains(logID))
        #expect(localLog.amountMl == 600)
        #expect(localLog.containerType == "Bottle")
        #expect(localLog.updatedAt == newerEdit)

        let oldestID = UUID()
        let middleID = UUID()
        let newestID = UUID()
        let pruned = WatchSyncMerger.pruneTombstones([
            oldestID: Date(timeIntervalSince1970: 100),
            middleID: Date(timeIntervalSince1970: 200),
            newestID: Date(timeIntervalSince1970: 300)
        ], maxCount: 2)

        #expect(pruned.count == 2)
        #expect(pruned[oldestID] == nil)
        #expect(pruned[middleID] != nil)
        #expect(pruned[newestID] != nil)
    }

    @Test("Full snapshot payload omits deleted tombstoned logs")
    func fullSnapshotExcludesTombstones() {
        let keepID = UUID()
        let removedID = UUID()
        let logs = [
            WaterLog(id: keepID, amountMl: 500, containerType: "Bottle"),
            WaterLog(id: removedID, amountMl: 250, containerType: "Glass")
        ]

        let snapshot = WatchSyncMerger.makeFullSnapshotPayload(
            logs: logs,
            deletedLogIDs: [removedID],
            dailyGoalMl: 2500,
            dailyGoalUpdatedAt: .now
        )

        #expect(snapshot.logs.map(\.id) == [keepID])
        #expect(snapshot.deletedLogIDs == [removedID])
        #expect(snapshot.dailyGoalMl == 2500)
    }

    @Test("Watch & Sync UI strings translate to Spanish")
    func watchSpanishStrings() {
        #expect(L10n.string("iPhone Sync", locale: spanish) == "Sincronización con iPhone")
        #expect(L10n.string("Connected", locale: spanish) == "Conectado")
        #expect(L10n.string("Standby", locale: spanish) == "En espera")
        #expect(L10n.string("Companion App", locale: spanish) == "App en iPhone")
        #expect(L10n.string("Installed", locale: spanish) == "Instalada")
        #expect(L10n.string("Not Detected", locale: spanish) == "No detectada")
        #expect(L10n.string("Last Sync", locale: spanish) == "Última sincronización")
        #expect(L10n.string("Never", locale: spanish) == "Nunca")
        #expect(L10n.string("Sync Now", locale: spanish) == "Sincronizar ahora")
        #expect(L10n.string("Crown or tap to adjust", locale: spanish) == "Gira la corona o toca")
        #expect(L10n.string("Container", locale: spanish) == "Recipiente")
        #expect(L10n.string("Decrease by 50 ml", locale: spanish) == "Reducir 50 ml")
        #expect(L10n.string("Increase by 50 ml", locale: spanish) == "Aumentar 50 ml")
        #expect(L10n.string("Status", locale: spanish) == "Estado")
    }
}
