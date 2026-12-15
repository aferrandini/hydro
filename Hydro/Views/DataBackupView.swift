import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Screen for managing opt-in iCloud Sync (CloudKit), exporting CSV/JSON hydration backups,
/// and restoring JSON backups via duplicate-free merge.
struct DataBackupView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var cloudKitSync: CloudKitSyncService
    @EnvironmentObject private var hydrationService: HydrationService
    @AppStorage("dailyGoalMl") private var dailyGoalMl: Double = 2000.0

    @Query(sort: \WaterLog.timestamp, order: .reverse) private var allLogs: [WaterLog]
    @Query(sort: \CustomContainer.sortOrder, order: .forward) private var allContainers: [CustomContainer]

    @State private var selectedRange: ExportTimeRange = .allTime
    @State private var exportDocument: HydroExportDocument?
    @State private var exportContentType: UTType = .json
    @State private var exportFileName: String = "Hydro_backup.json"
    @State private var showingFileExporter = false
    @State private var showingFileImporter = false
    @State private var alertTitle: String = ""
    @State private var alertMessage: String = ""
    @State private var showingAlert = false

    private var filteredLogs: [WaterLog] {
        selectedRange.filter(allLogs)
    }

    var body: some View {
        Form {
            iCloudSyncSection
            exportHistorySection
            restoreBackupSection
        }
        .navigationTitle(L10n.string("iCloud & Backups"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            if cloudKitSync.isEnabled {
                await cloudKitSync.refreshAccountState()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active, cloudKitSync.isEnabled {
                Task {
                    await cloudKitSync.refreshAccountState()
                }
            }
        }
        .fileExporter(
            isPresented: $showingFileExporter,
            document: exportDocument,
            contentType: exportContentType,
            defaultFilename: exportFileName
        ) { result in
            switch result {
            case .success:
                alertTitle = L10n.string("Export Complete")
                alertMessage = L10n.string("Saved \(exportFileName) successfully.")
                showingAlert = true
            case .failure(let error):
                alertTitle = L10n.string("Export Failed")
                alertMessage = error.localizedDescription
                showingAlert = true
            }
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.json]
        ) { result in
            handleImportResult(result)
        }
        .alert(alertTitle, isPresented: $showingAlert) {
            Button(L10n.string("OK"), role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
    }

    // MARK: - 1. iCloud Sync (CloudKit)

    private var iCloudSyncSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { cloudKitSync.isEnabled },
                set: { newValue in
                    cloudKitSync.setSyncEnabled(newValue)
                    if newValue {
                        Task {
                            await cloudKitSync.refreshAccountState()
                        }
                    }
                }
            )) {
                Label {
                    Text(L10n.string("iCloud Sync"))
                } icon: {
                    Image(systemName: "icloud.fill")
                        .foregroundStyle(Color.hydroBlue)
                }
            }
            .tint(.blue)

            HStack {
                Text(L10n.string("iCloud Account"))
                Spacer()
                Text(cloudKitSync.accountState.localizedLabel)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(accountStateColor)
            }

            if let lastSync = cloudKitSync.lastRemoteSyncDate {
                HStack {
                    Text(L10n.string("Last Remote Sync"))
                    Spacer()
                    Text(lastSync.formatted(date: .abbreviated, time: .shortened))
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                Task {
                    await cloudKitSync.refreshAccountState()
                }
            } label: {
                HStack {
                    Label(L10n.string("Refresh iCloud Status"), systemImage: "arrow.triangle.2.circlepath")
                    Spacer()
                    if cloudKitSync.isCheckingAccount {
                        ProgressView()
                    }
                }
            }

            if cloudKitSync.requiresRestartToApply {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "arrow.clockwise.circle.fill")
                        .foregroundStyle(.orange)
                    Text(L10n.string("Restart Hydro to apply your iCloud Sync change."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if cloudKitSync.didFallbackToLocalStore {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.icloud.fill")
                        .foregroundStyle(.orange)
                    Text(L10n.string("iCloud Sync could not be activated on this launch. Hydro safely opened your local device database with zero data loss."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(L10n.string("iCloud Sync (CloudKit)"))
        } footer: {
            Text(L10n.string("When enabled, Hydro syncs your water logs and custom containers across your Apple devices using your private, encrypted Apple iCloud database."))
        }
    }

    // MARK: - 2. Export History

    private var exportHistorySection: some View {
        Section {
            Picker(L10n.string("Export Range"), selection: $selectedRange) {
                ForEach(ExportTimeRange.allCases) { range in
                    Text(range.localizedTitle).tag(range)
                }
            }

            HStack {
                Text(L10n.string("Entries Included"))
                Spacer()
                Text("\(filteredLogs.count)")
                    .fontDesign(.rounded)
                    .foregroundStyle(.secondary)
            }

            Button {
                prepareCSVExport()
            } label: {
                Label(L10n.string("Export CSV"), systemImage: "tablecells")
            }

            Button {
                prepareJSONExport()
            } label: {
                Label(L10n.string("Export JSON Backup"), systemImage: "doc.badge.gearshape")
            }

            if let shareCSVURL = temporaryCSVShareURL() {
                ShareLink(
                    item: shareCSVURL,
                    preview: SharePreview(
                        DataExportService.defaultFileName(format: "csv", range: selectedRange),
                        image: Image(systemName: "tablecells")
                    )
                ) {
                    Label(L10n.string("Share CSV"), systemImage: "square.and.arrow.up")
                }
            }

            if let shareJSONURL = temporaryJSONShareURL() {
                ShareLink(
                    item: shareJSONURL,
                    preview: SharePreview(
                        DataExportService.defaultFileName(format: "json", range: selectedRange),
                        image: Image(systemName: "doc.text")
                    )
                ) {
                    Label(L10n.string("Share JSON Backup"), systemImage: "square.and.arrow.up")
                }
            }
        } header: {
            Text(L10n.string("Export History"))
        } footer: {
            Text(L10n.string("Save to Files or iCloud Drive, or share your hydration records as RFC 4180 CSV or a full JSON backup."))
        }
    }

    // MARK: - 3. Restore Backup

    private var restoreBackupSection: some View {
        Section {
            Button {
                showingFileImporter = true
            } label: {
                Label(L10n.string("Import JSON Backup"), systemImage: "tray.and.arrow.down.fill")
                    .foregroundStyle(Color.hydroBlue)
            }
        } header: {
            Text(L10n.string("Restore Backup"))
        } footer: {
            Text(L10n.string("Imports missing logs and custom containers from a Hydro JSON backup without overwriting or duplicating existing data."))
        }
    }

    // MARK: - Helpers

    private var accountStateColor: Color {
        switch cloudKitSync.accountState {
        case .available:
            return .green
        case .noAccount, .restricted, .temporarilyUnavailable:
            return .orange
        case .couldNotDetermine, .unavailable:
            return .secondary
        }
    }

    private func prepareCSVExport() {
        let data = DataExportService.generateCSVData(logs: allLogs, range: selectedRange)
        exportDocument = HydroExportDocument(data: data, contentType: .commaSeparatedText)
        exportContentType = .commaSeparatedText
        exportFileName = DataExportService.defaultFileName(format: "csv", range: selectedRange)
        showingFileExporter = true
    }

    private func prepareJSONExport() {
        do {
            let data = try DataExportService.generateJSON(
                logs: allLogs,
                containers: allContainers,
                dailyGoalMl: dailyGoalMl,
                range: selectedRange
            )
            exportDocument = HydroExportDocument(data: data, contentType: .json)
            exportContentType = .json
            exportFileName = DataExportService.defaultFileName(format: "json", range: selectedRange)
            showingFileExporter = true
        } catch {
            alertTitle = L10n.string("Export Failed")
            alertMessage = error.localizedDescription
            showingAlert = true
        }
    }

    private func temporaryCSVShareURL() -> URL? {
        let data = DataExportService.generateCSVData(logs: allLogs, range: selectedRange)
        let name = DataExportService.defaultFileName(format: "csv", range: selectedRange)
        return try? DataExportService.writeTemporaryExportFile(data: data, fileName: name)
    }

    private func temporaryJSONShareURL() -> URL? {
        guard let data = try? DataExportService.generateJSON(
            logs: allLogs,
            containers: allContainers,
            dailyGoalMl: dailyGoalMl,
            range: selectedRange
        ) else {
            return nil
        }
        let name = DataExportService.defaultFileName(format: "json", range: selectedRange)
        return try? DataExportService.writeTemporaryExportFile(data: data, fileName: name)
    }

    private func handleImportResult(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let data = try Data(contentsOf: url)
                let summary = try DataExportService.importJSONBackup(
                    data: data,
                    into: modelContext,
                    widgetDefaults: HydroWidgetStore.sharedDefaults()
                )
                hydrationService.refreshWidgetSnapshot(
                    dailyGoalMl: HydroWidgetStore.effectiveDailyGoalMl(),
                    forceReload: true
                )
                alertTitle = L10n.string("Import Complete")
                alertMessage = L10n.string("Imported \(summary.importedLogsCount) logs and \(summary.importedContainersCount) containers. Skipped \(summary.skippedDuplicateLogsCount) duplicate logs.")
                showingAlert = true
            } catch {
                alertTitle = L10n.string("Import Failed")
                alertMessage = error.localizedDescription
                showingAlert = true
            }
        case .failure(let error):
            alertTitle = L10n.string("Import Failed")
            alertMessage = error.localizedDescription
            showingAlert = true
        }
    }
}

#Preview {
    let container = try! HydroModelContainerFactory.makeContainer(inMemory: true)
    let service = HydrationService(modelContext: container.mainContext, watchSyncManager: nil)
    return NavigationStack {
        DataBackupView()
            .modelContainer(container)
            .environmentObject(service)
            .environmentObject(CloudKitSyncService.shared)
    }
}
