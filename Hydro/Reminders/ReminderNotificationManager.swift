import Foundation
import SwiftData
import UserNotifications

/// Abstraction over `UNUserNotificationCenter` enabling deterministic unit testing without system alerts.
protocol NotificationCenterClient: Sendable {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func pendingNotificationRequestIdentifiers() async -> [String]
    func add(_ request: UNNotificationRequest) async throws
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>)
}

/// Production `NotificationCenterClient` backed by `UNUserNotificationCenter.current()`.
struct SystemNotificationCenterClient: NotificationCenterClient {
    func authorizationStatus() async -> UNAuthorizationStatus {
        guard Bundle.main.bundleIdentifier != nil else { return .notDetermined }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        guard Bundle.main.bundleIdentifier != nil else { return false }
        return try await UNUserNotificationCenter.current().requestAuthorization(options: options)
    }

    func pendingNotificationRequestIdentifiers() async -> [String] {
        guard Bundle.main.bundleIdentifier != nil else { return [] }
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return requests.map(\.identifier)
    }

    func add(_ request: UNNotificationRequest) async throws {
        guard Bundle.main.bundleIdentifier != nil else { return }
        try await UNUserNotificationCenter.current().add(request)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        guard Bundle.main.bundleIdentifier != nil, !identifiers.isEmpty else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().setNotificationCategories(categories)
    }
}

/// Coordinates adaptive reminder scheduling, interactive notification actions, and lifecycle re-evaluation.
@MainActor
final class ReminderNotificationManager: NSObject, ObservableObject {
    static let shared = ReminderNotificationManager()

    nonisolated static let refreshTaskIdentifier = "com.ferrandini.hydro.app.reminder-refresh"
    nonisolated static let categoryIdentifier = "HYDRO_HYDRATION_REMINDER"
    nonisolated static let actionLog250Identifier = "HYDRO_ACTION_LOG_250"
    nonisolated static let actionSnoozeIdentifier = "HYDRO_ACTION_SNOOZE"
    nonisolated static let actionPauseTodayIdentifier = "HYDRO_ACTION_PAUSE_TODAY"

    @Published private(set) var configuration: ReminderConfiguration
    @Published private(set) var lastPlan: ReminderPlan?
    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    private let client: NotificationCenterClient
    private let defaults: UserDefaults
    private var modelContainer: ModelContainer?
    private weak var hydrationService: HydrationService?
    nonisolated(unsafe) private var mutationObserver: NSObjectProtocol?
    nonisolated(unsafe) private var syncObserver: NSObjectProtocol?

    init(
        client: NotificationCenterClient = SystemNotificationCenterClient(),
        defaults: UserDefaults? = nil
    ) {
        self.client = client
        #if os(iOS)
        let resolvedDefaults = defaults ?? HydroWidgetStore.sharedDefaults()
        #else
        let resolvedDefaults = defaults ?? .standard
        #endif
        self.defaults = resolvedDefaults
        self.configuration = ReminderPreferencesStore.load(from: resolvedDefaults)
        super.init()
    }

    deinit {
        if let mutationObserver {
            NotificationCenter.default.removeObserver(mutationObserver)
        }
        if let syncObserver {
            NotificationCenter.default.removeObserver(syncObserver)
        }
    }

    /// Connects the SwiftData `ModelContainer` and `HydrationService` for reactive reminder re-evaluation.
    func configure(modelContainer: ModelContainer, hydrationService: HydrationService) {
        self.modelContainer = modelContainer
        self.hydrationService = hydrationService

        if mutationObserver == nil {
            mutationObserver = NotificationCenter.default.addObserver(
                forName: HydrationService.didMutateLogsNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.evaluateAndSchedule()
                }
            }
        }

        if syncObserver == nil {
            syncObserver = NotificationCenter.default.addObserver(
                forName: WatchSyncManager.didApplyRemoteChangesNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.evaluateAndSchedule()
                }
            }
        }
    }

    /// Registers `UNUserNotificationCenter` interactive category actions and delegate on app launch.
    func registerCategoriesAndDelegate(locale: Locale? = nil) {
        #if os(iOS)
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
        }
        #endif

        let log250Action = UNNotificationAction(
            identifier: Self.actionLog250Identifier,
            title: L10n.string("+250 ml", locale: locale),
            options: []
        )
        let snoozeAction = UNNotificationAction(
            identifier: Self.actionSnoozeIdentifier,
            title: L10n.string("Snooze", locale: locale),
            options: []
        )
        let pauseAction = UNNotificationAction(
            identifier: Self.actionPauseTodayIdentifier,
            title: L10n.string("Pause today", locale: locale),
            options: []
        )

        let category = UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: [log250Action, snoozeAction, pauseAction],
            intentIdentifiers: [],
            options: []
        )
        client.setNotificationCategories([category])
    }

    /// Reloads configuration from `UserDefaults`, evaluates `ReminderEngine`, cancels stale requests, and schedules upcoming ones.
    @discardableResult
    func evaluateAndSchedule(
        now: Date = .now,
        calendar: Calendar = .current,
        locale: Locale? = nil
    ) async -> ReminderPlan {
        configuration = ReminderPreferencesStore.load(from: defaults)
        let rawStatus = await client.authorizationStatus()
        authorizationStatus = rawStatus
        let authState = ReminderAuthorizationState(from: rawStatus)

        let pendingIDs = await client.pendingNotificationRequestIdentifiers()
        let samples = fetchRecentSamples(referenceDate: now, calendar: calendar)
        let todaySamples = samples.filter { calendar.isDate($0.timestamp, inSameDayAs: now) }
        let habitProfile = HabitLearningEngine.analyze(logs: samples, referenceDate: now, calendar: calendar)

        let dailyGoalMl = HydroWidgetStore.effectiveDailyGoalMl(
            userDefaults: defaults,
            referenceDate: now,
            calendar: calendar
        )
        let dispatchesToday = ReminderPreferencesStore.dispatchesToday(
            referenceDate: now,
            calendar: calendar,
            from: defaults
        )

        let plan = ReminderEngine.evaluate(
            configuration: configuration,
            authorization: authState,
            todayLogs: todaySamples,
            dailyGoalMl: dailyGoalMl,
            habitProfile: habitProfile,
            dispatchedDatesToday: dispatchesToday,
            pendingIdentifiers: pendingIDs,
            now: now,
            calendar: calendar,
            locale: locale
        )

        // Always clear managed Hydro identifiers before adding new requests to prevent duplicates.
        client.removePendingNotificationRequests(withIdentifiers: plan.identifiersToCancel)

        if !plan.shouldCancelAllPending {
            for planned in plan.scheduledReminders {
                let request = buildNotificationRequest(from: planned, calendar: calendar)
                try? await client.add(request)
            }
        }

        lastPlan = plan
        return plan
    }

    /// Requests user permission if needed, enables reminders when granted, and runs scheduling.
    @discardableResult
    func requestAuthorizationAndEnable(now: Date = .now) async -> Bool {
        let current = await client.authorizationStatus()
        let granted: Bool

        switch current {
        case .authorized, .provisional, .ephemeral:
            granted = true
        case .notDetermined:
            granted = (try? await client.requestAuthorization(options: [.alert, .sound])) ?? false
        case .denied:
            granted = false
        @unknown default:
            granted = false
        }

        var updated = ReminderPreferencesStore.load(from: defaults)
        updated.isEnabled = granted
        ReminderPreferencesStore.save(updated, to: defaults)
        configuration = updated

        await evaluateAndSchedule(now: now)
        return granted
    }

    /// Saves updated `ReminderConfiguration` and re-evaluates scheduled notifications immediately.
    func updateConfiguration(_ newConfig: ReminderConfiguration, now: Date = .now) async {
        ReminderPreferencesStore.save(newConfig, to: defaults)
        configuration = newConfig
        await evaluateAndSchedule(now: now)
    }

    /// Snoozes upcoming reminders for `minutes` (defaults to configured `snoozeDurationMinutes`).
    func snooze(minutes: Int? = nil, now: Date = .now) async {
        var updated = ReminderPreferencesStore.load(from: defaults)
        let duration = minutes ?? updated.snoozeDurationMinutes
        updated.snoozedUntil = now.addingTimeInterval(TimeInterval(max(5, duration)) * 60.0)
        await updateConfiguration(updated, now: now)
    }

    /// Temporarily pauses reminders for `hours`.
    func pauseForHours(_ hours: Int, now: Date = .now) async {
        var updated = ReminderPreferencesStore.load(from: defaults)
        updated.pausedUntil = now.addingTimeInterval(TimeInterval(max(1, hours)) * 3600.0)
        await updateConfiguration(updated, now: now)
    }

    /// Pauses reminders until the next calendar day's `startHour`.
    func pauseForToday(now: Date = .now, calendar: Calendar = .current) async {
        var updated = ReminderPreferencesStore.load(from: defaults)
        let todayStart = calendar.startOfDay(for: now)
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart.addingTimeInterval(86400)
        let clampedStart = ReminderScheduler.clampHour(updated.startHour)
        let resumeDate = calendar.date(bySettingHour: clampedStart, minute: 0, second: 0, of: tomorrowStart) ?? tomorrowStart
        updated.pausedUntil = resumeDate
        await updateConfiguration(updated, now: now)
    }

    /// Clears snooze/pause overrides and resumes scheduling immediately.
    func resumeReminders(now: Date = .now) async {
        var updated = ReminderPreferencesStore.load(from: defaults)
        updated.snoozedUntil = nil
        updated.pausedUntil = nil
        await updateConfiguration(updated, now: now)
    }

    /// Handles an interactive notification action identifier (`+250 ml`, `Snooze`, `Pause today`).
    func handleNotificationAction(identifier: String, now: Date = .now) async {
        switch identifier {
        case Self.actionLog250Identifier:
            if let hydrationService {
                let glassContainer = hydrationService.fetchContainers(activeOnly: false).first {
                    $0.persistenceKey.caseInsensitiveCompare(ContainerPreset.glass.rawValue) == .orderedSame
                }
                _ = try? hydrationService.addLog(
                    amountMl: 250.0,
                    containerType: ContainerPreset.glass.rawValue,
                    timestamp: now,
                    source: .notificationAction,
                    container: glassContainer
                )
            }
            await evaluateAndSchedule(now: now)

        case Self.actionSnoozeIdentifier:
            await snooze(now: now)

        case Self.actionPauseTodayIdentifier:
            await pauseForToday(now: now)

        default:
            await evaluateAndSchedule(now: now)
        }
    }

    // MARK: - Helpers

    private func buildNotificationRequest(
        from planned: PlannedReminder,
        calendar: Calendar
    ) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = planned.title
        content.body = planned.body
        content.sound = .default
        content.categoryIdentifier = Self.categoryIdentifier

        let components = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: planned.fireDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(
            identifier: planned.identifier,
            content: content,
            trigger: trigger
        )
    }

    private func fetchRecentSamples(referenceDate: Date, calendar: Calendar) -> [HydrationLogSample] {
        guard let modelContainer else { return [] }
        let todayStart = calendar.startOfDay(for: referenceDate)
        let lookbackStart = calendar.date(byAdding: .day, value: -60, to: todayStart) ?? todayStart
        let descriptor = FetchDescriptor<WaterLog>(
            predicate: #Predicate<WaterLog> { $0.timestamp >= lookbackStart },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        let logs = (try? modelContainer.mainContext.fetch(descriptor)) ?? []
        return logs.map(HydrationLogSample.init(from:))
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension ReminderNotificationManager: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let deliveryDate = notification.date
        Task { @MainActor in
            ReminderPreferencesStore.recordDispatch(deliveryDate, to: self.defaults)
            await self.evaluateAndSchedule()
        }
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let actionID = response.actionIdentifier
        let deliveryDate = response.notification.date
        nonisolated(unsafe) let finish = completionHandler
        Task { @MainActor in
            ReminderPreferencesStore.recordDispatch(deliveryDate, to: self.defaults)
            await self.handleNotificationAction(identifier: actionID)
            finish()
        }
    }
}
