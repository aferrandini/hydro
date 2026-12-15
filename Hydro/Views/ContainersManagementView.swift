import SwiftUI
import SwiftData

/// Settings screen allowing users to create, edit, activate/deactivate, reorder, and delete custom containers.
struct ContainersManagementView: View {
    @EnvironmentObject private var hydrationService: HydrationService
    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue

    @Query(sort: \CustomContainer.sortOrder, order: .forward)
    private var containers: [CustomContainer]

    @State private var showingNewSheet = false
    @State private var editingContainer: CustomContainer?
    @State private var pendingDeleteContainer: CustomContainer?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                ForEach(containers) { container in
                    containerRow(container)
                }
                .onMove(perform: moveContainers)
            } header: {
                Text(L10n.string("Your Containers"))
            } footer: {
                Text(L10n.string("Active containers appear as quick-add buttons on Today and Apple Watch."))
            }
        }
        .navigationTitle(L10n.string("Manage Containers"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 12) {
                    EditButton()
                    Button {
                        showingNewSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(L10n.string("Add Container"))
                }
            }
            #else
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingNewSheet = true
                } label: {
                    Image(systemName: "plus")
                }
            }
            #endif
        }
        .sheet(isPresented: $showingNewSheet) {
            ContainerEditorSheet(container: nil)
        }
        .sheet(item: $editingContainer) { container in
            ContainerEditorSheet(container: container)
        }
        .alert(L10n.string("Delete Container?"), isPresented: Binding(
            get: { pendingDeleteContainer != nil },
            set: { if !$0 { pendingDeleteContainer = nil } }
        )) {
            Button(L10n.string("Cancel"), role: .cancel) {
                pendingDeleteContainer = nil
            }
            Button(L10n.string("Delete"), role: .destructive) {
                if let target = pendingDeleteContainer {
                    deleteContainer(target)
                }
                pendingDeleteContainer = nil
            }
        } message: {
            if let target = pendingDeleteContainer {
                Text(L10n.string("Remove \(target.localizedName) from your container presets? Existing logs will remain intact."))
            }
        }
        .alert(L10n.string("Error"), isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button(L10n.string("OK"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear {
            hydrationService.seedDefaultContainersIfNeeded()
        }
    }

    private func containerRow(_ container: CustomContainer) -> some View {
        HStack(spacing: 12) {
            Button {
                editingContainer = container
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(container.swiftUIColor.opacity(0.15))
                            .frame(width: 36, height: 36)

                        Image(systemName: container.icon)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(container.swiftUIColor)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(container.localizedName)
                            .font(.body)
                            .fontWeight(.medium)
                            .foregroundStyle(.primary)

                        Text(HydrationVolumeFormatter.format(
                            amountMl: container.amountMl,
                            preference: VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
                        ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Toggle("", isOn: Binding(
                get: { container.isActive },
                set: { newValue in
                    try? hydrationService.setContainerActive(container, isActive: newValue)
                }
            ))
            .labelsHidden()
            .tint(.blue)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                pendingDeleteContainer = container
            } label: {
                Label(L10n.string("Delete"), systemImage: "trash")
            }
        }
    }

    private func moveContainers(from source: IndexSet, to destination: Int) {
        var reordered = containers
        reordered.move(fromOffsets: source, toOffset: destination)
        try? hydrationService.reorderContainers(reordered)
    }

    private func deleteContainer(_ container: CustomContainer) {
        do {
            try hydrationService.deleteContainer(container)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Modal form to create or edit a `CustomContainer`.
struct ContainerEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var hydrationService: HydrationService
    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue

    let container: CustomContainer?

    @State private var name: String
    @State private var amountMl: Double
    @State private var icon: String
    @State private var colorHex: String
    @State private var isActive: Bool
    @State private var errorMessage: String?

    init(container: CustomContainer?) {
        self.container = container
        if let container {
            _name = State(initialValue: container.localizedName)
            _amountMl = State(initialValue: container.amountMl)
            _icon = State(initialValue: container.icon)
            _colorHex = State(initialValue: container.colorHex)
            _isActive = State(initialValue: container.isActive)
        } else {
            _name = State(initialValue: "")
            _amountMl = State(initialValue: 250.0)
            _icon = State(initialValue: "drop.fill")
            _colorHex = State(initialValue: "#007AE6")
            _isActive = State(initialValue: true)
        }
    }

    private var isEditing: Bool {
        container != nil
    }

    private var previewColor: Color {
        Color(hydroHex: colorHex) ?? .hydroBlue
    }

    private var volumeUnitPreference: VolumeUnitPreference {
        VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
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

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.string("Container Name"), text: $name)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(L10n.string("Volume"))
                            Spacer()
                            Text(HydrationVolumeFormatter.format(amountMl: amountMl, preference: volumeUnitPreference))
                                .font(.system(.body, design: .rounded, weight: .bold))
                                .foregroundStyle(previewColor)
                        }

                        Slider(
                            value: amountInputBinding,
                            in: intakeBounds.range,
                            step: intakeBounds.step
                        )
                        .tint(previewColor)
                    }

                    Toggle(L10n.string("Show in Quick Add"), isOn: $isActive)
                        .tint(.blue)
                } header: {
                    Text(L10n.string("Details"))
                }

                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 12) {
                        ForEach(CustomContainer.availableIcons, id: \.self) { symbol in
                            let selected = icon == symbol
                            Button {
                                icon = symbol
                            } label: {
                                Image(systemName: symbol)
                                    .font(.system(size: 20, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(selected ? previewColor : Color.tertiaryAppFill)
                                    )
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text(L10n.string("Icon"))
                }

                Section {
                    HStack(spacing: 14) {
                        ForEach(CustomContainer.availableColorHexes, id: \.self) { hex in
                            let swatchColor = Color(hydroHex: hex) ?? .hydroBlue
                            let selected = colorHex.caseInsensitiveCompare(hex) == .orderedSame
                            Button {
                                colorHex = hex
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(swatchColor)
                                        .frame(width: 32, height: 32)
                                    if selected {
                                        Circle()
                                            .strokeBorder(Color.white, lineWidth: 2.5)
                                            .frame(width: 26, height: 26)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text(L10n.string("Color"))
                }
            }
            .navigationTitle(isEditing ? L10n.string("Edit Container") : L10n.string("New Container"))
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
                        save()
                    }
                    .fontWeight(.bold)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert(L10n.string("Error"), isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button(L10n.string("OK"), role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func save() {
        do {
            if let container {
                try hydrationService.updateContainer(
                    container,
                    name: name,
                    amountMl: amountMl,
                    icon: icon,
                    colorHex: colorHex,
                    isActive: isActive
                )
            } else {
                try hydrationService.createContainer(
                    name: name,
                    amountMl: amountMl,
                    icon: icon,
                    colorHex: colorHex,
                    isActive: isActive
                )
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
