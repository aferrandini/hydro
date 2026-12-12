import Foundation

/// Identifies the origin surface or operation that created or last modified a `WaterLog`.
enum IntakeSource: String, Codable, CaseIterable, Sendable {
    case iosApp = "ios_app"
    case iosQuickAdd = "ios_quick_add"
    case iosCustom = "ios_custom"
    case iosEdit = "ios_edit"
    case watchQuickAdd = "watch_quick_add"
    case watchCustom = "watch_custom"
    case watchEdit = "watch_edit"
    case watchSync = "watch_sync"
    case watchWidget = "watch_widget"
    case widget = "widget"
    case siri = "siri_shortcut"
    case healthKitExternal = "healthkit_external"
    case notificationAction = "notification_action"
    case unknown = "unknown"

    var localizedLabel: String {
        localizedLabel(locale: nil)
    }

    func localizedLabel(locale: Locale?) -> String {
        switch self {
        case .iosApp:
            return L10n.string("iPhone", locale: locale)
        case .iosQuickAdd:
            return L10n.string("iPhone · Quick Add", locale: locale)
        case .iosCustom:
            return L10n.string("iPhone · Custom", locale: locale)
        case .iosEdit:
            return L10n.string("iPhone · Edited", locale: locale)
        case .watchQuickAdd:
            return L10n.string("Apple Watch · Quick Add", locale: locale)
        case .watchCustom:
            return L10n.string("Apple Watch · Custom", locale: locale)
        case .watchEdit:
            return L10n.string("Apple Watch · Edited", locale: locale)
        case .watchSync:
            return L10n.string("Synced", locale: locale)
        case .watchWidget:
            return L10n.string("Apple Watch · Widget", locale: locale)
        case .widget:
            return L10n.string("Widget", locale: locale)
        case .siri:
            return L10n.string("Siri", locale: locale)
        case .healthKitExternal:
            return L10n.string("Apple Health", locale: locale)
        case .notificationAction:
            return L10n.string("Notification", locale: locale)
        case .unknown:
            return L10n.string("Unknown", locale: locale)
        }
    }
}

/// Typed validation errors raised by `HydrationCalculator` and `HydrationService`.
enum HydrationValidationError: Error, Equatable, LocalizedError, Sendable {
    case nonFiniteAmount
    case amountTooSmall
    case amountTooLarge(maxMl: Double)
    case emptyContainerName
    case duplicateLogID(UUID)

    var errorDescription: String? {
        switch self {
        case .nonFiniteAmount:
            return L10n.string("Enter a valid water amount.")
        case .amountTooSmall:
            return L10n.string("Amount must be greater than 0 ml.")
        case .amountTooLarge(let maxMl):
            return L10n.string("Amount cannot exceed \(Int(maxMl)) ml.")
        case .emptyContainerName:
            return L10n.string("Container name cannot be empty.")
        case .duplicateLogID:
            return L10n.string("This hydration entry already exists.")
        }
    }
}

/// Pure, stateless domain calculations shared across iOS, watchOS, WidgetKit, and unit tests.
enum HydrationCalculator {
    static let minIntakeMl: Double = 1.0
    static let maxSingleIntakeMl: Double = 5000.0
    static let maxCustomSliderMl: Double = 3000.0
    static let minDailyGoalMl: Double = 500.0
    static let maxDailyGoalMl: Double = 5000.0

    struct DaySummary: Identifiable, Equatable, Sendable {
        var id: Date { date }
        let date: Date
        let totalMl: Double
        let isGoalMet: Bool
    }

    struct WeeklySummary: Equatable, Sendable {
        let days: [DaySummary]
        let averageMl: Double
        let daysGoalMetCount: Int
        let peakDay: DaySummary?
    }

    /// Validates an intake or container volume in milliliters (`finite`, `> 0`, `<= 5000`).
    static func validateAmount(_ amountMl: Double) throws {
        guard amountMl.isFinite else {
            throw HydrationValidationError.nonFiniteAmount
        }
        guard amountMl > 0 else {
            throw HydrationValidationError.amountTooSmall
        }
        guard amountMl <= maxSingleIntakeMl else {
            throw HydrationValidationError.amountTooLarge(maxMl: maxSingleIntakeMl)
        }
    }

    /// Computes total milliliters logged on `date` (defaults to today).
    static func totalIntake<S: Sequence>(
        in logs: S,
        on date: Date = .now,
        calendar: Calendar = .current
    ) -> Double where S.Element == WaterLog {
        logs.reduce(0.0) { total, log in
            calendar.isDate(log.timestamp, inSameDayAs: date) ? total + log.amountMl : total
        }
    }

    /// Unclamped progress ratio (`totalMl / goalMl`).
    static func progress(totalMl: Double, goalMl: Double) -> Double {
        guard goalMl > 0 else { return 0.0 }
        return max(0.0, totalMl) / goalMl
    }

    /// Clamped progress ratio in `0.0...1.0`.
    static func clampedProgress(totalMl: Double, goalMl: Double) -> Double {
        min(1.0, max(0.0, progress(totalMl: totalMl, goalMl: goalMl)))
    }

    /// Whole-number completion percentage (can exceed 100 when surpassing `goalMl`).
    static func percentage(totalMl: Double, goalMl: Double) -> Int {
        guard goalMl > 0 else { return 0 }
        return max(0, Int((progress(totalMl: totalMl, goalMl: goalMl) * 100.0) + 1e-9))
    }

    /// Remaining milliliters to reach `goalMl`, clamped to zero.
    static func remainingMl(totalMl: Double, goalMl: Double) -> Double {
        max(0.0, goalMl - max(0.0, totalMl))
    }

    /// Whether `totalMl` meets or exceeds `goalMl`.
    static func isGoalMet(totalMl: Double, goalMl: Double) -> Bool {
        goalMl > 0 && totalMl >= goalMl
    }

    /// Aggregates the 7-day rolling window ending on `referenceDate` (oldest to newest).
    static func weeklySummary(
        logs: [WaterLog],
        goalMl: Double,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> WeeklySummary {
        let endDay = calendar.startOfDay(for: referenceDate)
        let days: [DaySummary] = (0..<7).reversed().map { daysAgo in
            let dayDate = calendar.date(byAdding: .day, value: -daysAgo, to: endDay) ?? endDay
            let dayStart = calendar.startOfDay(for: dayDate)
            let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayDate

            let total = logs
                .filter { $0.timestamp >= dayStart && $0.timestamp < nextDay }
                .reduce(0.0) { $0 + $1.amountMl }

            return DaySummary(
                date: dayStart,
                totalMl: total,
                isGoalMet: isGoalMet(totalMl: total, goalMl: goalMl)
            )
        }

        let averageMl = days.isEmpty ? 0.0 : days.reduce(0.0) { $0 + $1.totalMl } / Double(days.count)
        let daysGoalMetCount = days.filter(\.isGoalMet).count
        let peakDay = days.max(by: { $0.totalMl < $1.totalMl })

        return WeeklySummary(
            days: days,
            averageMl: averageMl,
            daysGoalMetCount: daysGoalMetCount,
            peakDay: peakDay
        )
    }

    /// Groups logs by start-of-day date in descending chronological order.
    static func groupedLogsByDay(
        _ logs: [WaterLog],
        calendar: Calendar = .current
    ) -> [(date: Date, logs: [WaterLog])] {
        let grouped = Dictionary(grouping: logs) { log in
            calendar.startOfDay(for: log.timestamp)
        }
        return grouped
            .map { (date: $0.key, logs: $0.value.sorted(by: { $0.timestamp > $1.timestamp })) }
            .sorted(by: { $0.date > $1.date })
    }
}
