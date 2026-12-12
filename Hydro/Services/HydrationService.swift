@preconcurrency import Foundation
import SwiftData

/// Central `@MainActor` service coordinating all SwiftData hydration writes, validation,
/// safe single-entry undo, custom container CRUD, widget snapshots, and Watch sync.
@MainActor
final class HydrationService: ObservableObject {
    nonisolated static let didMutateLogsNotification = Notification.Name("hydro.hydrationService.didMutateLogs")

    @Published private(set) var canUndoLastLog: Bool = false
    @Published private(set) var lastAddedAmountMl: Double?
    @Published private(set) var lastAddedContainerName: String?

    private struct UndoToken: Equatable {
        let logID: UUID
        let snapshotTimestamp: Date
        let snapshotAmountMl: Double
        let snapshotContainerType: String
        let snapshotSource: String
        let snapshotUpdatedAt: Date?
    }

    private let modelContext: ModelContext
    #if !HYDRO_WIDGET_EXTENSION
    private let watchSyncManager: WatchSyncManager?
    #endif
    private let defaults: UserDefaults
    private let widgetDefaults: UserDefaults?
    private let widgetReloadHandler: ((_ force: Bool) -> Void)
    private var lastUndoToken: UndoToken?
    nonisolated(unsafe) private var syncObserver: NSObjectProtocol?

    #if HYDRO_WIDGET_EXTENSION
    convenience init(modelContext: ModelContext) {
        self.init(
            modelContext: modelContext,
            defaults: HydroWidgetStore.sharedDefaults(),
            widgetDefaults: HydroWidgetStore.sharedDefaults()
        )
    }

    init(
        modelContext: ModelContext,
        defaults: UserDefaults = HydroWidgetStore.sharedDefaults(),
        widgetDefaults: UserDefaults? = nil,
        reloadWidgetsHandler: (() -> Void)? = nil
    ) {
        self.modelContext = modelContext
        self.defaults = defaults
        self.widgetDefaults = widgetDefaults ?? HydroWidgetStore.sharedDefaults()
        if let reloadWidgetsHandler {
            self.widgetReloadHandler = { _ in reloadWidgetsHandler() }
        } else {
            self.widgetReloadHandler = { force in
                HydroWidgetStore.reloadWidgets(force: force)
            }
        }
        self.syncObserver = nil
    }
    #else
    convenience init(modelContext: ModelContext) {
        #if os(iOS) || os(watchOS)
        self.init(
            modelContext: modelContext,
            watchSyncManager: .shared,
            defaults: HydroWidgetStore.sharedDefaults()
        )
        #else
        self.init(modelContext: modelContext, watchSyncManager: .shared)
        #endif
    }

    init(
        modelContext: ModelContext,
        watchSyncManager: WatchSyncManager?,
        defaults: UserDefaults = .standard,
        widgetDefaults: UserDefaults? = nil,
        reloadWidgetsHandler: (() -> Void)? = nil
    ) {
        self.modelContext = modelContext
        self.watchSyncManager = watchSyncManager
        self.defaults = defaults
        #if os(iOS) || os(watchOS)
        self.widgetDefaults = widgetDefaults ?? HydroWidgetStore.sharedDefaults()
        if let reloadWidgetsHandler {
            self.widgetReloadHandler = { _ in reloadWidgetsHandler() }
        } else {
            self.widgetReloadHandler = { force in
                HydroWidgetStore.reloadWidgets(force: force)
            }
        }
        #else
        self.widgetDefaults = widgetDefaults
        self.widgetReloadHandler = { _ in reloadWidgetsHandler?() }
        #endif

        self.syncObserver = NotificationCenter.default.addObserver(
            forName: WatchSyncManager.didApplyRemoteChangesNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let affectedIDs = notification.userInfo?[WatchSyncManager.affectedLogIDsUserInfoKey] as? Set<UUID> ?? []
            Task { @MainActor [weak self] in
                guard let self, let token = self.lastUndoToken else { return }
                if affectedIDs.contains(token.logID) {
                    self.invalidateUndoToken()
                }
            }
        }
    }
    #endif

    deinit {
        if let syncObserver {
            NotificationCenter.default.removeObserver(syncObserver)
        }
    }

    // MARK: - Water Log CRUD & Undo

    /// Validates, inserts, persists, snapshots, and syncs a new `WaterLog`.
    @discardableResult
    func addLog(
        id: UUID = UUID(),
        amountMl: Double,
        containerType: String,
        timestamp: Date = .now,
        source: IntakeSource = .iosQuickAdd,
        container: CustomContainer? = nil
    ) throws -> WaterLog {
        try HydrationCalculator.validateAmount(amountMl)

        let existingDescriptor = FetchDescriptor<WaterLog>(
            predicate: #Predicate<WaterLog> { $0.id == id }
        )
        if let existing = try? modelContext.fetch(existingDescriptor), !existing.isEmpty {
            throw HydrationValidationError.duplicateLogID(id)
        }

        let resolvedType = container?.persistenceKey ?? containerType
        let log = WaterLog(
            id: id,
            timestamp: timestamp,
            amountMl: amountMl,
            containerType: resolvedType,
            source: source.rawValue,
            updatedAt: nil,
            containerID: container?.id,
            containerIconOverride: container?.icon,
            containerColorHex: container?.colorHex
        )

        modelContext.insert(log)
        try modelContext.save()

        recordUndoToken(for: log, displayName: container?.localizedName ?? log.localizedContainerName)
        refreshWidgetSnapshot()
        #if !HYDRO_WIDGET_EXTENSION
        watchSyncManager?.syncAddedLog(log)
        #endif
        NotificationCenter.default.post(name: Self.didMutateLogsNotification, object: self)
        return log
    }

    /// Validates and updates an existing `WaterLog`, invalidating any matching undo token.
    func updateLog(
        _ log: WaterLog,
        amountMl: Double,
        timestamp: Date,
        containerType: String,
        source: IntakeSource = .iosEdit,
        container: CustomContainer? = nil
    ) throws {
        try HydrationCalculator.validateAmount(amountMl)

        if lastUndoToken?.logID == log.id {
            invalidateUndoToken()
        }

        log.amountMl = amountMl
        log.timestamp = timestamp
        log.containerType = container?.persistenceKey ?? containerType
        log.source = source.rawValue
        log.updatedAt = .now
        if let container {
            log.containerID = container.id
            log.containerIconOverride = container.icon
            log.containerColorHex = container.colorHex
        }

        try modelContext.save()
        refreshWidgetSnapshot()
        #if !HYDRO_WIDGET_EXTENSION
        watchSyncManager?.syncUpdatedLog(log)
        #endif
        NotificationCenter.default.post(name: Self.didMutateLogsNotification, object: self)
    }

    /// Deletes a single `WaterLog` entry and updates widget & Watch sync state.
    func deleteLog(_ log: WaterLog) throws {
        let deletedID = log.id
        if lastUndoToken?.logID == deletedID {
            invalidateUndoToken()
        }

        modelContext.delete(log)
        try modelContext.save()

        refreshWidgetSnapshot()
        #if !HYDRO_WIDGET_EXTENSION
        watchSyncManager?.syncDeletedLog(id: deletedID)
        #endif
        NotificationCenter.default.post(name: Self.didMutateLogsNotification, object: self)
    }

    /// Deletes multiple `WaterLog` entries in a batch.
    func deleteLogs(_ logs: [WaterLog]) throws {
        guard !logs.isEmpty else { return }
        let deletedIDs = logs.map(\.id)
        if let tokenID = lastUndoToken?.logID, deletedIDs.contains(tokenID) {
            invalidateUndoToken()
        }

        for log in logs {
            modelContext.delete(log)
        }
        try modelContext.save()

        refreshWidgetSnapshot()
        #if !HYDRO_WIDGET_EXTENSION
        watchSyncManager?.syncClearedLogs(ids: deletedIDs)
        #endif
        NotificationCenter.default.post(name: Self.didMutateLogsNotification, object: self)
    }

    /// Deletes all persisted `WaterLog` entries and broadcasts tombstones.
    func clearAllLogs() throws {
        let allLogs = try modelContext.fetch(FetchDescriptor<WaterLog>())
        let deletedIDs = allLogs.map(\.id)
        invalidateUndoToken()

        for log in allLogs {
            modelContext.delete(log)
        }
        try modelContext.save()

        refreshWidgetSnapshot()
        #if !HYDRO_WIDGET_EXTENSION
        watchSyncManager?.syncClearedLogs(ids: deletedIDs)
        #endif
        NotificationCenter.default.post(name: Self.didMutateLogsNotification, object: self)
    }

    /// Reverts the last added `WaterLog` ONLY if it has not been modified or deleted since insertion.
    @discardableResult
    func undoLastLog() throws -> Bool {
        guard let token = lastUndoToken else {
            return false
        }

        let targetID = token.logID
        let descriptor = FetchDescriptor<WaterLog>(
            predicate: #Predicate<WaterLog> { $0.id == targetID }
        )
        guard let log = try modelContext.fetch(descriptor).first else {
            invalidateUndoToken()
            return false
        }

        // Strict guard: refuse to undo if any field changed (edited, synced, or mutated directly).
        let isUntouched =
            log.amountMl == token.snapshotAmountMl &&
            log.timestamp == token.snapshotTimestamp &&
            log.containerType == token.snapshotContainerType &&
            log.source == token.snapshotSource &&
            log.updatedAt == token.snapshotUpdatedAt

        guard isUntouched else {
            invalidateUndoToken()
            return false
        }

        invalidateUndoToken()
        modelContext.delete(log)
        try modelContext.save()

        refreshWidgetSnapshot()
        #if !HYDRO_WIDGET_EXTENSION
        watchSyncManager?.syncDeletedLog(id: targetID)
        #endif
        NotificationCenter.default.post(name: Self.didMutateLogsNotification, object: self)
        return true
    }

    /// Dismisses the current undo banner without deleting the log.
    func dismissUndo() {
        invalidateUndoToken()
    }

    // MARK: - Queries & Widget Refresh

    /// Fetches all logs falling within the calendar day of `date`, ordered newest first.
    func logs(on date: Date, calendar: Calendar = .current) -> [WaterLog] {
        let dayStart = calendar.startOfDay(for: date)
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return []
        }
        return logs(from: dayStart, to: nextDay)
    }

    /// Fetches logs in `[startDate, endDate)` ordered newest first.
    func logs(from startDate: Date, to endDate: Date) -> [WaterLog] {
        let descriptor = FetchDescriptor<WaterLog>(
            predicate: #Predicate<WaterLog> { $0.timestamp >= startDate && $0.timestamp < endDate },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    /// Total intake logged on today's calendar day.
    func todayTotal(calendar: Calendar = .current) -> Double {
        dailyTotal(for: .now, calendar: calendar)
    }

    /// Total intake logged on `date`'s calendar day.
    func dailyTotal(for date: Date, calendar: Calendar = .current) -> Double {
        let dayLogs = logs(on: date, calendar: calendar)
        return HydrationCalculator.totalIntake(in: dayLogs, on: date, calendar: calendar)
    }

    /// Builds an enriched `HydroWidgetSnapshot` from today's persisted SwiftData logs and `HydrationPaceEngine`.
    func buildWidgetSnapshot(
        dailyGoalMl: Double? = nil,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> HydroWidgetSnapshot {
        let effectiveGoal = dailyGoalMl ?? HydroWidgetStore.effectiveDailyGoalMl(userDefaults: defaults)
        let activeHours = HydroWidgetStore.effectiveActiveHours(userDefaults: defaults)
        let todayLogs = logs(on: referenceDate, calendar: calendar)
        let totalToday = HydrationCalculator.totalIntake(in: todayLogs, on: referenceDate, calendar: calendar)

        let recentSummaries = Array(todayLogs.prefix(3)).map { log in
            WidgetLogSummary(
                id: log.id,
                amountMl: log.amountMl,
                containerName: log.localizedContainerName,
                containerIcon: log.containerIcon,
                timestamp: log.timestamp
            )
        }

        let todaySamples = todayLogs.map(HydrationLogSample.init(from:))
        let pace = HydrationPaceEngine.evaluate(
            logs: todaySamples,
            dailyGoalMl: effectiveGoal,
            startHour: activeHours.startHour,
            endHour: activeHours.endHour,
            now: referenceDate,
            calendar: calendar
        )

        return HydroWidgetSnapshot(
            todayTotalMl: totalToday,
            dailyGoalMl: effectiveGoal,
            updatedAt: referenceDate,
            lastLog: recentSummaries.first,
            recentLogs: recentSummaries,
            paceStatus: pace.status,
            expectedMl: pace.expectedMl,
            deltaMl: pace.deltaMl
        )
    }

    /// Recomputes today's intake, pace insight, and recent logs, saving and reloading the shared WidgetKit snapshot.
    func refreshWidgetSnapshot(dailyGoalMl: Double? = nil, forceReload: Bool = true) {
        guard let widgetDefaults else { return }
        let snapshot = buildWidgetSnapshot(dailyGoalMl: dailyGoalMl, referenceDate: .now)
        HydroWidgetStore.saveSnapshot(
            todayTotalMl: snapshot.todayTotalMl,
            dailyGoalMl: snapshot.dailyGoalMl,
            date: snapshot.updatedAt,
            lastLog: snapshot.lastLog,
            recentLogs: snapshot.recentLogs,
            paceStatus: snapshot.paceStatus,
            expectedMl: snapshot.expectedMl,
            deltaMl: snapshot.deltaMl,
            userDefaults: widgetDefaults
        )
        widgetReloadHandler(forceReload)
    }

    // MARK: - Custom Container CRUD

    /// Fetches persisted `CustomContainer` items ordered by `sortOrder`.
    func fetchContainers(activeOnly: Bool = false) -> [CustomContainer] {
        let descriptor = FetchDescriptor<CustomContainer>(
            sortBy: [SortDescriptor(\.sortOrder, order: .forward)]
        )
        let all = (try? modelContext.fetch(descriptor)) ?? []
        return activeOnly ? all.filter(\.isActive) : all
    }

    /// Idempotently seeds the 4 built-in containers (Vaso, Botella, Termo, Taza) when none exist.
    @discardableResult
    func seedDefaultContainersIfNeeded() -> [CustomContainer] {
        let existing = fetchContainers(activeOnly: false)
        if !existing.isEmpty {
            return existing
        }
        #if os(watchOS) && !HYDRO_WIDGET_EXTENSION
        if defaults.object(forKey: WatchSyncManager.containersUpdatedAtDefaultsKey) != nil {
            return []
        }
        #endif

        var seeded: [CustomContainer] = []
        for def in CustomContainer.defaultSeedDefinitions() {
            let container = CustomContainer(
                name: def.name,
                amountMl: def.amountMl,
                icon: def.icon,
                colorHex: def.colorHex,
                sortOrder: def.sortOrder,
                isActive: true,
                presetKey: def.presetKey
            )
            modelContext.insert(container)
            seeded.append(container)
        }
        try? modelContext.save()
        return seeded
    }

    /// Creates a new custom container at the end of the sort order.
    @discardableResult
    func createContainer(
        name: String,
        amountMl: Double,
        icon: String,
        colorHex: String,
        isActive: Bool = true
    ) throws -> CustomContainer {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw HydrationValidationError.emptyContainerName
        }
        try HydrationCalculator.validateAmount(amountMl)

        let existing = fetchContainers(activeOnly: false)
        let nextOrder = (existing.map(\.sortOrder).max() ?? -1) + 1

        let container = CustomContainer(
            name: trimmedName,
            amountMl: amountMl,
            icon: icon,
            colorHex: colorHex,
            sortOrder: nextOrder,
            isActive: isActive,
            presetKey: nil
        )
        modelContext.insert(container)
        try modelContext.save()
        syncContainerCatalogIfAuthoritative()
        return container
    }

    /// Updates an existing container's properties.
    func updateContainer(
        _ container: CustomContainer,
        name: String,
        amountMl: Double,
        icon: String,
        colorHex: String,
        isActive: Bool
    ) throws {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw HydrationValidationError.emptyContainerName
        }
        try HydrationCalculator.validateAmount(amountMl)

        // If user renames a built-in seeded preset, switch display from preset localization to their custom name.
        if let presetKey = container.presetKey,
           let preset = ContainerPreset.allCases.first(where: { $0.rawValue == presetKey }),
           trimmedName != preset.localizedName && trimmedName != preset.rawValue {
            container.presetKey = nil
        }

        container.name = trimmedName
        container.amountMl = amountMl
        container.icon = icon
        container.colorHex = colorHex
        container.isActive = isActive
        try modelContext.save()
        syncContainerCatalogIfAuthoritative()
    }

    /// Deletes a custom container and normalizes remaining `sortOrder` values.
    func deleteContainer(_ container: CustomContainer) throws {
        modelContext.delete(container)
        try modelContext.save()

        let remaining = fetchContainers(activeOnly: false)
        for (index, item) in remaining.enumerated() where item.sortOrder != index {
            item.sortOrder = index
        }
        try modelContext.save()
        syncContainerCatalogIfAuthoritative()
    }

    /// Toggles whether a container appears in quick-add surfaces.
    func setContainerActive(_ container: CustomContainer, isActive: Bool) throws {
        container.isActive = isActive
        try modelContext.save()
        syncContainerCatalogIfAuthoritative()
    }

    /// Persists a new display ordering for containers.
    func reorderContainers(_ containers: [CustomContainer]) throws {
        for (index, container) in containers.enumerated() {
            container.sortOrder = index
        }
        try modelContext.save()
        syncContainerCatalogIfAuthoritative()
    }

    private func syncContainerCatalogIfAuthoritative() {
        #if !os(watchOS) && !HYDRO_WIDGET_EXTENSION
        watchSyncManager?.syncContainers(fetchContainers(activeOnly: false))
        #endif
    }

    // MARK: - Undo Token Helpers

    private func recordUndoToken(for log: WaterLog, displayName: String) {
        lastUndoToken = UndoToken(
            logID: log.id,
            snapshotTimestamp: log.timestamp,
            snapshotAmountMl: log.amountMl,
            snapshotContainerType: log.containerType,
            snapshotSource: log.source,
            snapshotUpdatedAt: log.updatedAt
        )
        canUndoLastLog = true
        lastAddedAmountMl = log.amountMl
        lastAddedContainerName = displayName
    }

    private func invalidateUndoToken() {
        lastUndoToken = nil
        canUndoLastLog = false
        lastAddedAmountMl = nil
        lastAddedContainerName = nil
    }
}
