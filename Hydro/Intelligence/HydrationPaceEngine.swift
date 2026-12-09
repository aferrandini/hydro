import Foundation

/// Hydration pace classification comparing actual intake against expected active-window progress.
enum PaceStatus: String, CaseIterable, Codable, Sendable {
    case ahead
    case onTrack
    case slightlyBehind
    case behind

    var localizedTitle: String {
        localizedTitle(locale: nil)
    }

    func localizedTitle(locale: Locale?) -> String {
        switch self {
        case .ahead:
            return L10n.string("Ahead", locale: locale)
        case .onTrack:
            return L10n.string("On Track", locale: locale)
        case .slightlyBehind:
            return L10n.string("Slightly Behind", locale: locale)
        case .behind:
            return L10n.string("Behind", locale: locale)
        }
    }
}

/// Configurable relative tolerance thresholds used by `HydrationPaceEngine`.
struct PaceThresholds: Equatable, Sendable {
    /// Minimum positive relative delta (`+10%`) to classify as `.ahead`.
    let aheadRatio: Double
    /// Minimum relative delta (`-10%`) to remain `.onTrack`.
    let onTrackLowerRatio: Double
    /// Minimum relative delta (`-25%`) to classify as `.slightlyBehind` before `.behind`.
    let slightlyBehindLowerRatio: Double
    /// Minimum ml denominator used early in the active window to prevent noisy percentages near `startHour`.
    let minimumComparisonBaselineMl: Double

    static let `default` = PaceThresholds(
        aheadRatio: 0.10,
        onTrackLowerRatio: -0.10,
        slightlyBehindLowerRatio: -0.25,
        minimumComparisonBaselineMl: 150.0
    )

    init(
        aheadRatio: Double = 0.10,
        onTrackLowerRatio: Double = -0.10,
        slightlyBehindLowerRatio: Double = -0.25,
        minimumComparisonBaselineMl: Double = 150.0
    ) {
        self.aheadRatio = aheadRatio
        self.onTrackLowerRatio = onTrackLowerRatio
        self.slightlyBehindLowerRatio = slightlyBehindLowerRatio
        self.minimumComparisonBaselineMl = max(1.0, minimumComparisonBaselineMl)
    }
}

/// Deterministic output from `HydrationPaceEngine`.
struct PaceEvaluation: Equatable, Sendable {
    let status: PaceStatus
    let expectedMl: Double
    let actualMl: Double
    let deltaMl: Double
    let elapsedFraction: Double
    let isWithinActiveWindow: Bool
    let isGoalReached: Bool
    let activeWindowStart: Date
    let activeWindowEnd: Date
}

/// Computes expected hydration pace across configurable daytime or overnight active windows.
enum HydrationPaceEngine {
    /// Evaluates pace directly from a precomputed `actualIntakeMl` total.
    static func evaluate(
        dailyGoalMl: Double,
        startHour: Int,
        endHour: Int,
        now: Date = .now,
        actualIntakeMl: Double,
        thresholds: PaceThresholds = .default,
        calendar: Calendar = .current
    ) -> PaceEvaluation {
        let clampedGoal = max(0.0, dailyGoalMl)
        let actual = max(0.0, actualIntakeMl)
        let window = activeWindow(for: now, startHour: startHour, endHour: endHour, calendar: calendar)

        let totalDuration = max(1.0, window.end.timeIntervalSince(window.start))
        let rawElapsed: TimeInterval
        if now < window.start {
            rawElapsed = 0.0
        } else if now >= window.end {
            rawElapsed = totalDuration
        } else {
            rawElapsed = now.timeIntervalSince(window.start)
        }

        let elapsedFraction = min(1.0, max(0.0, rawElapsed / totalDuration))
        let isWithinActiveWindow = (now >= window.start && now <= window.end)
        let expectedMl = clampedGoal * elapsedFraction
        let deltaMl = actual - expectedMl
        let isGoalReached = HydrationCalculator.isGoalMet(totalMl: actual, goalMl: clampedGoal)

        let status = classifyStatus(
            actualMl: actual,
            expectedMl: expectedMl,
            dailyGoalMl: clampedGoal,
            isGoalReached: isGoalReached,
            thresholds: thresholds
        )

        return PaceEvaluation(
            status: status,
            expectedMl: expectedMl,
            actualMl: actual,
            deltaMl: deltaMl,
            elapsedFraction: elapsedFraction,
            isWithinActiveWindow: isWithinActiveWindow,
            isGoalReached: isGoalReached,
            activeWindowStart: window.start,
            activeWindowEnd: window.end
        )
    }

    /// Evaluates pace by summing `HydrationLogSample` entries belonging to the active day/shift in `calendar`.
    static func evaluate(
        logs: [HydrationLogSample],
        dailyGoalMl: Double,
        startHour: Int,
        endHour: Int,
        now: Date = .now,
        thresholds: PaceThresholds = .default,
        calendar: Calendar = .current
    ) -> PaceEvaluation {
        let window = activeWindow(for: now, startHour: startHour, endHour: endHour, calendar: calendar)
        let actualMl = activePeriodIntake(
            logs: logs,
            now: now,
            startHour: startHour,
            endHour: endHour,
            window: window,
            calendar: calendar
        )
        return evaluate(
            dailyGoalMl: dailyGoalMl,
            startHour: startHour,
            endHour: endHour,
            now: now,
            actualIntakeMl: actualMl,
            thresholds: thresholds,
            calendar: calendar
        )
    }

    /// Resolves the active `[start, end]` window for `now` in `calendar.timeZone`, supporting overnight wrap-around (`startHour > endHour`).
    static func activeWindow(
        for now: Date,
        startHour: Int,
        endHour: Int,
        calendar: Calendar = .current
    ) -> (start: Date, end: Date) {
        let clampedStart = ReminderScheduler.clampHour(startHour)
        let clampedEnd = ReminderScheduler.clampHour(endHour)
        let dayStart = calendar.startOfDay(for: now)

        if clampedStart == clampedEnd {
            let start = hourDate(dayStart: dayStart, hour: clampedStart, calendar: calendar)
            let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
            let end = hourDate(dayStart: tomorrowStart, hour: clampedStart, calendar: calendar)
            return (start, end)
        }

        if clampedStart < clampedEnd {
            let start = hourDate(dayStart: dayStart, hour: clampedStart, calendar: calendar)
            let end = hourDate(dayStart: dayStart, hour: clampedEnd, calendar: calendar)
            return (start, end)
        }

        // Overnight schedule (e.g. 22:00 -> 06:00).
        let currentHour = calendar.component(.hour, from: now)
        if currentHour < clampedEnd {
            // Early morning tail of yesterday's overnight shift.
            let yesterdayStart = calendar.date(byAdding: .day, value: -1, to: dayStart) ?? dayStart.addingTimeInterval(-86400)
            let start = hourDate(dayStart: yesterdayStart, hour: clampedStart, calendar: calendar)
            let end = hourDate(dayStart: dayStart, hour: clampedEnd, calendar: calendar)
            return (start, end)
        } else {
            // Upcoming or active tonight's overnight shift.
            let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
            let start = hourDate(dayStart: dayStart, hour: clampedStart, calendar: calendar)
            let end = hourDate(dayStart: tomorrowStart, hour: clampedEnd, calendar: calendar)
            return (start, end)
        }
    }

    /// Sums logs belonging to the active cycle (`[startOfDay, nextDay)` for daytime windows, or active shift window for overnight schedules).
    static func activePeriodIntake(
        logs: [HydrationLogSample],
        now: Date,
        startHour: Int,
        endHour: Int,
        window: (start: Date, end: Date),
        calendar: Calendar
    ) -> Double {
        let clampedStart = ReminderScheduler.clampHour(startHour)
        let clampedEnd = ReminderScheduler.clampHour(endHour)

        if clampedStart > clampedEnd {
            // Overnight schedule: include logs within [window.start, window.end] when active,
            // plus any pre-shift logs logged earlier on the same window start day if before window.start.
            if now >= window.start && now <= window.end {
                return logs
                    .filter { $0.timestamp >= window.start && $0.timestamp <= window.end }
                    .reduce(0.0) { $0 + max(0.0, $1.amountMl) }
            }
        }

        let dayStart = calendar.startOfDay(for: now)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
        return logs
            .filter { $0.timestamp >= dayStart && $0.timestamp < nextDay }
            .reduce(0.0) { $0 + max(0.0, $1.amountMl) }
    }

    // MARK: - Private Helpers

    private static func hourDate(dayStart: Date, hour: Int, calendar: Calendar) -> Date {
        let clamped = ReminderScheduler.clampHour(hour)
        if let exact = calendar.date(bySettingHour: clamped, minute: 0, second: 0, of: dayStart) {
            return exact
        }
        var components = calendar.dateComponents([.year, .month, .day], from: dayStart)
        components.hour = clamped
        components.minute = 0
        components.second = 0
        return calendar.date(from: components) ?? dayStart.addingTimeInterval(Double(clamped) * 3600.0)
    }

    private static func classifyStatus(
        actualMl: Double,
        expectedMl: Double,
        dailyGoalMl: Double,
        isGoalReached: Bool,
        thresholds: PaceThresholds
    ) -> PaceStatus {
        guard dailyGoalMl > 0 else { return .onTrack }

        if isGoalReached {
            if expectedMl < dailyGoalMl || actualMl >= dailyGoalMl * (1.0 + thresholds.aheadRatio) {
                return .ahead
            }
            return .onTrack
        }

        let deltaMl = actualMl - expectedMl
        let baseline = max(expectedMl, thresholds.minimumComparisonBaselineMl)
        let relativeDelta = deltaMl / baseline

        if relativeDelta >= thresholds.aheadRatio {
            return .ahead
        } else if relativeDelta >= thresholds.onTrackLowerRatio {
            return .onTrack
        } else if relativeDelta >= thresholds.slightlyBehindLowerRatio {
            return .slightlyBehind
        } else {
            return .behind
        }
    }
}
