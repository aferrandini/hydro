import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Lightweight summary of a recent hydration log shared with WidgetKit surfaces.
struct WidgetLogSummary: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let amountMl: Double
    let containerName: String
    let containerIcon: String
    let timestamp: Date
}

/// Snapshot of daily hydration progress shared between the main Hydro app, WidgetKit extension, and App Intents.
struct HydroWidgetSnapshot: Codable, Equatable, Sendable {
    let todayTotalMl: Double
    let dailyGoalMl: Double
    let updatedAt: Date
    let lastLog: WidgetLogSummary?
    let recentLogs: [WidgetLogSummary]
    let paceStatus: PaceStatus?
    let expectedMl: Double?
    let deltaMl: Double?

    static let empty = HydroWidgetSnapshot(
        todayTotalMl: 0,
        dailyGoalMl: 2000,
        updatedAt: .now
    )

    init(
        todayTotalMl: Double,
        dailyGoalMl: Double,
        updatedAt: Date = .now,
        lastLog: WidgetLogSummary? = nil,
        recentLogs: [WidgetLogSummary] = [],
        paceStatus: PaceStatus? = nil,
        expectedMl: Double? = nil,
        deltaMl: Double? = nil
    ) {
        self.todayTotalMl = todayTotalMl
        self.dailyGoalMl = dailyGoalMl
        self.updatedAt = updatedAt
        self.lastLog = lastLog ?? recentLogs.first
        self.recentLogs = recentLogs
        self.paceStatus = paceStatus
        self.expectedMl = expectedMl
        self.deltaMl = deltaMl
    }

    private enum CodingKeys: String, CodingKey {
        case todayTotalMl
        case dailyGoalMl
        case updatedAt
        case lastLog
        case recentLogs
        case paceStatus
        case expectedMl
        case deltaMl
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let todayTotalMl = try container.decode(Double.self, forKey: .todayTotalMl)
        let dailyGoalMl = try container.decode(Double.self, forKey: .dailyGoalMl)
        let updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        let recentLogs = try container.decodeIfPresent([WidgetLogSummary].self, forKey: .recentLogs) ?? []
        let lastLog = try container.decodeIfPresent(WidgetLogSummary.self, forKey: .lastLog) ?? recentLogs.first
        let paceStatus = try container.decodeIfPresent(PaceStatus.self, forKey: .paceStatus)
        let expectedMl = try container.decodeIfPresent(Double.self, forKey: .expectedMl)
        let deltaMl = try container.decodeIfPresent(Double.self, forKey: .deltaMl)

        self.init(
            todayTotalMl: todayTotalMl,
            dailyGoalMl: dailyGoalMl,
            updatedAt: updatedAt,
            lastLog: lastLog,
            recentLogs: recentLogs,
            paceStatus: paceStatus,
            expectedMl: expectedMl,
            deltaMl: deltaMl
        )
    }

    /// Returns the intake total for `referenceDate`, resetting to 0 when the snapshot belongs to a prior day.
    func effectiveTotalMl(referenceDate: Date = .now, calendar: Calendar = .current) -> Double {
        guard calendar.isDate(updatedAt, inSameDayAs: referenceDate) else {
            return 0.0
        }
        return max(0.0, todayTotalMl)
    }

    /// Returns recent logs belonging to `referenceDate`, clearing stale prior-day entries at midnight.
    func effectiveRecentLogs(referenceDate: Date = .now, calendar: Calendar = .current) -> [WidgetLogSummary] {
        guard calendar.isDate(updatedAt, inSameDayAs: referenceDate) else {
            return []
        }
        return recentLogs.filter { calendar.isDate($0.timestamp, inSameDayAs: referenceDate) }
    }

    /// Returns the latest log from `referenceDate`, or `nil` after midnight reset.
    func effectiveLastLog(referenceDate: Date = .now, calendar: Calendar = .current) -> WidgetLogSummary? {
        guard calendar.isDate(updatedAt, inSameDayAs: referenceDate) else {
            return nil
        }
        if let lastLog, calendar.isDate(lastLog.timestamp, inSameDayAs: referenceDate) {
            return lastLog
        }
        return effectiveRecentLogs(referenceDate: referenceDate, calendar: calendar).first
    }

    /// Progress fraction clamped to `0.0...1.0`.
    func progressFraction(referenceDate: Date = .now, calendar: Calendar = .current) -> Double {
        let total = effectiveTotalMl(referenceDate: referenceDate, calendar: calendar)
        return HydrationCalculator.clampedProgress(totalMl: total, goalMl: dailyGoalMl)
    }

    /// Whole-number completion percentage (can exceed 100 when surpassing the daily target).
    func percentage(referenceDate: Date = .now, calendar: Calendar = .current) -> Int {
        let total = effectiveTotalMl(referenceDate: referenceDate, calendar: calendar)
        return HydrationCalculator.percentage(totalMl: total, goalMl: dailyGoalMl)
    }

    /// Remaining milliliters until reaching `dailyGoalMl`, clamped to zero.
    func remainingMl(referenceDate: Date = .now, calendar: Calendar = .current) -> Double {
        let total = effectiveTotalMl(referenceDate: referenceDate, calendar: calendar)
        return HydrationCalculator.remainingMl(totalMl: total, goalMl: dailyGoalMl)
    }

    /// Whether the daily goal is met or exceeded on `referenceDate`.
    func isGoalReached(referenceDate: Date = .now, calendar: Calendar = .current) -> Bool {
        let total = effectiveTotalMl(referenceDate: referenceDate, calendar: calendar)
        return HydrationCalculator.isGoalMet(totalMl: total, goalMl: dailyGoalMl)
    }
}

/// Shared persistence bridge between `Hydro`, `HydroWidget`, and `AppIntents`.
enum HydroWidgetStore {
    static let appGroupID = "group.com.ferrandini.hydro.app"
    static let snapshotKey = "hydro.widget.snapshot.v1"
    static let widgetKind = "HydroProgressWidget"
    static let watchWidgetKind = "HydroWatchProgressWidget"

    static let dailyGoalKey = "dailyGoalMl"
    static let preferredVolumeUnitKey = "preferredVolumeUnit"
    static let startHourKey = "reminderStartHour"
    static let endHourKey = "reminderEndHour"
    static let adaptiveWorkoutEnabledKey = "hydro.adaptiveGoal.workoutEnabled.v1"
    static let adaptiveWeatherEnabledKey = "hydro.adaptiveGoal.weatherEnabled.v1"
    static let adaptiveAutoApplyKey = "hydro.adaptiveGoal.autoApply.v1"
    static let adaptiveAppliedMlKey = "hydro.adaptiveGoal.appliedMl.v1"
    static let adaptiveAppliedDateKey = "hydro.adaptiveGoal.appliedDate.v1"
    static let adaptiveDismissedDateKey = "hydro.adaptiveGoal.dismissedDate.v1"
    static let adaptiveWeatherCacheKey = "hydro.adaptiveGoal.weatherCache.v1"
    private static let migrationFlagKey = "hydro.sharedPreferences.migrated.v1"
    private static let lastReloadTimestampKey = "hydro.widget.lastReloadTimestamp.v1"

    static let sharedPreferenceKeys = [
        "dailyGoalMl",
        "preferredVolumeUnit",
        "reminderStartHour",
        "reminderEndHour",
        "smartInsightsEnabled",
        "remindersEnabled",
        "hydro.reminders.mode.v1",
        "hydro.reminders.activeWeekdays.v1",
        "hydro.reminders.minimumIntervalMinutes.v1",
        "hydro.reminders.maxDailyNotifications.v1",
        "hydro.reminders.snoozeDurationMinutes.v1",
        "hydro.reminders.snoozedUntil.v1",
        "hydro.reminders.pausedUntil.v1",
        "hydro.reminders.dispatchHistory.v1",
        "hydro.watchsync.deletedTimestamps.v2",
        "hydro.watchsync.goalUpdatedAt.v1",
        "hydro.watchsync.containersUpdatedAt.v1",
        "hydro.watchsync.preferredVolumeUnitUpdatedAt.v1",
        "hydro.watchsync.pendingOps.v1",
        "hydro.healthkit.enabled.v1",
        "hydro.healthkit.ledger.v1",
        "hydro.healthkit.lastSyncDate.v1",
        "hydro.adaptiveGoal.workoutEnabled.v1",
        "hydro.adaptiveGoal.weatherEnabled.v1",
        "hydro.adaptiveGoal.autoApply.v1",
        "hydro.adaptiveGoal.appliedMl.v1",
        "hydro.adaptiveGoal.appliedDate.v1",
        "hydro.adaptiveGoal.dismissedDate.v1",
        "hydro.icloud.syncEnabled.v1"
    ]

    static func sharedDefaults(suiteName: String = appGroupID) -> UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    /// Idempotent migration copying any missing user preferences from `.standard` into the App Group suite
    /// so the App, Widgets, and Siri Intents always share the exact same goal, schedule, and sync metadata
    /// without overwriting newer values already stored in `destinationDefaults`.
    static func migrateSharedPreferencesIfNeeded(
        from legacyDefaults: UserDefaults = .standard,
        to destinationDefaults: UserDefaults? = nil
    ) {
        let target = destinationDefaults ?? sharedDefaults()
        guard target !== legacyDefaults else { return }

        var copiedAny = false
        for key in sharedPreferenceKeys {
            if target.object(forKey: key) == nil,
               let legacyValue = legacyDefaults.object(forKey: key) {
                target.set(legacyValue, forKey: key)
                copiedAny = true
            }
        }
        if copiedAny || !target.bool(forKey: migrationFlagKey) {
            target.set(true, forKey: migrationFlagKey)
        }
    }

    /// Reads the unadjusted user-configured base daily goal from App Group defaults (falling back to `.standard` or 2000 ml).
    static func baseDailyGoalMl(userDefaults: UserDefaults? = nil) -> Double {
        let defaults = userDefaults ?? sharedDefaults()
        let stored = defaults.double(forKey: dailyGoalKey)
        if stored >= HydrationCalculator.minDailyGoalMl && stored <= HydrationCalculator.maxDailyGoalMl {
            return stored
        }
        let standardStored = UserDefaults.standard.double(forKey: dailyGoalKey)
        if standardStored >= HydrationCalculator.minDailyGoalMl && standardStored <= HydrationCalculator.maxDailyGoalMl {
            return standardStored
        }
        return 2000.0
    }

    /// Reads the effective daily goal for `referenceDate`, adding any active adaptive goal boost applied today
    /// while capping the result at `HydrationCalculator.maxDailyGoalMl` (`5,000 ml`).
    static func effectiveDailyGoalMl(
        userDefaults: UserDefaults? = nil,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> Double {
        let defaults = userDefaults ?? sharedDefaults()
        let baseGoal = baseDailyGoalMl(userDefaults: defaults)
        let appliedMl = defaults.double(forKey: adaptiveAppliedMlKey)
        guard appliedMl.isFinite,
              appliedMl > 0,
              let appliedDate = defaults.object(forKey: adaptiveAppliedDateKey) as? Date,
              calendar.isDate(appliedDate, inSameDayAs: referenceDate) else {
            return baseGoal
        }
        let cappedBoost = min(appliedMl, 1000.0)
        return min(
            HydrationCalculator.maxDailyGoalMl,
            max(HydrationCalculator.minDailyGoalMl, baseGoal + cappedBoost)
        )
    }

    /// Reads the user's volume unit preference from App Group defaults (falling back to `.standard` or `.automatic`).
    static func preferredVolumeUnit(userDefaults: UserDefaults? = nil) -> VolumeUnitPreference {
        let defaults = userDefaults ?? sharedDefaults()
        if let raw = defaults.string(forKey: preferredVolumeUnitKey),
           let preference = VolumeUnitPreference(rawValue: raw) {
            return preference
        }
        if let standardRaw = UserDefaults.standard.string(forKey: preferredVolumeUnitKey),
           let standardPreference = VolumeUnitPreference(rawValue: standardRaw) {
            return standardPreference
        }
        return .automatic
    }

    /// Persists the user's volume unit preference to shared App Group and `.standard` defaults and reloads widgets.
    static func setPreferredVolumeUnit(
        _ preference: VolumeUnitPreference,
        userDefaults: UserDefaults? = nil
    ) {
        let defaults = userDefaults ?? sharedDefaults()
        defaults.set(preference.rawValue, forKey: preferredVolumeUnitKey)
        if userDefaults == nil, defaults !== UserDefaults.standard {
            UserDefaults.standard.set(preference.rawValue, forKey: preferredVolumeUnitKey)
        }
        reloadWidgets(force: true, throttleDefaults: defaults)
    }

    /// Reads the active hydration window hours from App Group defaults.
    static func effectiveActiveHours(userDefaults: UserDefaults? = nil) -> (startHour: Int, endHour: Int) {
        let defaults = userDefaults ?? sharedDefaults()
        let start = defaults.object(forKey: startHourKey) != nil
            ? ReminderScheduler.clampHour(defaults.integer(forKey: startHourKey))
            : ReminderScheduler.defaultStartHour
        let end = defaults.object(forKey: endHourKey) != nil
            ? ReminderScheduler.clampHour(defaults.integer(forKey: endHourKey))
            : ReminderScheduler.defaultEndHour
        return (start, end)
    }

    static func saveSnapshot(
        todayTotalMl: Double,
        dailyGoalMl: Double,
        date: Date = .now,
        lastLog: WidgetLogSummary? = nil,
        recentLogs: [WidgetLogSummary] = [],
        paceStatus: PaceStatus? = nil,
        expectedMl: Double? = nil,
        deltaMl: Double? = nil,
        userDefaults: UserDefaults? = nil
    ) {
        let snapshot = HydroWidgetSnapshot(
            todayTotalMl: max(0.0, todayTotalMl),
            dailyGoalMl: max(1.0, dailyGoalMl),
            updatedAt: date,
            lastLog: lastLog ?? recentLogs.first,
            recentLogs: Array(recentLogs.prefix(3)),
            paceStatus: paceStatus,
            expectedMl: expectedMl,
            deltaMl: deltaMl
        )
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        let defaults = userDefaults ?? sharedDefaults()
        defaults.set(data, forKey: snapshotKey)
    }

    static func loadSnapshot(userDefaults: UserDefaults? = nil) -> HydroWidgetSnapshot {
        let defaults = userDefaults ?? sharedDefaults()
        guard let data = defaults.data(forKey: snapshotKey),
              let snapshot = try? JSONDecoder().decode(HydroWidgetSnapshot.self, from: data) else {
            return .empty
        }
        return snapshot
    }

    /// Reloads WidgetKit timelines cleanly while respecting WidgetKit refresh budget on passive calls.
    static func reloadWidgets(
        force: Bool = true,
        throttleDefaults: UserDefaults? = nil,
        minimumPassiveInterval: TimeInterval = 30
    ) {
        #if canImport(WidgetKit)
        let defaults = throttleDefaults ?? sharedDefaults()
        let now = Date.now.timeIntervalSince1970
        if !force {
            let last = defaults.double(forKey: lastReloadTimestampKey)
            if last > 0, (now - last) < minimumPassiveInterval {
                return
            }
        }
        defaults.set(now, forKey: lastReloadTimestampKey)
        #if os(watchOS)
        WidgetCenter.shared.reloadTimelines(ofKind: watchWidgetKind)
        #else
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
        #endif
        #endif
    }
}
