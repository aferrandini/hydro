import Foundation
import SwiftData
#if canImport(CloudKit) && !HYDRO_WIDGET_EXTENSION
import CloudKit
#endif

/// Availability status of the user's private iCloud / CloudKit account.
enum CloudKitAccountState: String, Codable, Equatable, Sendable {
    case available
    case noAccount
    case restricted
    case couldNotDetermine
    case temporarilyUnavailable
    case unavailable

    var localizedLabel: String {
        localizedLabel(locale: nil)
    }

    func localizedLabel(locale: Locale?) -> String {
        switch self {
        case .available:
            return L10n.string("iCloud Available", locale: locale)
        case .noAccount:
            return L10n.string("No iCloud Account", locale: locale)
        case .restricted:
            return L10n.string("Restricted", locale: locale)
        case .couldNotDetermine:
            return L10n.string("Status Unknown", locale: locale)
        case .temporarilyUnavailable:
            return L10n.string("Temporarily Unavailable", locale: locale)
        case .unavailable:
            return L10n.string("Unavailable", locale: locale)
        }
    }
}

/// Abstraction over `CKContainer` enabling deterministic tests without iCloud provisioning.
protocol CloudKitClientProtocol: Sendable {
    func currentAccountState() async -> CloudKitAccountState
}

/// Fallback CloudKit client used in extensions, simulators without provisioning, or test binaries.
struct NoopCloudKitClient: CloudKitClientProtocol {
    func currentAccountState() async -> CloudKitAccountState {
        .unavailable
    }
}

#if canImport(CloudKit) && !HYDRO_WIDGET_EXTENSION
/// Production `CloudKitClientProtocol` inspecting the user's iCloud status for `HydroModelContainerFactory.cloudKitContainerIdentifier`.
struct SystemCloudKitClient: CloudKitClientProtocol {
    func currentAccountState() async -> CloudKitAccountState {
        #if SWIFT_PACKAGE
        return .unavailable
        #else
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return .unavailable
        }
        let container = CKContainer(identifier: HydroModelContainerFactory.cloudKitContainerIdentifier)
        do {
            let status = try await container.accountStatus()
            switch status {
            case .available:
                return .available
            case .noAccount:
                return .noAccount
            case .restricted:
                return .restricted
            case .couldNotDetermine:
                return .couldNotDetermine
            case .temporarilyUnavailable:
                return .temporarilyUnavailable
            @unknown default:
                return .couldNotDetermine
            }
        } catch {
            return .unavailable
        }
        #endif
    }
}
#endif

/// Opt-in CloudKit private database sync coordinator (`iCloud.com.ferrandini.hydro.app`).
/// Preserves local-first execution when disabled, falls back safely on provisioning/account failure,
/// and passively refreshes WidgetKit snapshots when remote CloudKit changes arrive.
@MainActor
final class CloudKitSyncService: ObservableObject {
    static let shared = CloudKitSyncService()

    static let syncEnabledDefaultsKey = "hydro.icloud.syncEnabled.v1"
    private static let remoteChangeNotificationName = Notification.Name("NSPersistentStoreRemoteChangeNotification")

    @Published private(set) var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.syncEnabledDefaultsKey)
        }
    }
    @Published private(set) var accountState: CloudKitAccountState = .couldNotDetermine
    @Published private(set) var activeAtLaunchEnabled: Bool
    @Published private(set) var didFallbackToLocalStore: Bool = false
    @Published private(set) var lastRemoteSyncDate: Date?
    @Published private(set) var isCheckingAccount: Bool = false

    var requiresRestartToApply: Bool {
        isEnabled != activeAtLaunchEnabled
    }

    private let client: any CloudKitClientProtocol
    private let defaults: UserDefaults
    private weak var modelContainer: ModelContainer?
    nonisolated(unsafe) private var remoteChangeObserver: NSObjectProtocol?

    init(
        client: (any CloudKitClientProtocol)? = nil,
        defaults: UserDefaults? = nil
    ) {
        if let client {
            self.client = client
        } else {
            #if canImport(CloudKit) && !HYDRO_WIDGET_EXTENSION
            self.client = SystemCloudKitClient()
            #else
            self.client = NoopCloudKitClient()
            #endif
        }

        #if os(iOS) || os(watchOS)
        let resolvedDefaults = defaults ?? HydroWidgetStore.sharedDefaults()
        #else
        let resolvedDefaults = defaults ?? .standard
        #endif
        self.defaults = resolvedDefaults

        let storedEnabled = resolvedDefaults.bool(forKey: Self.syncEnabledDefaultsKey)
        self.isEnabled = storedEnabled
        self.activeAtLaunchEnabled = storedEnabled
    }

    deinit {
        if let remoteChangeObserver {
            NotificationCenter.default.removeObserver(remoteChangeObserver)
        }
    }

    static func isEnabledInDefaults(_ defaults: UserDefaults = HydroWidgetStore.sharedDefaults()) -> Bool {
        defaults.bool(forKey: syncEnabledDefaultsKey)
    }

    /// Registers the active `ModelContainer` and launch-time CloudKit state, installing a passive remote-change observer.
    func configure(
        modelContainer: ModelContainer,
        activeCloudKitEnabled: Bool,
        didFallbackFromCloudKit: Bool
    ) {
        self.modelContainer = modelContainer
        self.activeAtLaunchEnabled = activeCloudKitEnabled
        self.didFallbackToLocalStore = didFallbackFromCloudKit

        if remoteChangeObserver == nil {
            remoteChangeObserver = NotificationCenter.default.addObserver(
                forName: Self.remoteChangeNotificationName,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleRemoteStoreChange()
                }
            }
        }
    }

    /// Toggles opt-in iCloud Sync preference. Changes take effect cleanly on next app launch.
    func setSyncEnabled(_ enabled: Bool) {
        isEnabled = enabled
    }

    /// Refreshes the user's iCloud account availability via `CloudKitClientProtocol`.
    func refreshAccountState() async {
        isCheckingAccount = true
        defer { isCheckingAccount = false }
        accountState = await client.currentAccountState()
    }

    private func handleRemoteStoreChange() {
        guard activeAtLaunchEnabled, !didFallbackToLocalStore, let modelContainer else {
            return
        }
        lastRemoteSyncDate = .now
        let service = HydrationService(
            modelContext: modelContainer.mainContext,
            watchSyncManager: nil,
            defaults: defaults,
            widgetDefaults: defaults
        )
        service.refreshWidgetSnapshot(
            dailyGoalMl: HydroWidgetStore.effectiveDailyGoalMl(userDefaults: defaults),
            forceReload: false
        )
    }
}
