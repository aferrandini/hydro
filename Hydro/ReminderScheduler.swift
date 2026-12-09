import Foundation
import UserNotifications

/// Manages configurable hourly hydration reminders via `UNUserNotificationCenter`.
enum ReminderScheduler {
    static let defaultStartHour = 8
    static let defaultEndHour = 22
    static let identifierPrefix = "hydro.hydration.reminder."

    /// Computes the ordered list of hours (`0...23`) to notify for a given window.
    /// Supports both daytime ranges (e.g. `8...22`) and overnight wrap-around ranges (e.g. `22...6`).
    static func scheduledHours(from startHour: Int, to endHour: Int) -> [Int] {
        let start = clampHour(startHour)
        let end = clampHour(endHour)

        if start <= end {
            return Array(start...end)
        } else {
            return Array(start...23) + Array(0...end)
        }
    }

    /// Clamps any hour value into the valid `0...23` 24-hour range.
    static func clampHour(_ hour: Int) -> Int {
        min(23, max(0, hour))
    }

    /// Formats a 24-hour integer (`0...23`) as `"HH:00"` (e.g. `"08:00"`, `"22:00"`).
    static func formattedHour(_ hour: Int) -> String {
        let clamped = clampHour(hour)
        return String(format: "%02d:00", clamped)
    }

    /// Returns the deterministic notification request identifier for a given hour.
    static func notificationIdentifier(forHour hour: Int) -> String {
        "\(identifierPrefix)\(clampHour(hour))"
    }

    /// All possible reminder identifiers (`0...23`) for clean cancellation without touching unrelated requests.
    static var allReminderIdentifiers: [String] {
        (0...23).map { notificationIdentifier(forHour: $0) }
    }

    /// Builds repeating calendar notification requests for every hour in the configured window.
    static func buildNotificationRequests(
        startHour: Int,
        endHour: Int,
        locale: Locale? = nil
    ) -> [UNNotificationRequest] {
        let hours = scheduledHours(from: startHour, to: endHour)
        let title = L10n.string("Time to Hydrate 💧", locale: locale)
        let body = L10n.string("Have a glass of water to stay on track with your daily goal.", locale: locale)

        return hours.map { hour in
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default

            var dateComponents = DateComponents()
            dateComponents.hour = hour
            dateComponents.minute = 0

            let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
            return UNNotificationRequest(
                identifier: notificationIdentifier(forHour: hour),
                content: content,
                trigger: trigger
            )
        }
    }

    // MARK: - UNUserNotificationCenter Integration

    /// Returns the current system authorization status, or `.notDetermined` if no app bundle is present.
    static func authorizationStatus() async -> UNAuthorizationStatus {
        guard Bundle.main.bundleIdentifier != nil else { return .notDetermined }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }

    /// Requests notification authorization if needed and schedules hourly reminders when authorized.
    @discardableResult
    static func requestAuthorizationAndSchedule(startHour: Int, endHour: Int) async -> Bool {
        guard Bundle.main.bundleIdentifier != nil else { return false }
        let center = UNUserNotificationCenter.current()
        let currentStatus = await authorizationStatus()

        let granted: Bool
        switch currentStatus {
        case .authorized, .provisional, .ephemeral:
            granted = true
        case .notDetermined:
            granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        case .denied:
            granted = false
        @unknown default:
            granted = false
        }

        if granted {
            await scheduleReminders(startHour: startHour, endHour: endHour)
        } else {
            await cancelAllReminders()
        }
        return granted
    }

    /// Synchronizes scheduled hourly reminders with the user's preferences and current permission state.
    static func syncReminders(enabled: Bool, startHour: Int, endHour: Int) async {
        guard Bundle.main.bundleIdentifier != nil else { return }
        guard enabled else {
            await cancelAllReminders()
            return
        }

        let status = await authorizationStatus()
        switch status {
        case .authorized, .provisional, .ephemeral:
            await scheduleReminders(startHour: startHour, endHour: endHour)
        case .notDetermined, .denied:
            break
        @unknown default:
            break
        }
    }

    /// Replaces any existing Hydro reminder notifications with the current window requests.
    static func scheduleReminders(startHour: Int, endHour: Int) async {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: allReminderIdentifiers)

        let requests = buildNotificationRequests(startHour: startHour, endHour: endHour)
        for request in requests {
            try? await center.add(request)
        }
    }

    /// Cancels all pending Hydro hourly reminder notifications.
    static func cancelAllReminders() async {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: allReminderIdentifiers)
    }
}
