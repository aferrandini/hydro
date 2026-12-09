import Foundation

/// Operating mode for Hydro's local notification scheduler.
enum ReminderMode: String, Codable, CaseIterable, Sendable {
    case smart
    case manual

    var localizedTitle: String {
        localizedTitle(locale: nil)
    }

    func localizedTitle(locale: Locale?) -> String {
        switch self {
        case .smart:
            return L10n.string("Smart", locale: locale)
        case .manual:
            return L10n.string("Manual", locale: locale)
        }
    }
}

/// Persistent user configuration for smart and manual hydration reminders.
struct ReminderConfiguration: Codable, Equatable, Sendable {
    var isEnabled: Bool
    var mode: ReminderMode
    var startHour: Int
    var endHour: Int
    var activeWeekdays: Set<Int>
    var minimumIntervalMinutes: Int
    var maxDailyNotifications: Int
    var snoozeDurationMinutes: Int
    var snoozedUntil: Date?
    var pausedUntil: Date?

    static let `default` = ReminderConfiguration(
        isEnabled: false,
        mode: .smart,
        startHour: ReminderScheduler.defaultStartHour,
        endHour: ReminderScheduler.defaultEndHour,
        activeWeekdays: Set(1...7),
        minimumIntervalMinutes: 60,
        maxDailyNotifications: 6,
        snoozeDurationMinutes: 30,
        snoozedUntil: nil,
        pausedUntil: nil
    )

    init(
        isEnabled: Bool = false,
        mode: ReminderMode = .smart,
        startHour: Int = ReminderScheduler.defaultStartHour,
        endHour: Int = ReminderScheduler.defaultEndHour,
        activeWeekdays: Set<Int> = Set(1...7),
        minimumIntervalMinutes: Int = 60,
        maxDailyNotifications: Int = 6,
        snoozeDurationMinutes: Int = 30,
        snoozedUntil: Date? = nil,
        pausedUntil: Date? = nil
    ) {
        self.isEnabled = isEnabled
        self.mode = mode
        self.startHour = ReminderScheduler.clampHour(startHour)
        self.endHour = ReminderScheduler.clampHour(endHour)
        let validWeekdays = activeWeekdays.filter { (1...7).contains($0) }
        self.activeWeekdays = validWeekdays
        self.minimumIntervalMinutes = min(180, max(30, minimumIntervalMinutes))
        self.maxDailyNotifications = min(12, max(1, maxDailyNotifications))
        self.snoozeDurationMinutes = min(120, max(15, snoozeDurationMinutes))
        self.snoozedUntil = snoozedUntil
        self.pausedUntil = pausedUntil
    }
}

/// Persistence helper storing `ReminderConfiguration` and notification dispatch timestamps in `UserDefaults`.
enum ReminderPreferencesStore {
    static let enabledKey = "remindersEnabled"
    static let startHourKey = "reminderStartHour"
    static let endHourKey = "reminderEndHour"
    static let modeKey = "hydro.reminders.mode.v1"
    static let activeWeekdaysKey = "hydro.reminders.activeWeekdays.v1"
    static let minimumIntervalKey = "hydro.reminders.minimumIntervalMinutes.v1"
    static let maxDailyKey = "hydro.reminders.maxDailyNotifications.v1"
    static let snoozeDurationKey = "hydro.reminders.snoozeDurationMinutes.v1"
    static let snoozedUntilKey = "hydro.reminders.snoozedUntil.v1"
    static let pausedUntilKey = "hydro.reminders.pausedUntil.v1"
    static let dispatchHistoryKey = "hydro.reminders.dispatchHistory.v1"

    private static let maxStoredDispatches = 100

    static func load(from defaults: UserDefaults = .standard) -> ReminderConfiguration {
        let isEnabled = defaults.bool(forKey: enabledKey)
        let modeRaw = defaults.string(forKey: modeKey)
        let mode = modeRaw.flatMap(ReminderMode.init(rawValue:)) ?? .smart

        let startHour = defaults.object(forKey: startHourKey) != nil
            ? defaults.integer(forKey: startHourKey)
            : ReminderScheduler.defaultStartHour
        let endHour = defaults.object(forKey: endHourKey) != nil
            ? defaults.integer(forKey: endHourKey)
            : ReminderScheduler.defaultEndHour

        let weekdays: Set<Int>
        if let storedWeekdays = defaults.array(forKey: activeWeekdaysKey) as? [Int] {
            weekdays = Set(storedWeekdays.filter { (1...7).contains($0) })
        } else {
            weekdays = Set(1...7)
        }

        let minInterval = defaults.object(forKey: minimumIntervalKey) != nil
            ? defaults.integer(forKey: minimumIntervalKey)
            : 60
        let maxDaily = defaults.object(forKey: maxDailyKey) != nil
            ? defaults.integer(forKey: maxDailyKey)
            : 6
        let snoozeDuration = defaults.object(forKey: snoozeDurationKey) != nil
            ? defaults.integer(forKey: snoozeDurationKey)
            : 30

        let snoozedUntil = defaults.object(forKey: snoozedUntilKey) as? Date
        let pausedUntil = defaults.object(forKey: pausedUntilKey) as? Date

        return ReminderConfiguration(
            isEnabled: isEnabled,
            mode: mode,
            startHour: startHour,
            endHour: endHour,
            activeWeekdays: weekdays,
            minimumIntervalMinutes: minInterval,
            maxDailyNotifications: maxDaily,
            snoozeDurationMinutes: snoozeDuration,
            snoozedUntil: snoozedUntil,
            pausedUntil: pausedUntil
        )
    }

    static func save(_ config: ReminderConfiguration, to defaults: UserDefaults = .standard) {
        defaults.set(config.isEnabled, forKey: enabledKey)
        defaults.set(config.mode.rawValue, forKey: modeKey)
        defaults.set(ReminderScheduler.clampHour(config.startHour), forKey: startHourKey)
        defaults.set(ReminderScheduler.clampHour(config.endHour), forKey: endHourKey)
        defaults.set(Array(config.activeWeekdays).sorted(), forKey: activeWeekdaysKey)
        defaults.set(min(180, max(30, config.minimumIntervalMinutes)), forKey: minimumIntervalKey)
        defaults.set(min(12, max(1, config.maxDailyNotifications)), forKey: maxDailyKey)
        defaults.set(min(120, max(15, config.snoozeDurationMinutes)), forKey: snoozeDurationKey)

        if let snoozedUntil = config.snoozedUntil {
            defaults.set(snoozedUntil, forKey: snoozedUntilKey)
        } else {
            defaults.removeObject(forKey: snoozedUntilKey)
        }

        if let pausedUntil = config.pausedUntil {
            defaults.set(pausedUntil, forKey: pausedUntilKey)
        } else {
            defaults.removeObject(forKey: pausedUntilKey)
        }
    }

    static func loadDispatchHistory(from defaults: UserDefaults = .standard) -> [Date] {
        let timestamps = defaults.array(forKey: dispatchHistoryKey) as? [Double] ?? []
        return timestamps
            .map { Date(timeIntervalSince1970: $0) }
            .sorted()
    }

    static func recordDispatch(_ date: Date, to defaults: UserDefaults = .standard) {
        var history = loadDispatchHistory(from: defaults)
        history.append(date)
        let cutoff = date.addingTimeInterval(-7 * 86400)
        let trimmed = history
            .filter { $0 >= cutoff }
            .sorted()
            .suffix(maxStoredDispatches)
            .map(\.timeIntervalSince1970)
        defaults.set(Array(trimmed), forKey: dispatchHistoryKey)
    }

    static func dispatchesToday(
        referenceDate: Date = .now,
        calendar: Calendar = .current,
        from defaults: UserDefaults = .standard
    ) -> [Date] {
        loadDispatchHistory(from: defaults).filter {
            calendar.isDate($0, inSameDayAs: referenceDate)
        }
    }
}
