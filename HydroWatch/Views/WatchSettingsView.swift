import SwiftUI
import SwiftData

/// Apple Watch settings view for adjusting daily hydration target and inspecting iPhone sync status.
struct WatchSettingsView: View {
    @AppStorage("dailyGoalMl") private var dailyGoalMl: Double = 2000.0
    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue
    @ObservedObject private var syncManager = WatchSyncManager.shared
    @Query(
        filter: #Predicate<CustomContainer> { $0.isActive },
        sort: \CustomContainer.sortOrder,
        order: .forward
    )
    private var activeContainers: [CustomContainer]

    private var volumeUnitPreference: VolumeUnitPreference {
        VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
    }

    private var goalInputUnit: IntakeInputUnit {
        HydrationVolumeFormatter.resolveInputUnit(preference: volumeUnitPreference)
    }

    private var goalBounds: HydrationVolumeFormatter.InputBounds {
        HydrationVolumeFormatter.dailyGoalInputBounds(preference: volumeUnitPreference)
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

    private var goalPresets: [Double] {
        HydrationVolumeFormatter.dailyGoalPresetsMl(preference: volumeUnitPreference)
    }

    var body: some View {
        NavigationStack {
            List {
                // Daily Goal & Volume Unit Section
                Section {
                    Picker(L10n.string("Volume Unit"), selection: $preferredVolumeUnitRaw) {
                        ForEach(VolumeUnitPreference.allCases) { option in
                            Text(option.localizedTitle).tag(option.rawValue)
                        }
                    }

                    VStack(spacing: 8) {
                        Text(HydrationVolumeFormatter.format(amountMl: dailyGoalMl, preference: volumeUnitPreference))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.cyan)
                            .contentTransition(.numericText())

                        Text(L10n.string("Crown or tap to adjust"))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 10) {
                            Button {
                                adjustGoal(byInputSteps: -1)
                            } label: {
                                Image(systemName: "minus")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(goalInputUnit == .fluidOuncesUS ? L10n.string("Decrease by 1 fl oz") : L10n.string("Decrease by 50 ml"))

                            Button {
                                adjustGoal(byInputSteps: 1)
                            } label: {
                                Image(systemName: "plus")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(goalInputUnit == .fluidOuncesUS ? L10n.string("Increase by 1 fl oz") : L10n.string("Increase by 50 ml"))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .focusable(true)
                    .digitalCrownRotation(
                        goalInputBinding,
                        from: goalBounds.range.lowerBound,
                        through: goalBounds.range.upperBound,
                        by: goalBounds.step,
                        sensitivity: .medium,
                        isContinuous: false,
                        isHapticFeedbackEnabled: true
                    )

                    // Quick Goal Presets
                    ForEach(goalPresets, id: \.self) { preset in
                        Button {
                            dailyGoalMl = preset
                        } label: {
                            HStack {
                                Text(HydrationVolumeFormatter.format(amountMl: preset, preference: volumeUnitPreference))
                                    .font(.system(size: 14, weight: .medium, design: .rounded))
                                Spacer()
                                if abs(dailyGoalMl - preset) < 5 {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.cyan)
                                }
                            }
                        }
                    }
                } header: {
                    Text(L10n.string("Daily Goal"))
                }

                // iPhone Companion Sync Status
                Section {
                    HStack {
                        Text(L10n.string("Status"))
                        Spacer()
                        HStack(spacing: 4) {
                            Circle()
                                .fill(syncManager.isReachable ? Color.green : Color.orange)
                                .frame(width: 7, height: 7)
                            Text(syncManager.isReachable ? L10n.string("Connected") : L10n.string("Standby"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack {
                        Text(L10n.string("Companion App"))
                        Spacer()
                        Text(syncManager.isCompanionAvailable ? L10n.string("Installed") : L10n.string("Not Detected"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text(L10n.string("Last Sync"))
                        Spacer()
                        if let lastSync = syncManager.lastSyncDate {
                            Text(lastSync.formatted(date: .omitted, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Text(L10n.string("Never"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack {
                        Text(L10n.string("Pending Queue"))
                        Spacer()
                        Text(
                            syncManager.pendingOperationsCount > 0
                                ? L10n.string("\(syncManager.pendingOperationsCount) pending")
                                : L10n.string("Up to date")
                        )
                        .font(.caption2)
                        .foregroundStyle(syncManager.pendingOperationsCount > 0 ? .orange : .secondary)
                    }

                    HStack {
                        Text(L10n.string("Active Containers"))
                        Spacer()
                        Text("\(activeContainers.count)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        _ = syncManager.flushPendingOperations()
                        syncManager.syncFullState()
                    } label: {
                        Label(L10n.string("Sync Now"), systemImage: "arrow.triangle.2.circlepath")
                            .foregroundStyle(Color.cyan)
                    }
                } header: {
                    Text(L10n.string("iPhone Sync"))
                }
            }
            .navigationTitle(L10n.string("Settings"))
            .onChange(of: dailyGoalMl) { _, newGoal in
                WatchSyncManager.shared.syncGoalUpdate(newGoal)
            }
            .onChange(of: preferredVolumeUnitRaw) { _, newRaw in
                if let preference = VolumeUnitPreference(rawValue: newRaw) {
                    HydroWidgetStore.setPreferredVolumeUnit(preference)
                    WatchSyncManager.shared.syncPreferredVolumeUnit(newRaw)
                }
            }
        }
    }

    private func adjustGoal(byInputSteps steps: Double) {
        let current = HydrationVolumeFormatter.dailyGoalInputValue(fromMl: dailyGoalMl, preference: volumeUnitPreference)
        let next = min(max(current + steps * goalBounds.step, goalBounds.range.lowerBound), goalBounds.range.upperBound)
        dailyGoalMl = HydrationVolumeFormatter.dailyGoalMl(fromInputValue: next, preference: volumeUnitPreference)
    }
}

#Preview {
    let container = try! HydroModelContainerFactory.makeContainer(inMemory: true)
    return WatchSettingsView()
        .modelContainer(container)
}
