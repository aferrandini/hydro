import SwiftUI
import SwiftData

/// Apple Watch custom intake and edit sheet with Digital Crown adjustment and active container picker.
struct WatchCustomIntakeView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var hydrationService: HydrationService
    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue

    @Query(
        filter: #Predicate<CustomContainer> { $0.isActive },
        sort: \CustomContainer.sortOrder,
        order: .forward
    )
    private var activeContainers: [CustomContainer]

    @State private var amountMl: Double
    @State private var selectedContainerType: String
    @State private var selectedContainerID: UUID?
    @State private var date: Date
    @State private var saveFeedbackTrigger = 0

    let editingLog: WaterLog?

    init(editingLog: WaterLog? = nil) {
        self.editingLog = editingLog
        if let editingLog {
            _amountMl = State(initialValue: editingLog.amountMl)
            _selectedContainerType = State(initialValue: editingLog.containerType)
            _selectedContainerID = State(initialValue: editingLog.containerID)
            _date = State(initialValue: editingLog.timestamp)
        } else {
            _amountMl = State(initialValue: 300.0)
            _selectedContainerType = State(initialValue: ContainerPreset.glass.rawValue)
            _selectedContainerID = State(initialValue: nil)
            _date = State(initialValue: .now)
        }
    }

    private var isEditing: Bool {
        editingLog != nil
    }

    private var volumeUnitPreference: VolumeUnitPreference {
        VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
    }

    private var intakeInputUnit: IntakeInputUnit {
        HydrationVolumeFormatter.resolveInputUnit(preference: volumeUnitPreference)
    }

    private var intakeBounds: HydrationVolumeFormatter.InputBounds {
        HydrationVolumeFormatter.intakeInputBounds(preference: volumeUnitPreference)
    }

    private var amountInputBinding: Binding<Double> {
        Binding(
            get: {
                HydrationVolumeFormatter.intakeInputValue(fromMl: amountMl, preference: volumeUnitPreference)
            },
            set: { newValue in
                amountMl = HydrationVolumeFormatter.ml(fromIntakeInput: newValue, preference: volumeUnitPreference)
            }
        )
    }

    private var selectedCustomContainer: CustomContainer? {
        if let selectedContainerID,
           let matchedByID = activeContainers.first(where: { $0.id == selectedContainerID }) {
            return matchedByID
        }
        if selectedContainerID == nil,
           selectedContainerType.caseInsensitiveCompare(ContainerPreset.custom.rawValue) == .orderedSame {
            return nil
        }
        return activeContainers.first(where: {
            $0.persistenceKey.caseInsensitiveCompare(selectedContainerType) == .orderedSame
        })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    // Digital Crown & Step Controls
                    VStack(spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(HydrationVolumeFormatter.formatInputNumber(
                                HydrationVolumeFormatter.intakeInputValue(fromMl: amountMl, preference: volumeUnitPreference),
                                inputUnit: intakeInputUnit
                            ))
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.cyan)
                                .contentTransition(.numericText())

                            Text(intakeBounds.unitLabel)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                        }

                        Text(L10n.string("Crown or tap to adjust"))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 12) {
                            Button {
                                adjustAmount(byInputSteps: -1)
                            } label: {
                                Image(systemName: "minus")
                                    .font(.system(size: 14, weight: .bold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(intakeInputUnit == .fluidOuncesUS ? L10n.string("Decrease by 2 fl oz") : L10n.string("Decrease by 50 ml"))

                            Button {
                                adjustAmount(byInputSteps: 1)
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 14, weight: .bold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(intakeInputUnit == .fluidOuncesUS ? L10n.string("Increase by 2 fl oz") : L10n.string("Increase by 50 ml"))
                        }
                    }
                    .focusable(true)
                    .digitalCrownRotation(
                        amountInputBinding,
                        from: intakeBounds.range.lowerBound,
                        through: intakeBounds.range.upperBound,
                        by: intakeBounds.step,
                        sensitivity: .medium,
                        isContinuous: false,
                        isHapticFeedbackEnabled: true
                    )

                    // Container Type Grid
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.string("Container"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 2)

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                            if activeContainers.isEmpty {
                                ForEach(ContainerPreset.allCases) { container in
                                    presetChip(for: container)
                                }
                            } else {
                                ForEach(activeContainers) { container in
                                    customContainerChip(for: container)
                                }
                                presetChip(for: .custom)
                            }
                        }
                    }

                    if let editingLog {
                        HStack {
                            Text(L10n.string("Source"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(editingLog.intakeSource.localizedLabel)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 2)
                    }

                    // Save Button
                    Button {
                        saveIntake()
                    } label: {
                        Text(L10n.string("Save"))
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                    .disabled(amountMl <= 0)
                }
                .padding(.horizontal, 4)
            }
            .navigationTitle(isEditing ? L10n.string("Edit Log") : L10n.string("Log Water"))
            .sensoryFeedback(.success, trigger: saveFeedbackTrigger)
        }
    }

    @ViewBuilder
    private func customContainerChip(for container: CustomContainer) -> some View {
        let isSelected = selectedCustomContainer?.id == container.id
        let tint = container.swiftUIColor

        Button {
            selectedContainerID = container.id
            selectedContainerType = container.persistenceKey
            if !isEditing {
                amountMl = min(max(container.amountMl, 50.0), HydrationCalculator.maxCustomSliderMl)
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: container.icon)
                    .font(.system(size: 13))
                Text(container.localizedName)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? tint : Color.gray.opacity(0.2))
            )
            .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func presetChip(for container: ContainerPreset) -> some View {
        let isSelected = selectedContainerID == nil &&
            selectedContainerType.caseInsensitiveCompare(container.rawValue) == .orderedSame
        Button {
            selectedContainerID = nil
            selectedContainerType = container.rawValue
            if container != .custom && !isEditing {
                amountMl = container.defaultAmountMl
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: container.icon)
                    .font(.system(size: 13))
                Text(container.localizedName)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.blue : Color.gray.opacity(0.2))
            )
            .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func adjustAmount(byInputSteps steps: Double) {
        let stepDelta = intakeInputUnit == .fluidOuncesUS ? 2.0 * steps : 50.0 * steps
        let current = HydrationVolumeFormatter.intakeInputValue(fromMl: amountMl, preference: volumeUnitPreference)
        let next = min(max(current + stepDelta, intakeBounds.range.lowerBound), intakeBounds.range.upperBound)
        amountMl = HydrationVolumeFormatter.ml(fromIntakeInput: next, preference: volumeUnitPreference)
    }

    private func saveIntake() {
        guard amountMl > 0 else { return }
        if let editingLog {
            try? hydrationService.updateLog(
                editingLog,
                amountMl: amountMl,
                timestamp: date,
                containerType: selectedContainerType,
                source: .watchEdit,
                container: selectedCustomContainer
            )
        } else {
            _ = try? hydrationService.addLog(
                amountMl: amountMl,
                containerType: selectedContainerType,
                timestamp: date,
                source: .watchCustom,
                container: selectedCustomContainer
            )
        }
        saveFeedbackTrigger += 1
        dismiss()
    }
}

#Preview {
    let container = try! HydroModelContainerFactory.makeContainer(inMemory: true)
    let service = HydrationService(modelContext: container.mainContext, watchSyncManager: nil)
    return WatchCustomIntakeView()
        .modelContainer(container)
        .environmentObject(service)
}
