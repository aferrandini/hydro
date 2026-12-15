import SwiftUI
import SwiftData

/// Modal sheet for both creating a custom water intake log and editing an existing `WaterLog`.
struct CustomIntakeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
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
    @State private var validationErrorMessage: String?

    let editingLog: WaterLog?
    let onSave: ((WaterLog) -> Void)?

    init(
        initialAmountMl: Double = 300.0,
        editingLog: WaterLog? = nil,
        onSave: ((WaterLog) -> Void)? = nil
    ) {
        self.editingLog = editingLog
        self.onSave = onSave
        if let editingLog {
            _amountMl = State(initialValue: editingLog.amountMl)
            _selectedContainerType = State(initialValue: editingLog.containerType)
            _selectedContainerID = State(initialValue: editingLog.containerID)
            _date = State(initialValue: editingLog.timestamp)
        } else {
            _amountMl = State(initialValue: initialAmountMl)
            _selectedContainerType = State(initialValue: ContainerPreset.glass.rawValue)
            _selectedContainerID = State(initialValue: nil)
            _date = State(initialValue: .now)
        }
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

    private var presetDeltas: [Double] {
        HydrationVolumeFormatter.intakeDeltaPresets(preference: volumeUnitPreference)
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

    private var isEditing: Bool {
        editingLog != nil
    }

    private var selectedCustomContainer: CustomContainer? {
        if let selectedContainerID,
           let matchedByID = activeContainers.first(where: { $0.id == selectedContainerID }) {
            return matchedByID
        }
        return activeContainers.first(where: {
            $0.persistenceKey.caseInsensitiveCompare(selectedContainerType) == .orderedSame
        })
    }

    var body: some View {
        NavigationStack {
            Form {
                // Volume Input Section (Slider & Deltas aligned to active unit)
                Section {
                    VStack(spacing: 16) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(HydrationVolumeFormatter.formatInputNumber(
                                HydrationVolumeFormatter.intakeInputValue(fromMl: amountMl, preference: volumeUnitPreference),
                                inputUnit: intakeInputUnit
                            ))
                                .font(.system(size: 48, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.blue)
                                .contentTransition(.numericText())

                            Text(intakeBounds.unitLabel)
                                .font(.system(size: 20, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)

                            Spacer()

                            Text(secondaryVolumeText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        Slider(
                            value: amountInputBinding,
                            in: intakeBounds.range,
                            step: intakeBounds.step
                        ) {
                            Text(L10n.string("Amount"))
                        }
                        .tint(.blue)

                        // Delta pills
                        HStack(spacing: 8) {
                            ForEach(presetDeltas, id: \.self) { delta in
                                Button {
                                    adjustAmount(byInputDelta: delta)
                                } label: {
                                    Text(HydrationVolumeFormatter.formatSignedDelta(delta, inputUnit: intakeInputUnit))
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule()
                                                .fill(Color.blue.opacity(0.12))
                                        )
                                        .foregroundStyle(Color.blue)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                } header: {
                    Text(L10n.string("Volume"))
                }

                // Container Type Section
                Section {
                    LazyVGrid(columns: [
                        GridItem(.flexible()),
                        GridItem(.flexible()),
                        GridItem(.flexible())
                    ], spacing: 12) {
                        if activeContainers.isEmpty {
                            ForEach(ContainerPreset.allCases) { preset in
                                presetButton(for: preset)
                            }
                        } else {
                            ForEach(activeContainers) { container in
                                customContainerButton(for: container)
                            }
                            presetButton(for: .custom)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text(L10n.string("Container Type"))
                }

                // Timestamp Section
                Section {
                    DatePicker(
                        L10n.string("Time Logged"),
                        selection: $date,
                        in: ...Date.now,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                } header: {
                    Text(L10n.string("Timestamp"))
                }

                // Read-only Origin Source when inspecting/editing an existing log
                if let editingLog {
                    Section {
                        HStack {
                            Text(L10n.string("Source"))
                            Spacer()
                            Text(editingLog.intakeSource.localizedLabel)
                                .foregroundStyle(.secondary)
                        }
                        if let updatedAt = editingLog.updatedAt {
                            HStack {
                                Text(L10n.string("Last Updated"))
                                Spacer()
                                Text(updatedAt.formatted(date: .abbreviated, time: .shortened))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text(L10n.string("Entry Details"))
                    }
                }
            }
            .navigationTitle(isEditing ? L10n.string("Edit Log") : L10n.string("Log Water"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("Cancel")) {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("Save")) {
                        saveIntake()
                    }
                    .fontWeight(.bold)
                    .disabled(amountMl <= 0)
                }
            }
            .alert(L10n.string("Invalid Amount"), isPresented: Binding(
                get: { validationErrorMessage != nil },
                set: { if !$0 { validationErrorMessage = nil } }
            )) {
                Button(L10n.string("OK"), role: .cancel) {}
            } message: {
                Text(validationErrorMessage ?? "")
            }
            .sensoryFeedback(.success, trigger: saveFeedbackTrigger)
        }
    }

    private var secondaryVolumeText: String {
        if intakeInputUnit == .fluidOuncesUS {
            let metric = HydrationVolumeFormatter.format(amountMl: amountMl, preference: .metric)
            return "(\(metric))"
        }
        let formattedValue = (amountMl / 1000.0).formatted(.number.precision(.fractionLength(2)))
        return L10n.string("(\(formattedValue) L)")
    }

    private func adjustAmount(byInputDelta delta: Double) {
        let current = HydrationVolumeFormatter.intakeInputValue(fromMl: amountMl, preference: volumeUnitPreference)
        let next = min(max(current + delta, intakeBounds.range.lowerBound), intakeBounds.range.upperBound)
        amountMl = HydrationVolumeFormatter.ml(fromIntakeInput: next, preference: volumeUnitPreference)
    }

    @ViewBuilder
    private func customContainerButton(for container: CustomContainer) -> some View {
        let isSelected = selectedContainerID == container.id ||
            (selectedContainerID == nil && selectedContainerType.caseInsensitiveCompare(container.persistenceKey) == .orderedSame)
        let tint = container.swiftUIColor

        Button {
            selectedContainerID = container.id
            selectedContainerType = container.persistenceKey
            if !isEditing {
                amountMl = min(max(container.amountMl, 50.0), HydrationCalculator.maxCustomSliderMl)
            }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: container.icon)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : tint)

                Text(container.localizedName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? tint : Color.tertiaryAppFill)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func presetButton(for container: ContainerPreset) -> some View {
        let isSelected = selectedContainerID == nil &&
            selectedContainerType.caseInsensitiveCompare(container.rawValue) == .orderedSame
        Button {
            selectedContainerID = nil
            selectedContainerType = container.rawValue
            if container != .custom && !isEditing {
                amountMl = container.defaultAmountMl
            }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: container.icon)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : Color.blue)

                Text(container.localizedName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.blue : Color.tertiaryAppFill)
            )
        }
        .buttonStyle(.plain)
    }

    private func adjustAmount(by delta: Double) {
        let newAmount = amountMl + delta
        amountMl = min(max(newAmount, 50.0), HydrationCalculator.maxCustomSliderMl)
    }

    private func saveIntake() {
        do {
            if let editingLog {
                try hydrationService.updateLog(
                    editingLog,
                    amountMl: amountMl,
                    timestamp: date,
                    containerType: selectedContainerType,
                    source: .iosEdit,
                    container: selectedCustomContainer
                )
                onSave?(editingLog)
            } else {
                let created = try hydrationService.addLog(
                    amountMl: amountMl,
                    containerType: selectedContainerType,
                    timestamp: date,
                    source: .iosCustom,
                    container: selectedCustomContainer
                )
                onSave?(created)
            }
            saveFeedbackTrigger += 1
            dismiss()
        } catch {
            validationErrorMessage = error.localizedDescription
        }
    }
}

#Preview {
    let container = try! HydroModelContainerFactory.makeContainer(inMemory: true)
    let service = HydrationService(modelContext: container.mainContext, watchSyncManager: nil)
    return CustomIntakeSheet()
        .modelContainer(container)
        .environmentObject(service)
}
