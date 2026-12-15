import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Privacy-first configuration screen for Workout (HealthKit) and Weather (WeatherKit) adaptive daily goals.
struct AdaptiveGoalSettingsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var coordinator: AdaptiveGoalCoordinator
    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue

    private var volumeUnitPreference: VolumeUnitPreference {
        VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
    }

    private var evaluation: AdaptiveGoalEvaluation {
        coordinator.evaluation
    }

    var body: some View {
        Form {
            summarySection
            workoutSection
            weatherSection
            automationAndFormulaSection
        }
        .navigationTitle(L10n.string("Adaptive Daily Goal"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            await coordinator.refreshPermissionsOnly()
            await coordinator.refreshIfEnabled()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task {
                    await coordinator.refreshPermissionsOnly()
                    await coordinator.refreshIfEnabled()
                }
            }
        }
    }

    // MARK: - 1. Today's Summary

    private var summarySection: some View {
        Section {
            HStack {
                Text(L10n.string("Base Daily Goal"))
                Spacer()
                Text(HydrationVolumeFormatter.format(amountMl: evaluation.baseGoalMl, preference: volumeUnitPreference))
                    .fontDesign(.rounded)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text(L10n.string("Suggested Boost"))
                Spacer()
                Text(evaluation.suggestedAdjustmentMl > 0
                     ? HydrationVolumeFormatter.format(amountMl: evaluation.suggestedAdjustmentMl, preference: volumeUnitPreference, signed: true)
                     : L10n.string("None"))
                    .fontDesign(.rounded)
                    .foregroundStyle(evaluation.suggestedAdjustmentMl > 0 ? .orange : .secondary)
            }

            HStack {
                Text(L10n.string("Effective Today"))
                Spacer()
                Text(HydrationVolumeFormatter.format(amountMl: evaluation.effectiveGoalMl, preference: volumeUnitPreference))
                    .font(.headline)
                    .fontDesign(.rounded)
                    .foregroundStyle(evaluation.isAppliedToday ? .orange : .primary)
            }

            if evaluation.hasPendingSuggestion {
                Button {
                    coordinator.applySuggestedAdjustmentToday()
                } label: {
                    let boostText = HydrationVolumeFormatter.format(
                        amountMl: evaluation.suggestedAdjustmentMl,
                        preference: volumeUnitPreference,
                        signed: true
                    )
                    Label(
                        L10n.string("Apply Today (\(boostText))"),
                        systemImage: "checkmark.circle.fill"
                    )
                    .foregroundStyle(.orange)
                }

                Button(role: .cancel) {
                    coordinator.dismissSuggestedAdjustmentToday()
                } label: {
                    Label(L10n.string("Dismiss for Today"), systemImage: "xmark.circle")
                        .foregroundStyle(.secondary)
                }
            } else if evaluation.isAppliedToday {
                Button(role: .destructive) {
                    coordinator.resetTodayAdjustment()
                } label: {
                    Label(L10n.string("Reset Today's Boost"), systemImage: "arrow.uturn.backward")
                }
            }
        } header: {
            Text(L10n.string("Today's Summary"))
        } footer: {
            Text(L10n.string("Your base daily goal never changes automatically. Any applied boost resets cleanly at 00:00."))
        }
    }

    // MARK: - 2. Workout Adjustment (Apple Health)

    private var workoutSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { coordinator.config.workoutAdjustmentEnabled },
                set: { enabled in
                    Task {
                        await coordinator.setWorkoutAdjustmentEnabled(enabled)
                    }
                }
            )) {
                Label {
                    Text(L10n.string("Workout Adjustment"))
                } icon: {
                    Image(systemName: "figure.run")
                        .foregroundStyle(.green)
                }
            }
            .tint(.green)

            statusRow(
                title: L10n.string("Workout Permission"),
                value: coordinator.workoutPermissionStatus.localizedLabel,
                color: healthStatusColor(coordinator.workoutPermissionStatus)
            )

            if coordinator.config.workoutAdjustmentEnabled {
                HStack {
                    Text(L10n.string("Workouts Today"))
                    Spacer()
                    Text(L10n.string("\(Int(evaluation.workoutMinutesToday.rounded())) min"))
                        .fontDesign(.rounded)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text(L10n.string("Workout Supplement"))
                    Spacer()
                    Text(HydrationVolumeFormatter.format(
                        amountMl: evaluation.workoutBonusMl,
                        preference: volumeUnitPreference,
                        signed: evaluation.workoutBonusMl > 0
                    ))
                        .fontDesign(.rounded)
                        .foregroundStyle(evaluation.workoutBonusMl > 0 ? .green : .secondary)
                }
            }

            if coordinator.workoutPermissionStatus == .notDetermined && coordinator.config.workoutAdjustmentEnabled {
                Button {
                    Task {
                        await coordinator.authorizeWorkouts()
                    }
                } label: {
                    Label(L10n.string("Authorize Workouts"), systemImage: "checkmark.shield.fill")
                        .foregroundStyle(.green)
                }
            } else if coordinator.workoutPermissionStatus == .denied {
                openSettingsButton
            }
        } header: {
            Text(L10n.string("Workouts (Apple Health)"))
        } footer: {
            Text(L10n.string("Adds roughly 400 ml per workout hour (scaled for intense effort), rounded to 50 ml. Only read when enabled."))
        }
    }

    // MARK: - 3. Weather Adjustment (WeatherKit)

    private var weatherSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { coordinator.config.weatherAdjustmentEnabled },
                set: { enabled in
                    Task {
                        await coordinator.setWeatherAdjustmentEnabled(enabled)
                    }
                }
            )) {
                Label {
                    Text(L10n.string("Weather Adjustment"))
                } icon: {
                    Image(systemName: "sun.max.fill")
                        .foregroundStyle(.orange)
                }
            }
            .tint(.orange)

            statusRow(
                title: L10n.string("Weather & Location"),
                value: coordinator.weatherPermissionStatus.localizedLabel,
                color: weatherStatusColor(coordinator.weatherPermissionStatus)
            )

            if coordinator.config.weatherAdjustmentEnabled {
                if let weather = coordinator.weatherSnapshot {
                    HStack {
                        Text(L10n.string("Ambient Temperature"))
                        Spacer()
                        Text("\(Int(weather.effectiveTemperatureCelsius.rounded())) °C")
                            .fontDesign(.rounded)
                            .foregroundStyle(.secondary)
                    }

                    if let humidity = weather.humidityPercent {
                        HStack {
                            Text(L10n.string("Humidity"))
                            Spacer()
                            Text("\(Int(humidity.rounded()))%")
                                .fontDesign(.rounded)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                HStack {
                    Text(L10n.string("Weather Supplement"))
                    Spacer()
                    Text(HydrationVolumeFormatter.format(
                        amountMl: evaluation.weatherBonusMl,
                        preference: volumeUnitPreference,
                        signed: evaluation.weatherBonusMl > 0
                    ))
                        .fontDesign(.rounded)
                        .foregroundStyle(evaluation.weatherBonusMl > 0 ? .orange : .secondary)
                }
            }

            if coordinator.weatherPermissionStatus == .notDetermined && coordinator.config.weatherAdjustmentEnabled {
                Button {
                    Task {
                        await coordinator.authorizeWeather()
                    }
                } label: {
                    Label(L10n.string("Authorize Weather & Location"), systemImage: "location.fill")
                        .foregroundStyle(.orange)
                }
            } else if coordinator.weatherPermissionStatus == .denied {
                openSettingsButton
            }
        } header: {
            Text(L10n.string("Heat & Humidity (WeatherKit)"))
        } footer: {
            Text(L10n.string("Adds +200 ml (25–29 °C), +400 ml (30–34 °C), or +600 ml (35+ °C), plus +100 ml when humidity reaches 70% at 26+ °C."))
        }
    }

    // MARK: - 4. Automation & Caps

    private var automationAndFormulaSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { coordinator.config.autoApplyDailyAdjustment },
                set: { enabled in
                    coordinator.setAutoApplyDailyAdjustment(enabled)
                }
            )) {
                Label {
                    Text(L10n.string("Auto-Apply Daily Supplement"))
                } icon: {
                    Image(systemName: "wand.and.stars")
                        .foregroundStyle(Color.hydroBlue)
                }
            }
            .tint(.blue)

            HStack {
                Text(L10n.string("Daily Supplement Cap"))
                Spacer()
                Text(HydrationVolumeFormatter.format(
                    amountMl: coordinator.config.maxCombinedAdjustmentMl,
                    preference: volumeUnitPreference,
                    signed: true
                ))
                    .fontDesign(.rounded)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text(L10n.string("Maximum Total Target"))
                Spacer()
                Text(HydrationVolumeFormatter.format(
                    amountMl: HydrationCalculator.maxDailyGoalMl,
                    preference: volumeUnitPreference
                ))
                    .fontDesign(.rounded)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.string("Automation & Limits"))
        } footer: {
            Text(L10n.string("Combined boosts are capped at +1,000 ml per day and 5,000 ml total, and reset automatically every midnight."))
        }
    }

    // MARK: - Helpers

    @ViewBuilder
    private var openSettingsButton: some View {
        #if os(iOS)
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        } label: {
            Label(L10n.string("Open iOS Settings"), systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        #endif
    }

    private func statusRow(title: String, value: String, color: Color) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(color)
        }
    }

    private func healthStatusColor(_ status: HealthKitPermissionStatus) -> Color {
        switch status {
        case .authorized:
            return .green
        case .denied:
            return .orange
        case .notDetermined, .unavailable:
            return .secondary
        }
    }

    private func weatherStatusColor(_ status: WeatherPermissionStatus) -> Color {
        switch status {
        case .authorized:
            return .green
        case .denied:
            return .orange
        case .notDetermined, .unavailable:
            return .secondary
        }
    }
}

#Preview {
    NavigationStack {
        AdaptiveGoalSettingsView()
            .environmentObject(AdaptiveGoalCoordinator.shared)
    }
}
