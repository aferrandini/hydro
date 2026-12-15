import SwiftUI
import SwiftData

/// Displays today's recorded hydration logs on Apple Watch with tap-to-edit and confirmed deletion.
struct WatchLogsView: View {
    @EnvironmentObject private var hydrationService: HydrationService
    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue

    private var volumeUnitPreference: VolumeUnitPreference {
        VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
    }

    @Query private var todayLogs: [WaterLog]

    @State private var editingLog: WaterLog?
    @State private var pendingDeleteLog: WaterLog?

    init() {
        let startOfToday = Calendar.current.startOfDay(for: .now)
        _todayLogs = Query(
            filter: #Predicate<WaterLog> { $0.timestamp >= startOfToday },
            sort: \WaterLog.timestamp,
            order: .reverse
        )
    }

    private var filteredTodayLogs: [WaterLog] {
        let calendar = Calendar.current
        return todayLogs.filter { calendar.isDateInToday($0.timestamp) }
    }

    private var todayTotalMl: Double {
        HydrationCalculator.totalIntake(in: filteredTodayLogs)
    }

    var body: some View {
        NavigationStack {
            Group {
                if filteredTodayLogs.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "drop")
                            .font(.system(size: 28))
                            .foregroundStyle(.secondary)
                        Text(L10n.string("No intake logged yet today"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding()
                } else {
                    List {
                        Section {
                            ForEach(filteredTodayLogs) { log in
                                Button {
                                    editingLog = log
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: log.containerIcon)
                                            .font(.system(size: 14))
                                            .foregroundStyle(log.containerColor)
                                            .frame(width: 18)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(log.localizedContainerName)
                                                .font(.system(size: 13, weight: .medium))
                                                .lineLimit(1)
                                            Text(log.timestamp.formatted(date: .omitted, time: .shortened))
                                                .font(.system(size: 10))
                                                .foregroundStyle(.secondary)
                                        }

                                        Spacer()

                                        Text(HydrationVolumeFormatter.format(
                                            amountMl: log.amountMl,
                                            preference: volumeUnitPreference,
                                            signed: true
                                        ))
                                            .font(.system(size: 13, weight: .bold, design: .rounded))
                                            .foregroundStyle(log.containerColor)
                                    }
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        pendingDeleteLog = log
                                    } label: {
                                        Label(L10n.string("Delete"), systemImage: "trash")
                                    }
                                }
                                .accessibilityElement(children: .combine)
                            }
                        } header: {
                            let entriesLabel = L10n.string("\(filteredTodayLogs.count) entries")
                            let totalLabel = HydrationVolumeFormatter.format(amountMl: todayTotalMl, preference: volumeUnitPreference)
                            Text("\(entriesLabel) · \(totalLabel)")
                        }
                    }
                }
            }
            .navigationTitle(L10n.string("Today's Logs"))
            .sheet(item: $editingLog) { log in
                WatchCustomIntakeView(editingLog: log)
            }
            .confirmationDialog(
                L10n.string("Delete Hydration Log?"),
                isPresented: Binding(
                    get: { pendingDeleteLog != nil },
                    set: { if !$0 { pendingDeleteLog = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button(L10n.string("Delete"), role: .destructive) {
                    if let target = pendingDeleteLog {
                        try? hydrationService.deleteLog(target)
                    }
                    pendingDeleteLog = nil
                }
                Button(L10n.string("Cancel"), role: .cancel) {
                    pendingDeleteLog = nil
                }
            }
        }
    }
}

#Preview {
    let container = try! HydroModelContainerFactory.makeContainer(inMemory: true)
    let service = HydrationService(modelContext: container.mainContext, watchSyncManager: nil)
    return WatchLogsView()
        .modelContainer(container)
        .environmentObject(service)
}
