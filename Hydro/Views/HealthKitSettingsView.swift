import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Privacy-first Apple Health (`dietaryWater`) configuration and live sync status screen.
struct HealthKitSettingsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var healthKit = HealthKitService.shared

    var body: some View {
        Form {
            // 1. Opt-In Toggle
            Section {
                Toggle(isOn: Binding(
                    get: { healthKit.isHealthKitEnabled },
                    set: { enabled in
                        Task {
                            if enabled {
                                await healthKit.enableAndAuthorize()
                            } else {
                                healthKit.disableHealthKit()
                            }
                        }
                    }
                )) {
                    Label {
                        Text(L10n.string("Sync with Apple Health"))
                    } icon: {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.pink)
                    }
                }
                .tint(.pink)
                .disabled(!healthKit.authorizationSummary.isAvailable)

                if healthKit.authorizationSummary.isAvailable {
                    if healthKit.authorizationSummary.writeStatus != .authorized {
                        Button {
                            Task {
                                await healthKit.enableAndAuthorize()
                            }
                        } label: {
                            Label(L10n.string("Authorize Apple Health"), systemImage: "checkmark.shield.fill")
                                .foregroundStyle(.pink)
                        }
                    } else if healthKit.isHealthKitEnabled {
                        Button {
                            Task {
                                await healthKit.syncNow()
                            }
                        } label: {
                            HStack {
                                Label(L10n.string("Sync Now"), systemImage: "arrow.triangle.2.circlepath")
                                Spacer()
                                if healthKit.isSyncing {
                                    ProgressView()
                                }
                            }
                        }
                    }
                }
            } header: {
                Text(L10n.string("Apple Health"))
            } footer: {
                Text(L10n.string("When enabled, Hydro saves your logged water intake to Apple Health and imports water recorded by other health apps without creating duplicates."))
            }

            // 2. Permission Status
            Section {
                statusRow(
                    title: L10n.string("Health Availability"),
                    statusText: healthKit.authorizationSummary.isAvailable
                        ? L10n.string("Supported")
                        : L10n.string("Unavailable"),
                    color: healthKit.authorizationSummary.isAvailable ? .green : .secondary
                )

                statusRow(
                    title: L10n.string("Write Access (Save Logs)"),
                    statusText: healthKit.authorizationSummary.writeStatus.localizedLabel,
                    color: badgeColor(for: healthKit.authorizationSummary.writeStatus)
                )

                statusRow(
                    title: L10n.string("Read Access (Import Water)"),
                    statusText: healthKit.authorizationSummary.readStatus.localizedLabel,
                    color: badgeColor(for: healthKit.authorizationSummary.readStatus)
                )

                if let lastSync = healthKit.lastSyncDate {
                    HStack {
                        Text(L10n.string("Last Sync"))
                        Spacer()
                        Text(lastSync.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(L10n.string("Permissions & Sync"))
            } footer: {
                Text(L10n.string("Apple protects read privacy by not revealing read-only denials to apps. You can manage all permissions anytime in the Health app."))
            }

            // 3. Denied Permission Fallback
            if healthKit.authorizationSummary.writeStatus == .denied {
                Section {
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
                } footer: {
                    Text(L10n.string("Write permission was denied. Enable Dietary Water permissions in Health > Sharing > Apps > Hydro, or continue using Hydro locally without Apple Health."))
                }
            }

            // 4. External Samples Today & Privacy
            Section {
                HStack {
                    Text(L10n.string("External Water Today"))
                    Spacer()
                    Text(L10n.string("\(Int(healthKit.externalTodayIntakeMl.rounded())) ml"))
                        .fontDesign(.rounded)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text(L10n.string("External Samples Imported"))
                    Spacer()
                    Text("\(healthKit.externalSampleCount)")
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Label {
                        Text(L10n.string("Data Processing"))
                    } icon: {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    Text(L10n.string("100% On-Device"))
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(L10n.string("Privacy & External Data"))
            } footer: {
                Text(L10n.string("Dietary water data stays strictly between Hydro and Apple Health on your device and is never sent to external servers."))
            }
        }
        .navigationTitle(L10n.string("Apple Health"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            await healthKit.refreshAuthorizationStatus()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task {
                    await healthKit.refreshAuthorizationStatus()
                }
            }
        }
    }

    private func statusRow(title: String, statusText: String, color: Color) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(statusText)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(color)
        }
    }

    private func badgeColor(for status: HealthKitPermissionStatus) -> Color {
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
        HealthKitSettingsView()
    }
}
