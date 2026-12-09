import Testing
import Foundation
import UserNotifications
@testable import Hydro

@Suite("Hourly Reminder Scheduler Tests")
struct ReminderSchedulerTests {

    @Test("Default reminder window spans 08:00 through 22:00 inclusive")
    func defaultWindowHours() {
        #expect(ReminderScheduler.defaultStartHour == 8)
        #expect(ReminderScheduler.defaultEndHour == 22)

        let hours = ReminderScheduler.scheduledHours(
            from: ReminderScheduler.defaultStartHour,
            to: ReminderScheduler.defaultEndHour
        )
        #expect(hours == Array(8...22))
        #expect(hours.count == 15)
        #expect(hours.first == 8)
        #expect(hours.last == 22)
    }

    @Test("Single-hour and custom daytime ranges compute expected hours")
    func customDaytimeAndSingleHour() {
        #expect(ReminderScheduler.scheduledHours(from: 9, to: 12) == [9, 10, 11, 12])
        #expect(ReminderScheduler.scheduledHours(from: 10, to: 10) == [10])
    }

    @Test("Overnight wrap-around schedule crosses midnight properly")
    func overnightWrapAround() {
        let hours = ReminderScheduler.scheduledHours(from: 22, to: 2)
        #expect(hours == [22, 23, 0, 1, 2])
    }

    @Test("Out-of-bounds hours clamp safely to 0...23 and format as HH:00")
    func clampingAndFormatting() {
        #expect(ReminderScheduler.clampHour(-3) == 0)
        #expect(ReminderScheduler.clampHour(27) == 23)
        #expect(ReminderScheduler.formattedHour(8) == "08:00")
        #expect(ReminderScheduler.formattedHour(22) == "22:00")
        #expect(ReminderScheduler.formattedHour(0) == "00:00")
        #expect(ReminderScheduler.notificationIdentifier(forHour: 8) == "hydro.hydration.reminder.8")
        #expect(ReminderScheduler.allReminderIdentifiers.count == 24)
    }

    @Test("Notification requests build localized calendar triggers on the hour")
    func notificationRequestsBuildCorrectly() {
        let spanish = Locale(identifier: "es")
        let requests = ReminderScheduler.buildNotificationRequests(
            startHour: 8,
            endHour: 22,
            locale: spanish
        )

        #expect(requests.count == 15)
        #expect(requests.first?.identifier == "hydro.hydration.reminder.8")
        #expect(requests.last?.identifier == "hydro.hydration.reminder.22")
        #expect(requests.first?.content.title == "Hora de hidratarse 💧")
        #expect(requests.first?.content.body == "Toma un vaso de agua para seguir al día con tu objetivo diario.")

        let trigger = requests.first?.trigger as? UNCalendarNotificationTrigger
        #expect(trigger?.repeats == true)
        #expect(trigger?.dateComponents.hour == 8)
        #expect(trigger?.dateComponents.minute == 0)
    }
}
