import Testing
import Foundation
import SwiftData
import UserNotifications
@testable import Hydro

/// Deterministic, thread-safe synchronous mock implementing `NotificationCenterClient` for testing.
final class MockNotificationCenterClient: NotificationCenterClient, @unchecked Sendable {
    private let lock = NSLock()
    private var _status: UNAuthorizationStatus = .authorized
    private var _requestAuthResult: Bool = true
    private var _pendingRequests: [String: UNNotificationRequest] = [:]
    private var _categories: Set<UNNotificationCategory> = []

    func setStatus(_ newStatus: UNAuthorizationStatus) {
        lock.withLock { _status = newStatus }
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        lock.withLock { _status }
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        lock.withLock { _requestAuthResult }
    }

    func pendingNotificationRequestIdentifiers() async -> [String] {
        lock.withLock { _pendingRequests.keys.sorted() }
    }

    func add(_ request: UNNotificationRequest) async throws {
        lock.withLock { _pendingRequests[request.identifier] = request }
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        lock.withLock {
            for id in identifiers {
                _pendingRequests.removeValue(forKey: id)
            }
        }
    }

    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {
        lock.withLock { _categories = categories }
    }
}

@Suite("Hydro 2.0 Adaptive Reminder Engine & Manager Tests", .serialized)
@MainActor
struct ReminderEngineTests {
    private let spanish = Locale(identifier: "es")

    private func makeCalendar(timeZoneID: String = "Europe/Madrid") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneID)!
        calendar.firstWeekday = 2
        return calendar
    }

    private func makeDate(day: Int = 9, hour: Int, minute: Int = 0, calendar: Calendar) -> Date {
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 12
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return calendar.date(from: comps)!
    }

    private func emptyHabits() -> HabitProfile {
        .insufficient(activeDaysCount: 0, totalLogsCount: 0)
    }

    // MARK: - 1. Activation, Deactivation & Permissions

    @Test("Activation, deactivation, and denied permissions govern scheduling strictly")
    func activationDeactivationAndDeniedPermissions() {
        let cal = makeCalendar()
        let now = makeDate(hour: 11, calendar: cal)

        let disabledConfig = ReminderConfiguration(isEnabled: false, mode: .smart)
        let disabledPlan = ReminderEngine.evaluate(
            configuration: disabledConfig,
            authorization: .authorized,
            todayLogs: [],
            dailyGoalMl: 2000,
            habitProfile: emptyHabits(),
            dispatchedDatesToday: [],
            now: now,
            calendar: cal
        )
        #expect(disabledPlan.shouldCancelAllPending)
        #expect(disabledPlan.scheduledReminders.isEmpty)
        #expect(disabledPlan.skipReason == .disabled)

        let enabledConfig = ReminderConfiguration(isEnabled: true, mode: .smart)
        let deniedPlan = ReminderEngine.evaluate(
            configuration: enabledConfig,
            authorization: .denied,
            todayLogs: [],
            dailyGoalMl: 2000,
            habitProfile: emptyHabits(),
            dispatchedDatesToday: [],
            now: now,
            calendar: cal
        )
        #expect(deniedPlan.shouldCancelAllPending)
        #expect(deniedPlan.scheduledReminders.isEmpty)
        #expect(deniedPlan.skipReason == .permissionDenied)

        let authorizedPlan = ReminderEngine.evaluate(
            configuration: enabledConfig,
            authorization: .authorized,
            todayLogs: [],
            dailyGoalMl: 2000,
            habitProfile: emptyHabits(),
            dispatchedDatesToday: [],
            now: now,
            calendar: cal
        )
        #expect(!authorizedPlan.shouldCancelAllPending)
        #expect(!authorizedPlan.scheduledReminders.isEmpty)
    }

    // MARK: - 2. Schedule Hours & Weekdays

    @Test("Schedule hour windows (daytime & overnight) and active weekdays constrain reminders")
    func scheduleHoursAndActiveWeekdays() {
        let cal = makeCalendar()
        // 2026-12-09 is a Wednesday (weekday = 4)
        let wednesdayMorning = makeDate(day: 9, hour: 10, calendar: cal)
        let weekday = cal.component(.weekday, from: wednesdayMorning)

        // Inactive weekday skips all reminders
        let inactiveConfig = ReminderConfiguration(
            isEnabled: true,
            mode: .smart,
            activeWeekdays: Set(1...7).subtracting([weekday])
        )
        let inactivePlan = ReminderEngine.evaluate(
            configuration: inactiveConfig,
            authorization: .authorized,
            todayLogs: [],
            dailyGoalMl: 2000,
            habitProfile: emptyHabits(),
            dispatchedDatesToday: [],
            now: wednesdayMorning,
            calendar: cal
        )
        #expect(inactivePlan.shouldCancelAllPending)
        #expect(inactivePlan.skipReason == .inactiveWeekday)

        // Overnight window 22:00...06:00 at 01:00 on Dec 10 schedules inside overnight shift
        let nightTime = makeDate(day: 10, hour: 1, calendar: cal)
        let overnightConfig = ReminderConfiguration(
            isEnabled: true,
            mode: .smart,
            startHour: 22,
            endHour: 6,
            activeWeekdays: Set(1...7)
        )
        let overnightPlan = ReminderEngine.evaluate(
            configuration: overnightConfig,
            authorization: .authorized,
            todayLogs: [],
            dailyGoalMl: 2000,
            habitProfile: emptyHabits(),
            dispatchedDatesToday: [],
            now: nightTime,
            calendar: cal
        )
        #expect(!overnightPlan.shouldCancelAllPending)
        #expect(!overnightPlan.scheduledReminders.isEmpty)
        let windowEnd = makeDate(day: 10, hour: 6, calendar: cal)
        #expect(overnightPlan.scheduledReminders.allSatisfy { $0.fireDate <= windowEnd })
    }

    // MARK: - 3. Goal Reached, Ahead of Pace, Behind Pace

    @Test("Smart mode cancels when goal reached or ahead of pace, and adapts message when behind")
    func paceAndGoalAdaptation() {
        let cal = makeCalendar()
        let midpoint = makeDate(hour: 15, calendar: cal) // 50% of 08..22 -> expected 1000 ml
        let config = ReminderConfiguration(isEnabled: true, mode: .smart, startHour: 8, endHour: 22)

        // Goal reached (2000 ml)
        let goalPlan = ReminderEngine.evaluate(
            configuration: config,
            authorization: .authorized,
            todayLogs: [HydrationLogSample(timestamp: makeDate(hour: 12, calendar: cal), amountMl: 2000)],
            dailyGoalMl: 2000,
            habitProfile: emptyHabits(),
            dispatchedDatesToday: [],
            now: midpoint,
            calendar: cal
        )
        #expect(goalPlan.shouldCancelAllPending)
        #expect(goalPlan.skipReason == .dailyGoalReached)

        // Ahead of pace (1300 ml vs 1000 ml expected)
        let aheadPlan = ReminderEngine.evaluate(
            configuration: config,
            authorization: .authorized,
            todayLogs: [HydrationLogSample(timestamp: makeDate(hour: 13, calendar: cal), amountMl: 1300)],
            dailyGoalMl: 2000,
            habitProfile: emptyHabits(),
            dispatchedDatesToday: [],
            now: midpoint,
            calendar: cal
        )
        #expect(aheadPlan.shouldCancelAllPending)
        #expect(aheadPlan.skipReason == .userAheadOfPace)

        // Manual mode STILL schedules when ahead (until goal reached)
        let manualConfig = ReminderConfiguration(isEnabled: true, mode: .manual, startHour: 8, endHour: 22)
        let manualAheadPlan = ReminderEngine.evaluate(
            configuration: manualConfig,
            authorization: .authorized,
            todayLogs: [HydrationLogSample(timestamp: makeDate(hour: 13, calendar: cal), amountMl: 1300)],
            dailyGoalMl: 2000,
            habitProfile: emptyHabits(),
            dispatchedDatesToday: [],
            now: midpoint,
            calendar: cal
        )
        #expect(!manualAheadPlan.shouldCancelAllPending)
        #expect(!manualAheadPlan.scheduledReminders.isEmpty)

        // Slightly behind pace (800 ml vs 1000 ml expected, logged 2h ago) -> schedules calm message
        let behindPlan = ReminderEngine.evaluate(
            configuration: config,
            authorization: .authorized,
            todayLogs: [HydrationLogSample(timestamp: makeDate(hour: 13, calendar: cal), amountMl: 800)],
            dailyGoalMl: 2000,
            habitProfile: emptyHabits(),
            dispatchedDatesToday: [],
            now: midpoint,
            calendar: cal,
            locale: spanish
        )
        #expect(!behindPlan.shouldCancelAllPending)
        #expect(behindPlan.scheduledReminders.first?.messageKind == .slightlyBehindPace)
        #expect(behindPlan.scheduledReminders.first?.body == "Vas un poco por debajo de tu ritmo habitual.")
    }

    // MARK: - 4. Snooze, Pause, Minimum Interval & Daily Cap

    @Test("Snooze, pause, minimum interval, and daily notification cap prevent duplicate/excess alerts")
    func snoozePauseIntervalsAndDailyCap() {
        let cal = makeCalendar()
        let now = makeDate(hour: 14, minute: 0, calendar: cal)

        // Snoozed by 45 minutes -> earliest fire >= 14:45
        let snoozedConfig = ReminderConfiguration(
            isEnabled: true,
            mode: .smart,
            snoozedUntil: now.addingTimeInterval(45 * 60)
        )
        let snoozedPlan = ReminderEngine.evaluate(
            configuration: snoozedConfig,
            authorization: .authorized,
            todayLogs: [],
            dailyGoalMl: 2000,
            habitProfile: emptyHabits(),
            dispatchedDatesToday: [],
            now: now,
            calendar: cal
        )
        #expect(snoozedPlan.scheduledReminders.first?.fireDate == now.addingTimeInterval(45 * 60))

        // Temporary pause -> cancels all
        let pausedConfig = ReminderConfiguration(
            isEnabled: true,
            mode: .smart,
            pausedUntil: now.addingTimeInterval(4 * 3600)
        )
        let pausedPlan = ReminderEngine.evaluate(
            configuration: pausedConfig,
            authorization: .authorized,
            todayLogs: [],
            dailyGoalMl: 2000,
            habitProfile: emptyHabits(),
            dispatchedDatesToday: [],
            now: now,
            calendar: cal
        )
        #expect(pausedPlan.shouldCancelAllPending)
        #expect(pausedPlan.skipReason == .paused)

        // Minimum interval from recent intake (90 min, drunk 20 min ago -> earliest >= now + 70 min)
        let intervalConfig = ReminderConfiguration(
            isEnabled: true,
            mode: .smart,
            minimumIntervalMinutes: 90
        )
        let recentIntake = HydrationLogSample(
            timestamp: now.addingTimeInterval(-20 * 60),
            amountMl: 500
        )
        let intervalPlan = ReminderEngine.evaluate(
            configuration: intervalConfig,
            authorization: .authorized,
            todayLogs: [recentIntake],
            dailyGoalMl: 2000,
            habitProfile: emptyHabits(),
            dispatchedDatesToday: [],
            now: now,
            calendar: cal
        )
        let expectedFloor = recentIntake.timestamp.addingTimeInterval(90 * 60)
        #expect((intervalPlan.scheduledReminders.first?.fireDate ?? .distantPast) >= expectedFloor)

        // Daily notification cap reached (max 2, already dispatched 2 today)
        let cappedConfig = ReminderConfiguration(
            isEnabled: true,
            mode: .smart,
            maxDailyNotifications: 2
        )
        let cappedPlan = ReminderEngine.evaluate(
            configuration: cappedConfig,
            authorization: .authorized,
            todayLogs: [],
            dailyGoalMl: 2000,
            habitProfile: emptyHabits(),
            dispatchedDatesToday: [makeDate(hour: 10, calendar: cal), makeDate(hour: 12, calendar: cal)],
            now: now,
            calendar: cal
        )
        #expect(cappedPlan.shouldCancelAllPending)
        #expect(cappedPlan.skipReason == .dailyLimitReached)
    }

    // MARK: - 5. Manager + Mock NotificationCenterClient + Notification Actions

    @Test("ReminderNotificationManager deduplicates pending requests and handles +250ml, Snooze, and Pause actions")
    func managerSchedulingDeduplicationAndActions() async throws {
        let suiteName = "hydro.reminder.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(2000.0, forKey: "dailyGoalMl")

        let container = try HydroModelContainerFactory.makeContainer(inMemory: true)
        let service = HydrationService(
            modelContext: container.mainContext,
            watchSyncManager: nil,
            defaults: defaults,
            widgetDefaults: defaults,
            reloadWidgetsHandler: {}
        )
        let mockClient = MockNotificationCenterClient()
        let manager = ReminderNotificationManager(client: mockClient, defaults: defaults)
        manager.configure(modelContainer: container, hydrationService: service)
        manager.registerCategoriesAndDelegate()

        let cal = makeCalendar()
        let now = makeDate(hour: 11, calendar: cal)

        // Enable reminders
        var config = ReminderConfiguration(isEnabled: true, mode: .smart, startHour: 8, endHour: 22, maxDailyNotifications: 4)
        ReminderPreferencesStore.save(config, to: defaults)

        let plan = await manager.evaluateAndSchedule(now: now, calendar: cal)
        #expect(!plan.scheduledReminders.isEmpty)
        #expect(plan.scheduledReminders.count <= 4)

        let pendingAfterFirstRun = await mockClient.pendingNotificationRequestIdentifiers()
        #expect(pendingAfterFirstRun.count == plan.scheduledReminders.count)

        // Re-running does not accumulate duplicates
        _ = await manager.evaluateAndSchedule(now: now, calendar: cal)
        let pendingAfterSecondRun = await mockClient.pendingNotificationRequestIdentifiers()
        #expect(pendingAfterSecondRun.count == plan.scheduledReminders.count)

        // Notification action: +250 ml logs intake with IntakeSource.notificationAction
        await manager.handleNotificationAction(identifier: ReminderNotificationManager.actionLog250Identifier, now: now)
        let todayLogs = service.logs(on: now, calendar: cal)
        #expect(todayLogs.count == 1)
        #expect(todayLogs.first?.amountMl == 250.0)
        #expect(todayLogs.first?.source == IntakeSource.notificationAction.rawValue)

        // Notification action: Snooze sets snoozedUntil
        await manager.handleNotificationAction(identifier: ReminderNotificationManager.actionSnoozeIdentifier, now: now)
        #expect(manager.configuration.snoozedUntil != nil)

        // Notification action: Pause today cancels all pending notifications
        await manager.handleNotificationAction(identifier: ReminderNotificationManager.actionPauseTodayIdentifier, now: now)
        let pendingAfterPause = await mockClient.pendingNotificationRequestIdentifiers()
        #expect(pendingAfterPause.isEmpty)
        #expect(manager.lastPlan?.skipReason == .paused)

        // Denied permission cancels pending reminders
        config.pausedUntil = nil
        config.snoozedUntil = nil
        ReminderPreferencesStore.save(config, to: defaults)
        mockClient.setStatus(.denied)
        let deniedPlan = await manager.evaluateAndSchedule(now: now, calendar: cal)
        #expect(deniedPlan.shouldCancelAllPending)
        #expect(deniedPlan.skipReason == .permissionDenied)
        _ = container
    }

    // MARK: - 6. Spanish Localization

    @Test("Adaptive reminder messages, modes, and skip reasons translate cleanly to Spanish")
    func reminderSpanishLocalization() {
        #expect(ReminderMode.smart.localizedTitle(locale: spanish) == "Inteligente")
        #expect(ReminderMode.manual.localizedTitle(locale: spanish) == "Manual")

        #expect(ReminderMessageKind.hydrationBreak.localizedBody(locale: spanish) == "¿Te apetece hacer una pausa para hidratarte?")
        #expect(ReminderMessageKind.noRecentIntake.localizedBody(locale: spanish) == "Llevas un tiempo sin registrar agua.")
        #expect(ReminderMessageKind.slightlyBehindPace.localizedBody(locale: spanish) == "Vas un poco por debajo de tu ritmo habitual.")

        #expect(ReminderSkipReason.dailyGoalReached.localizedDescription(locale: spanish) == "Objetivo diario cumplido: recordatorios pausados por hoy.")
        #expect(ReminderSkipReason.userAheadOfPace.localizedDescription(locale: spanish) == "Vas por delante de tu ritmo; ahora no hace falta recordatorio.")
        #expect(IntakeSource.notificationAction.localizedLabel(locale: spanish) == "Notificación")
    }
}
