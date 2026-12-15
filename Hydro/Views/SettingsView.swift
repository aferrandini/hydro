import SwiftUI
import SwiftData
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

/// Application settings view organized into clean HIG sections for daily goals, schedules,
/// adaptive reminders, containers, local intelligence, integrations, privacy, and data management.
struct SettingsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var hydrationService: HydrationService
    @EnvironmentObject private var adaptiveGoalCoordinator: AdaptiveGoalCoordinator
    @EnvironmentObject private var cloudKitSync: CloudKitSyncService
    @ObservedObject private var reminderManager = ReminderNotificationManager.shared
    @ObservedObject private var watchSyncManager = WatchSyncManager.shared
    @ObservedObject private var healthKitService = HealthKitService.shared

    @AppStorage("dailyGoalMl") private var dailyGoalMl: Double = 2000.0
    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue
    @AppStorage("reminderStartHour") private var reminderStartHour: Int = ReminderScheduler.defaultStartHour
    @AppStorage("reminderEndHour") private var reminderEndHour: Int = ReminderScheduler.defaultEndHour
    @AppStorage("smartInsightsEnabled") private var smartInsightsEnabled: Bool = true

    @Query private var allLogs: [WaterLog]
    @Query(sort: \CustomContainer.sortOrder, order: .forward)
    private var containers: [CustomContainer]

    @State private var showingClearAlert = false
    @State private var clearFeedbackTrigger = 0
    @State private var showStandardMeasurements = false

    private let goalPresets: [Double] = [1500, 2000, 2500, 3000]

    private var appVersionDisplay: String {
        let info = Bundle.main.infoDictionary
        let shortVersion = info?["CFBundleShortVersionString"] as? String ?? "2.0"
        let buildNumber = info?["CFBundleVersion"] as? String ?? "1"
        return L10n.string("\(shortVersion) (Build \(buildNumber))")
    }

    private var habitProfile: HabitProfile {
        let samples = allLogs.map(HydrationLogSample.init(from:))
        return HabitLearningEngine.analyze(logs: samples, referenceDate: .now)
    }

    private var hasWidgetSnapshot: Bool {
        HydroWidgetStore.sharedDefaults().data(forKey: HydroWidgetStore.snapshotKey) != nil
    }

    private var widgetSnapshot: HydroWidgetSnapshot {
        HydroWidgetStore.loadSnapshot()
    }

    var body: some View {
        NavigationStack {
            Form {
                // 1. Daily Goal
                dailyGoalSection

                // 2. Schedules
                schedulesSection

                // 3. Reminders
                remindersSection

                // 4. Containers
                containersSection

                // 5. Intelligence
                intelligenceSection

                // 6. Integrations
                integrationsSection

                // 7. Privacy
                privacySection

                // 8. Data Management
                dataManagementSection
            }
            .navigationTitle(L10n.string("Settings"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
            .alert(L10n.string("Clear All Hydration Logs?"), isPresented: $showingClearAlert) {
                Button(L10n.string("Cancel"), role: .cancel) {}
                Button(L10n.string("Delete All"), role: .destructive) {
                    clearAllLogs()
                }
            } message: {
                Text(L10n.string("Are you sure you want to delete all \(allLogs.count) recorded hydration logs? This action is permanent and cannot be undone."))
            }
            .sensoryFeedback(.success, trigger: clearFeedbackTrigger)
            .task {
                await reminderManager.evaluateAndSchedule()
                await healthKitService.refreshAuthorizationStatus()
                await adaptiveGoalCoordinator.refreshPermissionsOnly()
                if cloudKitSync.isEnabled {
                    await cloudKitSync.refreshAccountState()
                }
            }
            .onChange(of: dailyGoalMl) { _, newGoal in
                adaptiveGoalCoordinator.recomputeForBaseGoalChange()
                hydrationService.refreshWidgetSnapshot(dailyGoalMl: adaptiveGoalCoordinator.evaluation.effectiveGoalMl)
                watchSyncManager.syncGoalUpdate(newGoal)
                Task {
                    await reminderManager.evaluateAndSchedule()
                }
            }
            .onChange(of: preferredVolumeUnitRaw) { _, newRaw in
                if let preference = VolumeUnitPreference(rawValue: newRaw) {
                    HydroWidgetStore.setPreferredVolumeUnit(preference)
                    watchSyncManager.syncPreferredVolumeUnit(newRaw)
                }
            }
            .onChange(of: reminderStartHour) { _, _ in
                syncActiveWindowToReminders()
            }
            .onChange(of: reminderEndHour) { _, _ in
                syncActiveWindowToReminders()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    Task {
                        await reminderManager.evaluateAndSchedule()
                        await healthKitService.refreshAuthorizationStatus()
                        await adaptiveGoalCoordinator.refreshPermissionsOnly()
                    }
                }
            }
        }
    }

    // MARK: - 1. Daily Goal

    private var volumeUnitPreference: VolumeUnitPreference {
        VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
    }

    private var goalBounds: HydrationVolumeFormatter.InputBounds {
        HydrationVolumeFormatter.dailyGoalInputBounds(preference: volumeUnitPreference)
    }

    private var goalInputUnit: IntakeInputUnit {
        HydrationVolumeFormatter.resolveInputUnit(preference: volumeUnitPreference)
    }

    private var goalInputBinding: Binding<Double> {
        Binding(
            get: {
                HydrationVolumeFormatter.dailyGoalInputValue(fromMl: dailyGoalMl, preference: volumeUnitPreference)
            },
            set: { newValue in
                dailyGoalMl = HydrationVolumeFormatter.dailyGoalMl(fromInputValue: newValue, preference: volumeUnitPreference)
            }
        )
    }

    private var activeGoalPresets: [Double] {
        HydrationVolumeFormatter.dailyGoalPresetsMl(preference: volumeUnitPreference)
    }

    private var dailyGoalSection: some View {
        Section {
            Picker(selection: $preferredVolumeUnitRaw) {
                ForEach(VolumeUnitPreference.allCases) { option in
                    Text(option.localizedTitle).tag(option.rawValue)
                }
            } label: {
                Label {
                    Text(L10n.string("Volume Unit"))
                } icon: {
                    Image(systemName: "ruler")
                        .foregroundStyle(Color.hydroBlue)
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(L10n.string("Target Amount"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text(HydrationVolumeFormatter.format(amountMl: dailyGoalMl, preference: volumeUnitPreference))
                        .font(.title2.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(Color.blue)
                }

                Slider(
                    value: goalInputBinding,
                    in: goalBounds.range,
                    step: goalBounds.step
                ) {
                    Text(L10n.string("Daily Goal"))
                } minimumValueLabel: {
                    Text(HydrationVolumeFormatter.formatInputNumber(goalBounds.range.lowerBound, inputUnit: goalInputUnit))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Text(HydrationVolumeFormatter.formatInputNumber(goalBounds.range.upperBound, inputUnit: goalInputUnit))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .tint(.blue)
                .accessibilityLabel(L10n.string("Daily hydration goal"))
                .accessibilityValue(HydrationVolumeFormatter.accessibleVolume(amountMl: dailyGoalMl, preference: volumeUnitPreference))

                Stepper(
                    L10n.string("Fine Adjustment"),
                    value: goalInputBinding,
                    in: goalBounds.range,
                    step: goalBounds.step
                )

                // Preset chips (>= 44pt tap height)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(activeGoalPresets, id: \.self) { preset in
                            let isSelected = abs(dailyGoalMl - preset) < 5.0
                            Button {
                                dailyGoalMl = preset
                            } label: {
                                Text(HydrationVolumeFormatter.format(amountMl: preset, preference: volumeUnitPreference))
                                    .font(.footnote.weight(.semibold))
                                    .fontDesign(.rounded)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(
                                        Capsule()
                                            .fill(isSelected ? Color.blue : Color.tertiaryAppFill)
                                    )
                                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text(L10n.string("Daily Goal"))
        } footer: {
            Text(L10n.string("The recommended daily water intake is approximately 2,000 ml for adults, varying with activity level and climate."))
        }
    }

    // MARK: - 2. Schedules

    private var schedulesSection: some View {
        Section {
            Picker(selection: $reminderStartHour) {
                ForEach(0..<24, id: \.self) { hour in
                    Text(ReminderScheduler.formattedHour(hour)).tag(hour)
                }
            } label: {
                Label {
                    Text(L10n.string("Day Starts"))
                } icon: {
                    Image(systemName: "sunrise.fill")
                        .foregroundStyle(.orange)
                }
            }

            Picker(selection: $reminderEndHour) {
                ForEach(0..<24, id: \.self) { hour in
                    Text(ReminderScheduler.formattedHour(hour)).tag(hour)
                }
            } label: {
                Label {
                    Text(L10n.string("Day Ends"))
                } icon: {
                    Image(systemName: "moon.stars.fill")
                        .foregroundStyle(.indigo)
                }
            }
        } header: {
            Text(L10n.string("Schedules"))
        } footer: {
            Text(L10n.string("Defines your active hydration window used by both Today's pace guidance and reminder quiet hours."))
        }
    }

    // MARK: - 3. Reminders

    @AppStorage("remindersEnabled") private var remindersEnabledStorage: Bool = false

    private var remindersEnabledProxy: Bool {
        remindersEnabledStorage
    }

    private var remindersEnabledBinding: Binding<Bool> {
        Binding(
            get: { remindersEnabledStorage },
            set: { newValue in
                remindersEnabledStorage = newValue
                Task {
                    await handleRemindersToggle(enabled: newValue)
                }
            }
        )
    }

    private var remindersSection: some View {
        Section {
            Toggle(isOn: remindersEnabledBinding) {
                Label {
                    Text(L10n.string("Hourly Reminders"))
                } icon: {
                    Image(systemName: "bell.badge.fill")
                        .foregroundStyle(Color.blue)
                }
            }
            .tint(.blue)

            NavigationLink {
                ReminderSettingsView()
            } label: {
                HStack {
                    Text(L10n.string("Schedule & Rules"))
                    Spacer()
                    Text(reminderSummaryChip)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if remindersEnabledStorage && reminderManager.authorizationStatus == .denied {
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
            }
        } header: {
            Text(L10n.string("Reminders"))
        } footer: {
            Text(reminderFooterText)
        }
    }

    // MARK: - 4. Containers

    private var containersSection: some View {
        Section {
            NavigationLink {
                ContainersManagementView()
            } label: {
                HStack {
                    Label {
                        Text(L10n.string("Manage Containers"))
                    } icon: {
                        Image(systemName: "cup.and.saucer.fill")
                            .foregroundStyle(Color.blue)
                    }

                    Spacer()

                    let activeCount = containers.filter(\.isActive).count
                    Text("\(activeCount)")
                        .foregroundStyle(.secondary)
                }
            }

            DisclosureGroup(L10n.string("Standard Measurements"), isExpanded: $showStandardMeasurements) {
                containerInfoRow(
                    name: ContainerPreset.glass.localizedName,
                    volume: HydrationVolumeFormatter.format(amountMl: 250, preference: volumeUnitPreference),
                    icon: "drop.fill",
                    desc: L10n.string("Standard drinking cup")
                )
                containerInfoRow(
                    name: ContainerPreset.bottle.localizedName,
                    volume: HydrationVolumeFormatter.format(amountMl: 500, preference: volumeUnitPreference),
                    icon: "waterbottle.fill",
                    desc: L10n.string("Standard reusable bottle")
                )
                containerInfoRow(
                    name: ContainerPreset.flask.localizedName,
                    volume: HydrationVolumeFormatter.format(amountMl: 750, preference: volumeUnitPreference),
                    icon: "flask.fill",
                    desc: L10n.string("Large sports bottle")
                )
                containerInfoRow(
                    name: ContainerPreset.mug.localizedName,
                    volume: HydrationVolumeFormatter.format(amountMl: 350, preference: volumeUnitPreference),
                    icon: "mug.fill",
                    desc: L10n.string("Coffee / tea mug")
                )
            }
        } header: {
            Text(L10n.string("Containers"))
        } footer: {
            Text(L10n.string("Customize quick-add buttons with your own containers, volumes, icons, and colors."))
        }
    }

    // MARK: - 5. Intelligence

    private var intelligenceSection: some View {
        Section {
            Toggle(isOn: $smartInsightsEnabled.animation(.easeInOut(duration: 0.2))) {
                Label {
                    Text(L10n.string("Smart Hydration Insights"))
                } icon: {
                    Image(systemName: "sparkles")
                        .foregroundStyle(Color.hydroTeal)
                }
            }
            .tint(.blue)

            if smartInsightsEnabled {
                NavigationLink {
                    HabitLearningInfoView(habitProfile: habitProfile)
                } label: {
                    HStack {
                        Label {
                            Text(L10n.string("How Learning Works"))
                        } icon: {
                            Image(systemName: "brain.head.profile")
                                .foregroundStyle(Color.hydroBlue)
                        }
                        Spacer()
                        Text(habitProfile.confidence.localizedLabel)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }

            NavigationLink {
                AdaptiveGoalSettingsView()
            } label: {
                HStack {
                    Label {
                        Text(L10n.string("Adaptive Daily Goal"))
                    } icon: {
                        Image(systemName: "flame.fill")
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Text(adaptiveGoalStatusLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }

            HStack {
                Text(L10n.string("Habit Learning"))
                Spacer()
                Text(habitStatusDescription)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }

            if habitProfile.hasSufficientData && !habitProfile.peakHours.isEmpty {
                HStack {
                    Text(L10n.string("Learned Peak Hours"))
                    Spacer()
                    Text(
                        habitProfile.peakHours
                            .sorted()
                            .prefix(3)
                            .map { ReminderScheduler.formattedHour($0) }
                            .joined(separator: ", ")
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(L10n.string("Intelligence"))
        } footer: {
            Text(L10n.string("Pace insights and habit detection run purely on-device from your logged entries."))
        }
    }

    // MARK: - 6. Integrations

    private var integrationsSection: some View {
        Section {
            // Home Screen Widget (Real App Group snapshot check)
            HStack {
                Label {
                    Text(L10n.string("Home Screen Widget"))
                } icon: {
                    Image(systemName: "rectangle.3.group.fill")
                        .foregroundStyle(Color.hydroBlue)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(hasWidgetSnapshot ? L10n.string("Active") : L10n.string("Ready"))
                        .font(.subheadline)
                        .foregroundStyle(hasWidgetSnapshot ? .green : .secondary)
                    if hasWidgetSnapshot {
                        Text(widgetSnapshot.updatedAt.formatted(date: .omitted, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // Apple Watch (Real WCSession status via WatchSyncManager)
            HStack {
                Label {
                    Text(L10n.string("Apple Watch"))
                } icon: {
                    Image(systemName: "applewatch")
                        .foregroundStyle(Color.hydroCyan)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(watchStatusTitle)
                        .font(.subheadline)
                        .foregroundStyle(watchStatusColor)
                    if watchSyncManager.pendingOperationsCount > 0 {
                        Text(L10n.string("\(watchSyncManager.pendingOperationsCount) pending"))
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    } else if let lastSync = watchSyncManager.lastSyncDate {
                        Text(lastSync.formatted(date: .omitted, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // Apple Health (Opt-in HealthKit integration)
            NavigationLink {
                HealthKitSettingsView()
            } label: {
                HStack {
                    Label {
                        Text(L10n.string("Apple Health"))
                    } icon: {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.pink)
                    }
                    Spacer()
                    Text(healthKitStatusLabel)
                        .font(.subheadline)
                        .foregroundStyle(healthKitStatusColor)
                }
            }

            // iCloud Sync (Opt-in CloudKit)
            NavigationLink {
                DataBackupView()
            } label: {
                HStack {
                    Label {
                        Text(L10n.string("iCloud Sync"))
                    } icon: {
                        Image(systemName: "icloud.fill")
                            .foregroundStyle(Color.hydroBlue)
                    }
                    Spacer()
                    Text(iCloudStatusLabel)
                        .font(.subheadline)
                        .foregroundStyle(iCloudStatusColor)
                }
            }

            HStack {
                Label {
                    Text(L10n.string("Siri & Shortcuts"))
                } icon: {
                    Image(systemName: "mic.fill")
                        .foregroundStyle(.purple)
                }
                Spacer()
                Text(siriShortcutsStatusLabel)
                    .font(.subheadline)
                    .foregroundStyle(.green)
            }
        } header: {
            Text(L10n.string("Integrations"))
        } footer: {
            Text(L10n.string("Shows live connection state for your Home Screen Widget, Apple Watch companion, and Siri voice shortcuts."))
        }
    }

    // MARK: - 7. Privacy

    private var privacySection: some View {
        Section {
            HStack {
                Label {
                    Text(L10n.string("Data Storage"))
                } icon: {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(.green)
                }
                Spacer()
                Text(L10n.string("100% On-Device"))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text(L10n.string("External Analytics"))
                Spacer()
                Text(L10n.string("None"))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text(L10n.string("Notification Permission"))
                Spacer()
                Text(notificationStatusLabel)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.string("Privacy"))
        } footer: {
            Text(L10n.string("All hydration logs remain stored locally in SwiftData on your device with zero external servers or tracking."))
        }
    }

    // MARK: - 8. Data Management

    private var dataManagementSection: some View {
        Section {
            HStack {
                Text(L10n.string("Total Entries Stored"))
                Spacer()
                Text("\(allLogs.count)")
                    .foregroundStyle(.secondary)
            }

            NavigationLink {
                DataBackupView()
            } label: {
                Label {
                    Text(L10n.string("Export & Backup"))
                } icon: {
                    Image(systemName: "externaldrive.badge.icloud")
                        .foregroundStyle(Color.hydroBlue)
                }
            }

            Button(role: .destructive) {
                showingClearAlert = true
            } label: {
                HStack {
                    Image(systemName: "trash")
                    Text(L10n.string("Clear All Data"))
                }
                .foregroundStyle(.red)
            }
            .disabled(allLogs.isEmpty)

            HStack {
                Text(L10n.string("Version"))
                Spacer()
                Text(appVersionDisplay)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.string("Data Management"))
        } footer: {
            Text(L10n.string("Clearing all data permanently removes all water logs from your device. This action cannot be undone."))
        }
    }

    // MARK: - Computed Helpers

    private var reminderSummaryChip: String {
        let modeText = reminderManager.configuration.mode.localizedTitle
        let start = ReminderScheduler.formattedHour(reminderStartHour)
        let end = ReminderScheduler.formattedHour(reminderEndHour)
        return "\(modeText) · \(start)–\(end)"
    }

    private var reminderFooterText: String {
        guard remindersEnabledStorage else {
            return L10n.string("Receive adaptive reminders tailored to your hydration pace within your active schedule.")
        }
        if reminderManager.authorizationStatus == .denied {
            return L10n.string("Notifications are currently blocked for Hydro. Allow notifications in Settings to receive hourly reminders.")
        }
        if let next = reminderManager.lastPlan?.scheduledReminders.first {
            let timeStr = next.fireDate.formatted(date: .omitted, time: .shortened)
            return L10n.string("Next reminder: \(timeStr)")
        }
        if let reason = reminderManager.lastPlan?.skipReason {
            return reason.localizedDescription
        }
        return L10n.string("Receive adaptive reminders tailored to your hydration pace within your active schedule.")
    }

    private var habitStatusDescription: String {
        if habitProfile.hasSufficientData {
            return habitProfile.confidence.localizedLabel
        }
        let targetDays = HabitAnalysisConfig.default.minActiveDays
        return L10n.string("Collecting data (\(habitProfile.activeDaysCount)/\(targetDays) days)")
    }

    private var siriShortcutsStatusLabel: String {
        #if canImport(AppIntents)
        let count = HydroShortcutsProvider.appShortcuts.count
        return L10n.string("\(count) Shortcuts Active")
        #else
        return L10n.string("Ready")
        #endif
    }

    private var healthKitStatusLabel: String {
        if !healthKitService.authorizationSummary.isAvailable {
            return L10n.string("Unavailable")
        }
        if !healthKitService.isHealthKitEnabled {
            return L10n.string("Off")
        }
        switch healthKitService.authorizationSummary.writeStatus {
        case .authorized:
            return L10n.string("Active")
        case .denied:
            return L10n.string("Denied")
        case .notDetermined:
            return L10n.string("Not Requested")
        case .unavailable:
            return L10n.string("Unavailable")
        }
    }

    private var healthKitStatusColor: Color {
        guard healthKitService.isHealthKitEnabled else { return .secondary }
        switch healthKitService.authorizationSummary.writeStatus {
        case .authorized:
            return .green
        case .denied:
            return .orange
        case .notDetermined, .unavailable:
            return .secondary
        }
    }

    private var iCloudStatusLabel: String {
        if !cloudKitSync.isEnabled {
            return L10n.string("Off")
        }
        if cloudKitSync.requiresRestartToApply {
            return L10n.string("Restart Required")
        }
        if cloudKitSync.didFallbackToLocalStore {
            return L10n.string("Local Fallback")
        }
        return cloudKitSync.accountState.localizedLabel
    }

    private var iCloudStatusColor: Color {
        if !cloudKitSync.isEnabled {
            return .secondary
        }
        if cloudKitSync.requiresRestartToApply || cloudKitSync.didFallbackToLocalStore {
            return .orange
        }
        return cloudKitSync.accountState == .available ? .green : .orange
    }

    private var adaptiveGoalStatusLabel: String {
        let eval = adaptiveGoalCoordinator.evaluation
        if eval.isAppliedToday && eval.appliedAdjustmentMl > 0 {
            return "+\(Int(eval.appliedAdjustmentMl)) ml"
        }
        if adaptiveGoalCoordinator.config.hasAnySignalEnabled {
            return L10n.string("Enabled")
        }
        return L10n.string("Off")
    }

    private var watchStatusTitle: String {
        if watchSyncManager.isReachable {
            return L10n.string("Connected")
        } else if watchSyncManager.isCompanionAvailable {
            return L10n.string("Paired")
        } else if watchSyncManager.isActivated {
            return L10n.string("Not Paired")
        }
        return L10n.string("Inactive")
    }

    private var watchStatusColor: Color {
        if watchSyncManager.isReachable {
            return .green
        } else if watchSyncManager.isCompanionAvailable {
            return .hydroBlue
        }
        return .secondary
    }

    private var notificationStatusLabel: String {
        switch reminderManager.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return L10n.string("Allowed")
        case .denied:
            return L10n.string("Denied")
        case .notDetermined:
            return L10n.string("Not Requested")
        @unknown default:
            return L10n.string("Unknown")
        }
    }

    private func containerInfoRow(name: String, volume: String, icon: String, desc: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(Color.blue)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.subheadline)
                    .fontWeight(.medium)
                Text(desc)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(volume)
                .font(.subheadline.weight(.semibold))
                .fontDesign(.rounded)
                .foregroundStyle(.secondary)
        }
    }

    private func clearAllLogs() {
        try? hydrationService.clearAllLogs()
        clearFeedbackTrigger += 1
    }

    private func syncActiveWindowToReminders() {
        Task {
            var config = reminderManager.configuration
            config.startHour = reminderStartHour
            config.endHour = reminderEndHour
            await reminderManager.updateConfiguration(config)
        }
    }

    private func handleRemindersToggle(enabled: Bool) async {
        if enabled {
            let granted = await reminderManager.requestAuthorizationAndEnable()
            if !granted && reminderManager.authorizationStatus == .denied {
                remindersEnabledStorage = false
            }
        } else {
            var config = reminderManager.configuration
            config.isEnabled = false
            await reminderManager.updateConfiguration(config)
        }
    }
}

#Preview {
    let container = try! HydroModelContainerFactory.makeContainer(inMemory: true)
    let service = HydrationService(modelContext: container.mainContext, watchSyncManager: nil)
    return SettingsView()
        .modelContainer(container)
        .environmentObject(service)
        .environmentObject(AdaptiveGoalCoordinator.shared)
        .environmentObject(CloudKitSyncService.shared)
}
