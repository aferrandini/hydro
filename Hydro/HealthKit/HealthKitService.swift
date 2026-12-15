import Foundation
import SwiftData
#if canImport(HealthKit) && !HYDRO_WIDGET_EXTENSION && !os(watchOS)
import HealthKit
#endif

/// Authorization state for HealthKit `dietaryWater` access.
enum HealthKitPermissionStatus: String, Codable, Equatable, Sendable {
    case unavailable
    case notDetermined
    case authorized
    case denied

    var localizedLabel: String {
        localizedLabel(locale: nil)
    }

    func localizedLabel(locale: Locale?) -> String {
        switch self {
        case .unavailable:
            return L10n.string("Unavailable", locale: locale)
        case .notDetermined:
            return L10n.string("Not Requested", locale: locale)
        case .authorized:
            return L10n.string("Authorized", locale: locale)
        case .denied:
            return L10n.string("Denied", locale: locale)
        }
    }
}

/// Separate read and write authorization visibility for Apple Health `dietaryWater`.
struct HealthKitAuthorizationSummary: Equatable, Sendable {
    let isAvailable: Bool
    let writeStatus: HealthKitPermissionStatus
    let readStatus: HealthKitPermissionStatus

    static let unavailable = HealthKitAuthorizationSummary(
        isAvailable: false,
        writeStatus: .unavailable,
        readStatus: .unavailable
    )

    static let notDetermined = HealthKitAuthorizationSummary(
        isAvailable: true,
        writeStatus: .notDetermined,
        readStatus: .notDetermined
    )
}

/// Platform-independent representation of a HealthKit `dietaryWater` sample.
struct HealthKitSampleRecord: Equatable, Identifiable, Sendable {
    let id: UUID
    let amountMl: Double
    let startDate: Date
    let endDate: Date
    let sourceBundleIdentifier: String?
    let syncIdentifier: String?
    let syncVersion: Int?
    let metadataOrigin: String?

    init(
        id: UUID,
        amountMl: Double,
        startDate: Date,
        endDate: Date? = nil,
        sourceBundleIdentifier: String? = nil,
        syncIdentifier: String? = nil,
        syncVersion: Int? = nil,
        metadataOrigin: String? = nil
    ) {
        self.id = id
        self.amountMl = amountMl
        self.startDate = startDate
        self.endDate = endDate ?? startDate
        self.sourceBundleIdentifier = sourceBundleIdentifier
        self.syncIdentifier = syncIdentifier
        self.syncVersion = syncVersion
        self.metadataOrigin = metadataOrigin
    }
}

/// Abstraction over `HKHealthStore` enabling full deterministic testing without hardware HealthKit.
protocol HealthKitClientProtocol: Sendable {
    var isHealthDataAvailable: Bool { get }
    func currentAuthorizationSummary() async -> HealthKitAuthorizationSummary
    func requestAuthorization() async throws -> HealthKitAuthorizationSummary
    func saveDietaryWaterSample(
        logID: UUID,
        amountMl: Double,
        date: Date,
        syncIdentifier: String,
        syncVersion: Int
    ) async throws
    func deleteDietaryWaterSample(syncIdentifier: String) async throws
    func fetchDietaryWaterSamples(from startDate: Date, to endDate: Date) async throws -> [HealthKitSampleRecord]
    func workoutAuthorizationStatus() async -> HealthKitPermissionStatus
    func requestWorkoutAuthorization() async throws -> HealthKitPermissionStatus
    func fetchWorkouts(from startDate: Date, to endDate: Date) async throws -> [WorkoutActivitySample]
}

/// Persisted sync ledger preventing duplicate HealthKit exports and repeated external imports.
struct HealthKitSyncLedger: Codable, Equatable, Sendable {
    var exportedLogVersions: [String: Int]
    var importedExternalSampleIDs: Set<String>

    init(
        exportedLogVersions: [String: Int] = [:],
        importedExternalSampleIDs: Set<String> = []
    ) {
        self.exportedLogVersions = exportedLogVersions
        self.importedExternalSampleIDs = importedExternalSampleIDs
    }
}

/// Fallback client when HealthKit is unavailable on the current platform/target.
struct NoopHealthKitClient: HealthKitClientProtocol {
    var isHealthDataAvailable: Bool { false }

    func currentAuthorizationSummary() async -> HealthKitAuthorizationSummary {
        .unavailable
    }

    func requestAuthorization() async throws -> HealthKitAuthorizationSummary {
        .unavailable
    }

    func saveDietaryWaterSample(
        logID: UUID,
        amountMl: Double,
        date: Date,
        syncIdentifier: String,
        syncVersion: Int
    ) async throws {}

    func deleteDietaryWaterSample(syncIdentifier: String) async throws {}

    func fetchDietaryWaterSamples(from startDate: Date, to endDate: Date) async throws -> [HealthKitSampleRecord] {
        []
    }

    func workoutAuthorizationStatus() async -> HealthKitPermissionStatus {
        .unavailable
    }

    func requestWorkoutAuthorization() async throws -> HealthKitPermissionStatus {
        .unavailable
    }

    func fetchWorkouts(from startDate: Date, to endDate: Date) async throws -> [WorkoutActivitySample] {
        []
    }
}

#if canImport(HealthKit) && !HYDRO_WIDGET_EXTENSION && !os(watchOS)
/// Production `HealthKitClientProtocol` backed by `HKHealthStore` for `HKQuantityType(.dietaryWater)` and `HKWorkoutType`.
final class SystemHealthKitClient: HealthKitClientProtocol, @unchecked Sendable {
    private let healthStore = HKHealthStore()
    private let waterType = HKQuantityType(.dietaryWater)
    private let workoutType = HKWorkoutType.workoutType()

    var isHealthDataAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    func currentAuthorizationSummary() async -> HealthKitAuthorizationSummary {
        guard isHealthDataAvailable else { return .unavailable }

        let writeStatus: HealthKitPermissionStatus
        switch healthStore.authorizationStatus(for: waterType) {
        case .sharingAuthorized:
            writeStatus = .authorized
        case .sharingDenied:
            writeStatus = .denied
        case .notDetermined:
            writeStatus = .notDetermined
        @unknown default:
            writeStatus = .notDetermined
        }

        // Apple hides read denial from apps; check whether an authorization prompt has already occurred.
        let readStatus: HealthKitPermissionStatus
        if writeStatus == .authorized {
            readStatus = .authorized
        } else {
            let requestStatus = (try? await healthStore.statusForAuthorizationRequest(
                toShare: [waterType],
                read: [waterType]
            )) ?? .shouldRequest
            readStatus = requestStatus == .unnecessary ? .authorized : .notDetermined
        }

        return HealthKitAuthorizationSummary(
            isAvailable: true,
            writeStatus: writeStatus,
            readStatus: readStatus
        )
    }

    func requestAuthorization() async throws -> HealthKitAuthorizationSummary {
        guard isHealthDataAvailable else { return .unavailable }
        try await healthStore.requestAuthorization(toShare: [waterType], read: [waterType])
        return await currentAuthorizationSummary()
    }

    func saveDietaryWaterSample(
        logID: UUID,
        amountMl: Double,
        date: Date,
        syncIdentifier: String,
        syncVersion: Int
    ) async throws {
        guard isHealthDataAvailable else { return }
        let quantity = HKQuantity(unit: .literUnit(with: .milli), doubleValue: amountMl)
        let metadata: [String: Any] = [
            HKMetadataKeySyncIdentifier: syncIdentifier,
            HKMetadataKeySyncVersion: syncVersion,
            HealthKitService.originMetadataKey: HealthKitService.originMetadataValue
        ]
        let sample = HKQuantitySample(
            type: waterType,
            quantity: quantity,
            start: date,
            end: date,
            metadata: metadata
        )
        try await healthStore.save(sample)
    }

    func deleteDietaryWaterSample(syncIdentifier: String) async throws {
        guard isHealthDataAvailable else { return }
        let predicate = HKQuery.predicateForObjects(
            withMetadataKey: HKMetadataKeySyncIdentifier,
            allowedValues: [syncIdentifier]
        )
        _ = try await healthStore.deleteObjects(of: waterType, predicate: predicate)
    }

    func fetchDietaryWaterSamples(from startDate: Date, to endDate: Date) async throws -> [HealthKitSampleRecord] {
        guard isHealthDataAvailable else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: waterType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
        )
        let samples = try await descriptor.result(for: healthStore)
        let mlUnit = HKUnit.literUnit(with: .milli)
        return samples.map { sample in
            let amountMl = sample.quantity.doubleValue(for: mlUnit)
            let syncID = sample.metadata?[HKMetadataKeySyncIdentifier] as? String
            let syncVersion = (sample.metadata?[HKMetadataKeySyncVersion] as? NSNumber)?.intValue
            let origin = sample.metadata?[HealthKitService.originMetadataKey] as? String
            return HealthKitSampleRecord(
                id: sample.uuid,
                amountMl: amountMl,
                startDate: sample.startDate,
                endDate: sample.endDate,
                sourceBundleIdentifier: sample.sourceRevision.source.bundleIdentifier,
                syncIdentifier: syncID,
                syncVersion: syncVersion,
                metadataOrigin: origin
            )
        }
    }

    func workoutAuthorizationStatus() async -> HealthKitPermissionStatus {
        guard isHealthDataAvailable else { return .unavailable }
        let requestStatus = (try? await healthStore.statusForAuthorizationRequest(
            toShare: [],
            read: [workoutType]
        )) ?? .shouldRequest
        return requestStatus == .unnecessary ? .authorized : .notDetermined
    }

    func requestWorkoutAuthorization() async throws -> HealthKitPermissionStatus {
        guard isHealthDataAvailable else { return .unavailable }
        try await healthStore.requestAuthorization(toShare: [], read: [workoutType])
        return await workoutAuthorizationStatus()
    }

    func fetchWorkouts(from startDate: Date, to endDate: Date) async throws -> [WorkoutActivitySample] {
        guard isHealthDataAvailable else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
        )
        let workouts = try await descriptor.result(for: healthStore)
        let energyUnit = HKUnit.kilocalorie()
        let activeEnergyType = HKQuantityType(.activeEnergyBurned)

        return workouts.map { workout in
            let energyKcal = workout.statistics(for: activeEnergyType)?
                .sumQuantity()?
                .doubleValue(for: energyUnit)
            return WorkoutActivitySample(
                id: workout.uuid,
                startDate: workout.startDate,
                endDate: workout.endDate,
                durationMinutes: max(0.0, workout.duration / 60.0),
                activeEnergyKcal: energyKcal
            )
        }
    }
}
#endif

/// Coordinates privacy-first, opt-in two-way HealthKit (`dietaryWater`) synchronization with strict loop/duplicate prevention.
@MainActor
final class HealthKitService: ObservableObject {
    static let shared = HealthKitService()

    nonisolated static let syncIdentifierPrefix = "hydro.waterlog."
    nonisolated static let originMetadataKey = "HydroOrigin"
    nonisolated static let originMetadataValue = "Hydro"

    private static let enabledDefaultsKey = "hydro.healthkit.enabled.v1"
    private static let ledgerDefaultsKey = "hydro.healthkit.ledger.v1"
    private static let lastSyncDefaultsKey = "hydro.healthkit.lastSyncDate.v1"

    @Published var isHealthKitEnabled: Bool {
        didSet {
            defaults.set(isHealthKitEnabled, forKey: Self.enabledDefaultsKey)
        }
    }
    @Published private(set) var authorizationSummary: HealthKitAuthorizationSummary
    @Published private(set) var workoutAuthorizationStatus: HealthKitPermissionStatus = .notDetermined
    @Published private(set) var lastSyncDate: Date?
    @Published private(set) var externalTodayIntakeMl: Double = 0
    @Published private(set) var externalSampleCount: Int = 0
    @Published private(set) var isSyncing: Bool = false
    @Published private(set) var lastErrorMessage: String?

    private let client: any HealthKitClientProtocol
    private let defaults: UserDefaults
    private let appBundleIdentifier: String?
    private var modelContainer: ModelContainer?
    private weak var hydrationService: HydrationService?
    nonisolated(unsafe) private var mutationObserver: NSObjectProtocol?
    private var isPerformingImportPass = false
    private var activeSyncTask: Task<Void, Never>?

    init(
        client: (any HealthKitClientProtocol)? = nil,
        defaults: UserDefaults? = nil,
        appBundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) {
        if let client {
            self.client = client
        } else {
            #if canImport(HealthKit) && !HYDRO_WIDGET_EXTENSION && !os(watchOS)
            self.client = SystemHealthKitClient()
            #else
            self.client = NoopHealthKitClient()
            #endif
        }

        #if os(iOS)
        let resolvedDefaults = defaults ?? HydroWidgetStore.sharedDefaults()
        #else
        let resolvedDefaults = defaults ?? .standard
        #endif
        self.defaults = resolvedDefaults
        self.appBundleIdentifier = appBundleIdentifier

        self.isHealthKitEnabled = resolvedDefaults.bool(forKey: Self.enabledDefaultsKey)
        self.lastSyncDate = resolvedDefaults.object(forKey: Self.lastSyncDefaultsKey) as? Date
        self.authorizationSummary = self.client.isHealthDataAvailable ? .notDetermined : .unavailable
    }

    deinit {
        if let mutationObserver {
            NotificationCenter.default.removeObserver(mutationObserver)
        }
    }

    /// Connects the shared SwiftData `ModelContainer` and `HydrationService` for automatic opt-in sync.
    func configure(modelContainer: ModelContainer, hydrationService: HydrationService) {
        self.modelContainer = modelContainer
        self.hydrationService = hydrationService

        if mutationObserver == nil {
            mutationObserver = NotificationCenter.default.addObserver(
                forName: HydrationService.didMutateLogsNotification,
                object: hydrationService,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isHealthKitEnabled, !self.isPerformingImportPass else { return }
                    await self.syncNow()
                }
            }
        }
    }

    /// Deterministic sync identifier preventing duplicate HealthKit entries across edits.
    static func syncIdentifier(for logID: UUID) -> String {
        "\(syncIdentifierPrefix)\(logID.uuidString)"
    }

    /// Deterministic integer sync version derived from `updatedAt ?? timestamp`.
    static func syncVersion(for log: WaterLog) -> Int {
        let base = Int((log.updatedAt ?? log.timestamp).timeIntervalSince1970)
        let editBump = log.updatedAt != nil ? 1 : 0
        return max(1, base + editBump)
    }

    /// Distinguishes Hydro-created HealthKit samples from third-party/Apple Health samples.
    static func isHydroSample(
        _ sample: HealthKitSampleRecord,
        appBundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> Bool {
        if let syncID = sample.syncIdentifier, syncID.hasPrefix(syncIdentifierPrefix) {
            return true
        }
        if sample.metadataOrigin == originMetadataValue {
            return true
        }
        if let appBundleIdentifier, !appBundleIdentifier.isEmpty,
           sample.sourceBundleIdentifier == appBundleIdentifier {
            return true
        }
        return false
    }

    /// Refreshes current read/write HealthKit authorization state without prompting the user.
    func refreshAuthorizationStatus() async {
        authorizationSummary = await client.currentAuthorizationSummary()
        workoutAuthorizationStatus = await client.workoutAuthorizationStatus()
    }

    /// Requests read-only workout authorization (`HKWorkoutType`) solely on explicit user opt-in.
    @discardableResult
    func requestWorkoutAuthorization() async -> HealthKitPermissionStatus {
        guard client.isHealthDataAvailable else {
            workoutAuthorizationStatus = .unavailable
            return .unavailable
        }
        do {
            workoutAuthorizationStatus = try await client.requestWorkoutAuthorization()
        } catch {
            lastErrorMessage = error.localizedDescription
            workoutAuthorizationStatus = await client.workoutAuthorizationStatus()
        }
        return workoutAuthorizationStatus
    }

    /// Fetches workouts in the requested window without prompting the user.
    func fetchWorkouts(from startDate: Date, to endDate: Date) async throws -> [WorkoutActivitySample] {
        try await client.fetchWorkouts(from: startDate, to: endDate)
    }

    /// Opt-in entry point: requests HealthKit authorization only on explicit user action, then syncs if granted.
    @discardableResult
    func enableAndAuthorize() async -> Bool {
        lastErrorMessage = nil
        isHealthKitEnabled = true

        guard client.isHealthDataAvailable else {
            authorizationSummary = .unavailable
            isHealthKitEnabled = false
            return false
        }

        do {
            authorizationSummary = try await client.requestAuthorization()
            if authorizationSummary.writeStatus == .authorized || authorizationSummary.readStatus == .authorized {
                await syncNow()
                return true
            }
            return false
        } catch {
            lastErrorMessage = error.localizedDescription
            authorizationSummary = await client.currentAuthorizationSummary()
            return false
        }
    }

    /// Disables HealthKit syncing without modifying or deleting any local Hydro records.
    func disableHealthKit() {
        isHealthKitEnabled = false
        lastErrorMessage = nil
    }

    /// Performs a safe, loop-free synchronization pass:
    /// 1) Exports new/updated Hydro logs and deletes removed Hydro logs from HealthKit (when write authorized).
    /// 2) Imports external `dietaryWater` samples (excluding Hydro-origin samples & already-imported UUIDs).
    func syncNow(
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) async {
        guard isHealthKitEnabled else { return }
        if let existingTask = activeSyncTask {
            await existingTask.value
            return
        }

        let task = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            await self.performSyncPass(referenceDate: referenceDate, calendar: calendar)
        }
        activeSyncTask = task
        await task.value
        activeSyncTask = nil
    }

    private func performSyncPass(
        referenceDate: Date,
        calendar: Calendar
    ) async {
        guard isHealthKitEnabled, !isSyncing else { return }
        isSyncing = true
        lastErrorMessage = nil
        defer { isSyncing = false }

        authorizationSummary = await client.currentAuthorizationSummary()
        guard authorizationSummary.isAvailable else { return }

        guard let modelContainer, let hydrationService else { return }

        var ledger = loadLedger()
        let context = modelContainer.mainContext
        let lookbackStart = calendar.date(byAdding: .day, value: -30, to: calendar.startOfDay(for: referenceDate))
            ?? referenceDate.addingTimeInterval(-30 * 86400)
        let endOfWindow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: referenceDate))
            ?? referenceDate.addingTimeInterval(86400)

        // Step 1: Export Hydro logs -> HealthKit (write permission required, never re-export external samples)
        if authorizationSummary.writeStatus == .authorized {
            let descriptor = FetchDescriptor<WaterLog>(
                predicate: #Predicate<WaterLog> { $0.timestamp >= lookbackStart },
                sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
            )
            let localLogs = (try? context.fetch(descriptor)) ?? []
            var exportableByID: [String: WaterLog] = [:]

            for log in localLogs {
                guard log.source != IntakeSource.healthKitExternal.rawValue else { continue }
                let idKey = log.id.uuidString
                exportableByID[idKey] = log

                let version = Self.syncVersion(for: log)
                if ledger.exportedLogVersions[idKey] == version {
                    continue
                }

                do {
                    try await client.saveDietaryWaterSample(
                        logID: log.id,
                        amountMl: log.amountMl,
                        date: log.timestamp,
                        syncIdentifier: Self.syncIdentifier(for: log.id),
                        syncVersion: version
                    )
                    ledger.exportedLogVersions[idKey] = version
                } catch {
                    lastErrorMessage = error.localizedDescription
                }
            }

            // Remove HealthKit samples whose Hydro log was deleted locally
            let deletedKeys = ledger.exportedLogVersions.keys.filter { exportableByID[$0] == nil }
            for deletedKey in deletedKeys {
                if let uuid = UUID(uuidString: deletedKey) {
                    try? await client.deleteDietaryWaterSample(syncIdentifier: Self.syncIdentifier(for: uuid))
                }
                ledger.exportedLogVersions.removeValue(forKey: deletedKey)
            }
        }

        // Step 2: Import external HealthKit samples -> Hydro (never re-import Hydro samples or processed UUIDs)
        if authorizationSummary.readStatus != .denied && authorizationSummary.readStatus != .unavailable {
            let importStart = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: referenceDate))
                ?? referenceDate.addingTimeInterval(-7 * 86400)
            do {
                let fetchedSamples = try await client.fetchDietaryWaterSamples(from: importStart, to: endOfWindow)
                let externalSamples = fetchedSamples.filter {
                    !Self.isHydroSample($0, appBundleIdentifier: appBundleIdentifier)
                        && $0.amountMl.isFinite
                        && $0.amountMl > 0
                        && $0.amountMl <= HydrationCalculator.maxSingleIntakeMl
                }

                let todayExternal = externalSamples.filter {
                    calendar.isDate($0.startDate, inSameDayAs: referenceDate)
                }
                externalTodayIntakeMl = todayExternal.reduce(0.0) { $0 + $1.amountMl }
                externalSampleCount = todayExternal.count

                isPerformingImportPass = true
                defer { isPerformingImportPass = false }

                for sample in externalSamples {
                    let key = sample.id.uuidString
                    guard !ledger.importedExternalSampleIDs.contains(key) else { continue }

                    do {
                        _ = try hydrationService.addLog(
                            id: sample.id,
                            amountMl: sample.amountMl,
                            containerType: ContainerPreset.custom.rawValue,
                            timestamp: sample.startDate,
                            source: .healthKitExternal,
                            container: nil
                        )
                    } catch HydrationValidationError.duplicateLogID {
                        // Already present in SwiftData; record in ledger so future passes skip cleanly.
                    } catch {
                        lastErrorMessage = error.localizedDescription
                    }
                    ledger.importedExternalSampleIDs.insert(key)
                }
            } catch {
                lastErrorMessage = error.localizedDescription
            }
        }

        saveLedger(ledger)
        let syncedAt = Date.now
        lastSyncDate = syncedAt
        defaults.set(syncedAt, forKey: Self.lastSyncDefaultsKey)
    }

    func ledgerSnapshot() -> HealthKitSyncLedger {
        loadLedger()
    }

    // MARK: - Ledger Persistence

    private func loadLedger() -> HealthKitSyncLedger {
        guard let data = defaults.data(forKey: Self.ledgerDefaultsKey),
              let decoded = try? JSONDecoder().decode(HealthKitSyncLedger.self, from: data) else {
            return HealthKitSyncLedger()
        }
        return decoded
    }

    private func saveLedger(_ ledger: HealthKitSyncLedger) {
        if let data = try? JSONEncoder().encode(ledger) {
            defaults.set(data, forKey: Self.ledgerDefaultsKey)
        }
    }
}
