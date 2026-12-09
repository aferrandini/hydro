import Foundation
import UserNotifications

/// Platform authorization state mapped for deterministic `ReminderEngine` evaluation.
enum ReminderAuthorizationState: Equatable, Sendable {
    case authorized
    case provisional
    case ephemeral
    case denied
    case notDetermined

    init(from status: UNAuthorizationStatus) {
        switch status {
        case .authorized:
            self = .authorized
        case .provisional:
            self = .provisional
        case .ephemeral:
            self = .ephemeral
        case .denied:
            self = .denied
        case .notDetermined:
            self = .notDetermined
        @unknown default:
            self = .notDetermined
        }
    }

    var isAllowed: Bool {
        switch self {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied, .notDetermined:
            return false
        }
    }
}

/// Reason why `ReminderEngine` chose not to schedule new reminders.
enum ReminderSkipReason: String, Equatable, Sendable {
    case disabled
    case permissionDenied
    case permissionNotDetermined
    case paused
    case snoozed
    case dailyGoalReached
    case inactiveWeekday
    case outsideActiveWindow
    case dailyLimitReached
    case userAheadOfPace
    case recentIntakeWithinMinimumInterval
    case recentNotificationWithinMinimumInterval
    case noRemainingSlotInWindow

    var localizedDescription: String {
        localizedDescription(locale: nil)
    }

    func localizedDescription(locale: Locale?) -> String {
        switch self {
        case .disabled:
            return L10n.string("Reminders are turned off.", locale: locale)
        case .permissionDenied:
            return L10n.string("Notifications are disabled in System Settings.", locale: locale)
        case .permissionNotDetermined:
            return L10n.string("Notification permission hasn't been granted yet.", locale: locale)
        case .paused:
            return L10n.string("Reminders are temporarily paused.", locale: locale)
        case .snoozed:
            return L10n.string("Reminders are snoozed.", locale: locale)
        case .dailyGoalReached:
            return L10n.string("Daily goal reached—reminders paused for today.", locale: locale)
        case .inactiveWeekday:
            return L10n.string("Today is outside your active reminder days.", locale: locale)
        case .outsideActiveWindow:
            return L10n.string("Outside your active reminder hours.", locale: locale)
        case .dailyLimitReached:
            return L10n.string("Daily reminder limit reached.", locale: locale)
        case .userAheadOfPace:
            return L10n.string("You're ahead of pace—no reminder needed right now.", locale: locale)
        case .recentIntakeWithinMinimumInterval:
            return L10n.string("You logged water recently.", locale: locale)
        case .recentNotificationWithinMinimumInterval:
            return L10n.string("Waiting for the minimum interval between reminders.", locale: locale)
        case .noRemainingSlotInWindow:
            return L10n.string("No remaining reminder slots in today's window.", locale: locale)
        }
    }
}

/// Calm, supportive notification message templates (never alarmist or medical).
enum ReminderMessageKind: String, Equatable, Sendable {
    case hydrationBreak
    case noRecentIntake
    case slightlyBehindPace
    case gentleCatchUp
    case scheduledHourly

    func localizedTitle(locale: Locale? = nil) -> String {
        L10n.string("Hydro", locale: locale)
    }

    func localizedBody(locale: Locale? = nil) -> String {
        switch self {
        case .hydrationBreak:
            return L10n.string("Would you like to take a hydration break?", locale: locale)
        case .noRecentIntake:
            return L10n.string("It's been a while since your last water log.", locale: locale)
        case .slightlyBehindPace:
            return L10n.string("You're slightly below your usual pace.", locale: locale)
        case .gentleCatchUp:
            return L10n.string("Whenever you have a moment, a glass of water will gently help you catch up.", locale: locale)
        case .scheduledHourly:
            return L10n.string("Have a glass of water to stay on track with your daily goal.", locale: locale)
        }
    }
}

/// A single concrete local notification planned by `ReminderEngine`.
struct PlannedReminder: Equatable, Sendable {
    let identifier: String
    let fireDate: Date
    let title: String
    let body: String
    let messageKind: ReminderMessageKind
}

/// Complete scheduling decision emitted by `ReminderEngine.evaluate(...)`.
struct ReminderPlan: Equatable, Sendable {
    let shouldCancelAllPending: Bool
    let identifiersToCancel: [String]
    let scheduledReminders: [PlannedReminder]
    let skipReason: ReminderSkipReason?
    let paceEvaluation: PaceEvaluation
}

/// Pure, deterministic adaptive reminder engine using pace, intake recency, habits, and notification limits.
enum ReminderEngine {
    static let smartIdentifierPrefix = "hydro.smart.reminder."
    static let maxSmartPlannedSlots = 12

    static var allSmartIdentifiers: [String] {
        (0..<maxSmartPlannedSlots).map { "\(smartIdentifierPrefix)\($0)" }
    }

    static func allManagedIdentifiers(including existingPending: [String]) -> [String] {
        let combined = Set(ReminderScheduler.allReminderIdentifiers)
            .union(allSmartIdentifiers)
            .union(existingPending.filter {
                $0.hasPrefix(ReminderScheduler.identifierPrefix) ||
                $0.hasPrefix(smartIdentifierPrefix)
            })
        return combined.sorted()
    }

    /// Evaluates whether and when local notifications should be scheduled without side effects.
    static func evaluate(
        configuration: ReminderConfiguration,
        authorization: ReminderAuthorizationState,
        todayLogs: [HydrationLogSample],
        dailyGoalMl: Double,
        habitProfile: HabitProfile,
        dispatchedDatesToday: [Date],
        pendingIdentifiers: [String] = [],
        now: Date = .now,
        calendar: Calendar = .current,
        locale: Locale? = nil
    ) -> ReminderPlan {
        let cancelList = allManagedIdentifiers(including: pendingIdentifiers)
        let pace = HydrationPaceEngine.evaluate(
            logs: todayLogs,
            dailyGoalMl: dailyGoalMl,
            startHour: configuration.startHour,
            endHour: configuration.endHour,
            now: now,
            calendar: calendar
        )

        func cancelPlan(reason: ReminderSkipReason) -> ReminderPlan {
            ReminderPlan(
                shouldCancelAllPending: true,
                identifiersToCancel: cancelList,
                scheduledReminders: [],
                skipReason: reason,
                paceEvaluation: pace
            )
        }

        // 1. Master switch & permission guards
        guard configuration.isEnabled else {
            return cancelPlan(reason: .disabled)
        }
        switch authorization {
        case .denied:
            return cancelPlan(reason: .permissionDenied)
        case .notDetermined:
            return cancelPlan(reason: .permissionNotDetermined)
        case .authorized, .provisional, .ephemeral:
            break
        }

        // 2. Goal reached -> cancel remaining reminders for today
        if pace.isGoalReached {
            return cancelPlan(reason: .dailyGoalReached)
        }

        // 3. Temporary pause
        if let pausedUntil = configuration.pausedUntil, pausedUntil > now {
            return cancelPlan(reason: .paused)
        }

        // 4. Daily dispatch cap
        let dispatchesInWindow = dispatchedDatesToday.filter { dispatch in
            calendar.isDate(dispatch, inSameDayAs: now) ||
            (dispatch >= pace.activeWindowStart && dispatch <= pace.activeWindowEnd)
        }
        let remainingQuota = configuration.maxDailyNotifications - dispatchesInWindow.count
        guard remainingQuota > 0 else {
            return cancelPlan(reason: .dailyLimitReached)
        }

        // 5. Active weekday check (anchored on window start)
        let windowWeekday = calendar.component(.weekday, from: pace.activeWindowStart)
        guard configuration.activeWeekdays.contains(windowWeekday) else {
            return cancelPlan(reason: .inactiveWeekday)
        }

        // 6. Mode-specific planning
        let minIntervalSeconds = TimeInterval(configuration.minimumIntervalMinutes) * 60.0
        let lastIntakeDate = todayLogs.map(\.timestamp).filter { $0 <= now }.max()
        let lastDispatchDate = dispatchesInWindow.filter { $0 <= now }.max()

        switch configuration.mode {
        case .smart:
            // Suppress smart reminders when user is already ahead of pace
            if pace.status == .ahead {
                return cancelPlan(reason: .userAheadOfPace)
            }

            return planSmartReminders(
                configuration: configuration,
                pace: pace,
                habitProfile: habitProfile,
                todayLogsEmpty: todayLogs.isEmpty,
                lastIntakeDate: lastIntakeDate,
                lastDispatchDate: lastDispatchDate,
                minIntervalSeconds: minIntervalSeconds,
                remainingQuota: remainingQuota,
                cancelList: cancelList,
                now: now,
                calendar: calendar,
                locale: locale
            )

        case .manual:
            return planManualReminders(
                configuration: configuration,
                pace: pace,
                lastIntakeDate: lastIntakeDate,
                lastDispatchDate: lastDispatchDate,
                minIntervalSeconds: minIntervalSeconds,
                remainingQuota: remainingQuota,
                cancelList: cancelList,
                now: now,
                calendar: calendar,
                locale: locale
            )
        }
    }

    // MARK: - Smart Planning

    private static func planSmartReminders(
        configuration: ReminderConfiguration,
        pace: PaceEvaluation,
        habitProfile: HabitProfile,
        todayLogsEmpty: Bool,
        lastIntakeDate: Date?,
        lastDispatchDate: Date?,
        minIntervalSeconds: TimeInterval,
        remainingQuota: Int,
        cancelList: [String],
        now: Date,
        calendar: Calendar,
        locale: Locale?
    ) -> ReminderPlan {
        // Earliest allowed fire time: at least 60s in the future and inside active window
        var earliest = max(now.addingTimeInterval(60.0), pace.activeWindowStart)
        var constraintReason: ReminderSkipReason = .outsideActiveWindow

        if let snoozedUntil = configuration.snoozedUntil, snoozedUntil > earliest {
            earliest = snoozedUntil
            constraintReason = .snoozed
        }

        if let lastIntakeDate {
            let intakeFloor = lastIntakeDate.addingTimeInterval(minIntervalSeconds)
            if intakeFloor > earliest {
                earliest = intakeFloor
                constraintReason = .recentIntakeWithinMinimumInterval
            }
        }

        if let lastDispatchDate {
            let dispatchFloor = lastDispatchDate.addingTimeInterval(minIntervalSeconds)
            if dispatchFloor > earliest {
                earliest = dispatchFloor
                constraintReason = .recentNotificationWithinMinimumInterval
            }
        }

        // Respect learned typical morning/start time when no water logged yet today and profile is confident
        if todayLogsEmpty,
           habitProfile.hasSufficientData,
           habitProfile.confidence >= .medium,
           let typicalMinutes = habitProfile.typicalFirstIntakeMinutesFromMidnight {
            let dayStart = calendar.startOfDay(for: pace.activeWindowStart)
            if let learnedStart = calendar.date(byAdding: .minute, value: typicalMinutes, to: dayStart),
               learnedStart >= pace.activeWindowStart,
               learnedStart <= pace.activeWindowEnd,
               learnedStart > earliest {
                earliest = learnedStart
            }
        }

        // If minimum intervals or snooze pushed earliest past today's active window end, skip cleanly
        guard earliest <= pace.activeWindowEnd else {
            return ReminderPlan(
                shouldCancelAllPending: true,
                identifiersToCancel: cancelList,
                scheduledReminders: [],
                skipReason: now > pace.activeWindowEnd ? .outsideActiveWindow : constraintReason,
                paceEvaluation: pace
            )
        }

        // Adaptive spacing: if behind/slightly behind use minimumInterval, otherwise calm ~90 min (or >= minInterval)
        let adaptiveSpacingSeconds: TimeInterval = {
            switch pace.status {
            case .behind, .slightlyBehind:
                return max(minIntervalSeconds, 3600.0)
            case .onTrack, .ahead:
                return max(minIntervalSeconds, 5400.0)
            }
        }()

        let maxSlots = min(remainingQuota, maxSmartPlannedSlots)
        var planned: [PlannedReminder] = []
        var cursor = earliest

        for slotIndex in 0..<maxSlots {
            guard cursor <= pace.activeWindowEnd else { break }

            let kind = selectSmartMessageKind(
                slotIndex: slotIndex,
                pace: pace,
                lastIntakeDate: lastIntakeDate,
                fireDate: cursor
            )

            planned.append(
                PlannedReminder(
                    identifier: "\(smartIdentifierPrefix)\(slotIndex)",
                    fireDate: cursor,
                    title: kind.localizedTitle(locale: locale),
                    body: kind.localizedBody(locale: locale),
                    messageKind: kind
                )
            )
            cursor = cursor.addingTimeInterval(adaptiveSpacingSeconds)
        }

        guard !planned.isEmpty else {
            return ReminderPlan(
                shouldCancelAllPending: true,
                identifiersToCancel: cancelList,
                scheduledReminders: [],
                skipReason: .noRemainingSlotInWindow,
                paceEvaluation: pace
            )
        }

        return ReminderPlan(
            shouldCancelAllPending: false,
            identifiersToCancel: cancelList,
            scheduledReminders: planned,
            skipReason: nil,
            paceEvaluation: pace
        )
    }

    private static func selectSmartMessageKind(
        slotIndex: Int,
        pace: PaceEvaluation,
        lastIntakeDate: Date?,
        fireDate: Date
    ) -> ReminderMessageKind {
        if slotIndex == 0 {
            switch pace.status {
            case .slightlyBehind:
                return .slightlyBehindPace
            case .behind:
                return .gentleCatchUp
            case .onTrack, .ahead:
                if let lastIntakeDate, fireDate.timeIntervalSince(lastIntakeDate) >= 5400.0 {
                    return .noRecentIntake
                }
                return .hydrationBreak
            }
        }
        return slotIndex.isMultiple(of: 2) ? .hydrationBreak : .noRecentIntake
    }

    // MARK: - Manual Planning

    private static func planManualReminders(
        configuration: ReminderConfiguration,
        pace: PaceEvaluation,
        lastIntakeDate: Date?,
        lastDispatchDate: Date?,
        minIntervalSeconds: TimeInterval,
        remainingQuota: Int,
        cancelList: [String],
        now: Date,
        calendar: Calendar,
        locale: Locale?
    ) -> ReminderPlan {
        var earliest = max(now.addingTimeInterval(60.0), pace.activeWindowStart)
        var constraintReason: ReminderSkipReason = .outsideActiveWindow

        if let snoozedUntil = configuration.snoozedUntil, snoozedUntil > earliest {
            earliest = snoozedUntil
            constraintReason = .snoozed
        }

        if let lastIntakeDate {
            let intakeFloor = lastIntakeDate.addingTimeInterval(minIntervalSeconds)
            if intakeFloor > earliest {
                earliest = intakeFloor
                constraintReason = .recentIntakeWithinMinimumInterval
            }
        }

        if let lastDispatchDate {
            let dispatchFloor = lastDispatchDate.addingTimeInterval(minIntervalSeconds)
            if dispatchFloor > earliest {
                earliest = dispatchFloor
                constraintReason = .recentNotificationWithinMinimumInterval
            }
        }

        guard earliest <= pace.activeWindowEnd else {
            return ReminderPlan(
                shouldCancelAllPending: true,
                identifiersToCancel: cancelList,
                scheduledReminders: [],
                skipReason: now > pace.activeWindowEnd ? .outsideActiveWindow : constraintReason,
                paceEvaluation: pace
            )
        }

        // Generate on-the-hour candidate timestamps inside [pace.activeWindowStart, pace.activeWindowEnd]
        var candidate = pace.activeWindowStart
        var planned: [PlannedReminder] = []
        var lastAccepted: Date?
        let maxSlots = min(remainingQuota, maxSmartPlannedSlots)

        while candidate <= pace.activeWindowEnd && planned.count < maxSlots {
            if candidate >= earliest {
                let respectsPreviousSlot = lastAccepted.map {
                    candidate.timeIntervalSince($0) >= minIntervalSeconds
                } ?? true

                if respectsPreviousSlot {
                    let kind = ReminderMessageKind.scheduledHourly
                    planned.append(
                        PlannedReminder(
                            identifier: "\(smartIdentifierPrefix)\(planned.count)",
                            fireDate: candidate,
                            title: kind.localizedTitle(locale: locale),
                            body: kind.localizedBody(locale: locale),
                            messageKind: kind
                        )
                    )
                    lastAccepted = candidate
                }
            }
            guard let nextHour = calendar.date(byAdding: .hour, value: 1, to: candidate) else { break }
            candidate = nextHour
        }

        guard !planned.isEmpty else {
            return ReminderPlan(
                shouldCancelAllPending: true,
                identifiersToCancel: cancelList,
                scheduledReminders: [],
                skipReason: .noRemainingSlotInWindow,
                paceEvaluation: pace
            )
        }

        return ReminderPlan(
            shouldCancelAllPending: false,
            identifiersToCancel: cancelList,
            scheduledReminders: planned,
            skipReason: nil,
            paceEvaluation: pace
        )
    }
}
