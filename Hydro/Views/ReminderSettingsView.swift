import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Detailed configuration screen for Hydro's adaptive Smart / Manual hydration reminders.
struct ReminderSettingsView: View {
    @ObservedObject private var reminderManager = ReminderNotificationManager.shared

    @State private var config: ReminderConfiguration = ReminderPreferencesStore.load()

    private let intervalOptions = [30, 45, 60, 90, 120, 180]
    private let snoozeOptions = [15, 30, 45, 60]

    private var orderedWeekdays: [(weekday: Int, symbol: String)] {
        let calendar = Calendar.current
        let symbols = calendar.veryShortWeekdaySymbols
        let first = calendar.firstWeekday // 1 = Sun, 2 = Mon
        return (0..<7).map { offset in
            let weekday = ((first - 1 + offset) % 7) + 1
            let symbol = symbols[weekday - 1]
            return (weekday: weekday, symbol: symbol)
        }
    }

    var body: some View {
        Form {
            // Master Toggle & Mode
            Section {
                Toggle(isOn: $config.isEnabled) {
                    Label {
                        Text(L10n.string("Hourly Reminders"))
                    } icon: {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(Color.hydroBlue)
                    }
                }
                .tint(.blue)
                .onChange(of: config.isEnabled) { _, enabled in
                    if enabled {
                        Task {
                            let granted = await reminderManager.requestAuthorizationAndEnable()
                            config = reminderManager.configuration
                            if !granted && reminderManager.authorizationStatus == .denied {
                                config.isEnabled = false
                            }
                        }
                    } else {
                        saveConfig()
                    }
                }

                if config.isEnabled {
                    Picker(L10n.string("Reminder Mode"), selection: $config.mode) {
                        ForEach(ReminderMode.allCases, id: \.self) { mode in
                            Text(mode.localizedTitle)
                                .tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            } header: {
                Text(L10n.string("Mode"))
            } footer: {
                Text(modeFooterText)
            }

            if config.isEnabled {
                // Schedule & Active Weekdays
                Section {
                    Picker(L10n.string("Start Time"), selection: $config.startHour) {
                        ForEach(0..<24, id: \.self) { hour in
                            Text(ReminderScheduler.formattedHour(hour))
                                .tag(hour)
                        }
                    }

                    Picker(L10n.string("End Time"), selection: $config.endHour) {
                        ForEach(0..<24, id: \.self) { hour in
                            Text(ReminderScheduler.formattedHour(hour))
                                .tag(hour)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(L10n.string("Active Days"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 6) {
                            ForEach(orderedWeekdays, id: \.weekday) { item in
                                let isSelected = config.activeWeekdays.contains(item.weekday)
                                Button {
                                    toggleWeekday(item.weekday)
                                } label: {
                                    Text(item.symbol)
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 34)
                                        .background(
                                            Circle()
                                                .fill(isSelected ? Color.hydroBlue : Color.tertiaryAppFill)
                                        )
                                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text(L10n.string("Active Schedule"))
                }

                // Frequency & Limits
                Section {
                    Picker(L10n.string("Minimum Interval"), selection: $config.minimumIntervalMinutes) {
                        ForEach(intervalOptions, id: \.self) { mins in
                            Text(L10n.string("\(mins) min"))
                                .tag(mins)
                        }
                    }

                    Stepper(
                        L10n.string("Max Daily: \(config.maxDailyNotifications)"),
                        value: $config.maxDailyNotifications,
                        in: 1...12
                    )

                    Picker(L10n.string("Snooze Duration"), selection: $config.snoozeDurationMinutes) {
                        ForEach(snoozeOptions, id: \.self) { mins in
                            Text(L10n.string("\(mins) min"))
                                .tag(mins)
                        }
                    }
                } header: {
                    Text(L10n.string("Rules & Limits"))
                } footer: {
                    Text(L10n.string("Hydro avoids duplicate alerts and pauses automatically once your daily goal is met."))
                }

                // Quick Snooze / Pause Controls
                Section {
                    if isSnoozedOrPaused {
                        Button {
                            Task {
                                await reminderManager.resumeReminders()
                                config = reminderManager.configuration
                            }
                        } label: {
                            Label(L10n.string("Resume Reminders"), systemImage: "play.circle.fill")
                                .foregroundStyle(Color.green)
                        }
                    } else {
                        Button {
                            Task {
                                await reminderManager.snooze()
                                config = reminderManager.configuration
                            }
                        } label: {
                            Label(L10n.string("Snooze \(config.snoozeDurationMinutes) min"), systemImage: "clock.arrow.circlepath")
                        }

                        Button {
                            Task {
                                await reminderManager.pauseForHours(4)
                                config = reminderManager.configuration
                            }
                        } label: {
                            Label(L10n.string("Pause for 4 hours"), systemImage: "pause.circle")
                        }

                        Button {
                            Task {
                                await reminderManager.pauseForToday()
                                config = reminderManager.configuration
                            }
                        } label: {
                            Label(L10n.string("Pause for today"), systemImage: "moon.zzz")
                        }
                    }
                } header: {
                    Text(L10n.string("Quick Controls"))
                }

                // Live Preview / Permission Status
                Section {
                    if reminderManager.authorizationStatus == .denied {
                        #if os(iOS)
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label(L10n.string("Enable Notifications in iOS Settings"), systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                        #else
                        Label(L10n.string("Notifications are disabled in System Settings."), systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        #endif
                    } else if let plan = reminderManager.lastPlan {
                        if let next = plan.scheduledReminders.first {
                            HStack {
                                Text(L10n.string("Next Reminder"))
                                Spacer()
                                Text(next.fireDate.formatted(date: .omitted, time: .shortened))
                                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                    .foregroundStyle(Color.hydroBlue)
                            }
                            Text(next.body)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if let reason = plan.skipReason {
                            Text(reason.localizedDescription)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text(L10n.string("Status"))
                }
            }
        }
        .navigationTitle(L10n.string("Reminders"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            config = ReminderPreferencesStore.load()
            Task {
                await reminderManager.evaluateAndSchedule()
                config = reminderManager.configuration
            }
        }
        .onChange(of: config.mode) { _, _ in saveConfig() }
        .onChange(of: config.startHour) { _, _ in saveConfig() }
        .onChange(of: config.endHour) { _, _ in saveConfig() }
        .onChange(of: config.activeWeekdays) { _, _ in saveConfig() }
        .onChange(of: config.minimumIntervalMinutes) { _, _ in saveConfig() }
        .onChange(of: config.maxDailyNotifications) { _, _ in saveConfig() }
        .onChange(of: config.snoozeDurationMinutes) { _, _ in saveConfig() }
    }

    private var isSnoozedOrPaused: Bool {
        let now = Date.now
        if let paused = config.pausedUntil, paused > now { return true }
        if let snoozed = config.snoozedUntil, snoozed > now { return true }
        return false
    }

    private var modeFooterText: String {
        if !config.isEnabled {
            return L10n.string("Enable gentle reminders to support your hydration rhythm without unnecessary interruptions.")
        }
        switch config.mode {
        case .smart:
            return L10n.string("Smart mode adapts to your pace, recent drinks, and daily goal—staying quiet when you're already ahead.")
        case .manual:
            return L10n.string("Manual mode schedules hourly reminders on your chosen days and active hours.")
        }
    }

    private func toggleWeekday(_ weekday: Int) {
        if config.activeWeekdays.contains(weekday) {
            config.activeWeekdays.remove(weekday)
        } else {
            config.activeWeekdays.insert(weekday)
        }
    }

    private func saveConfig() {
        Task {
            await reminderManager.updateConfiguration(config)
        }
    }
}

#Preview {
    NavigationStack {
        ReminderSettingsView()
    }
}
