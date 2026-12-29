import HealthKit

/// Narrow system seam allows authorization tests without opening a personal Health store.
@MainActor
protocol HealthAuthorizationStore: AnyObject {
    var isAvailable: Bool { get }
    func availableForRequest() async -> Bool
    func permissionStatus(for type: HealthWriteType) async -> HKAuthorizationStatus?
    func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus
    func requestAuthorization(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async throws
}

extension HealthAuthorizationStore {
    func availableForRequest() async -> Bool { isAvailable }
    func permissionStatus(for type: HealthWriteType) async -> HKAuthorizationStatus? {
        guard isAvailable else { return nil }
        return authorizationStatus(for: AppleHealthKitClient.quantityType(for: type))
    }
}

@MainActor
private final class AppleHealthAuthorizationStore: HealthAuthorizationStore, HealthSampleStore, HealthDeletionStore {
    private let store = HKHealthStore()
    var earliestCleanupDate: Date? {
        #if os(watchOS)
        store.earliestPermittedSampleDate()
        #else
        nil
        #endif
    }
    func save(_ sample: HKQuantitySample) async throws {
        try await store.save(sample)
        wateredLog("Health | HealthKit sample saved")
    }

    func deleteVerified(_ target: HealthDeletionTarget) async throws {
        try await VerifiedHealthDeletion.remove(target, store: store)
    }

    func cleanupAccess(for type: HealthWriteType) async -> (allowed: Bool, earliest: Date?) {
        await Self.access(type, store: store)
    }

    @concurrent private static func access(_ type: HealthWriteType, store: HKHealthStore) async -> (Bool, Date?) {
        let allowed = store.authorizationStatus(for: AppleHealthKitClient.quantityType(for: type)) == .sharingAuthorized
        #if os(watchOS)
        return (allowed, store.earliestPermittedSampleDate())
        #else
        return (allowed, nil)
        #endif
    }

    @concurrent func availableForRequest() async -> Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    @concurrent func permissionStatus(for type: HealthWriteType) async -> HKAuthorizationStatus? {
        wateredLog("Health | Permission lookup started")
        defer { wateredLog("Health | Permission lookup finished") }
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        return store.authorizationStatus(for: AppleHealthKitClient.quantityType(for: type))
    }

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus {
        store.authorizationStatus(for: type)
    }

    @concurrent func requestAuthorization(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async throws {
        try await store.requestAuthorization(toShare: toShare, read: read)
    }
}

@MainActor
protocol HealthSampleStore: AnyObject {
    func save(_ sample: HKQuantitySample) async throws
}

@MainActor
protocol HealthDeletionStore: AnyObject {
    var earliestCleanupDate: Date? { get }
    func cleanupAccess(for type: HealthWriteType) async -> (allowed: Bool, earliest: Date?)
    func deleteVerified(_ target: HealthDeletionTarget) async throws
}

/// Owns one system store for the app lifetime. App opt-in remains a persistence concern.
@MainActor
final class AppleHealthKitClient: HealthExportClient {
    private let store: any HealthAuthorizationStore
    private var isRequesting = false
    private(set) var knownWriteGrants: Set<HealthWriteType> = []

    func publishPermissions(_ statuses: [HealthWriteType: HealthWriteAuthorization]) {
        knownWriteGrants = Set(statuses.compactMap { $0.value == .authorized ? $0.key : nil })
    }

    private(set) var queueOwner: HealthQueueOwner = .isolated

    private var ownerTask: Task<Void, Error>?

    init() {
        store = AppleHealthAuthorizationStore()
        queueOwner = .unavailable
        startOwnerLookup()
    }

    /// Launch and worker activation share one lookup. A failed lookup can be retried.
    private func startOwnerLookup() {
        ownerTask = Task { [weak self] in
            defer { self?.ownerTask = nil }
            let owner = try await HealthQueueOwner.load()
            self?.queueOwner = owner
        }
    }

    func prepareQueueOwner() async throws {
        guard queueOwner == .unavailable else { return }
        if ownerTask == nil { startOwnerLookup() }
        try await ownerTask?.value
    }

    init(store: any HealthAuthorizationStore) { self.store = store }

    func authorization(for type: HealthWriteType) -> HealthWriteAuthorization {
        let status: HealthWriteAuthorization = store.isAvailable
            ? Self.map(store.authorizationStatus(for: Self.quantityType(for: type))) : .unavailable
        if status != .authorized { knownWriteGrants.remove(type) }
        return status
    }

    func permissionStatus(for type: HealthWriteType) async -> HealthWriteAuthorization {
        guard let status = await store.permissionStatus(for: type) else { return .unavailable }
        return Self.map(status)
    }

    private static func map(_ status: HKAuthorizationStatus) -> HealthWriteAuthorization {
        switch status {
        case .notDetermined: return .notDetermined
        case .sharingAuthorized: return .authorized
        case .sharingDenied: return .denied
        @unknown default: return .unknown
        }
    }

    func requestWriteAuthorization() async throws {
        guard !isRequesting else { throw HealthAuthorizationError.requestInProgress }
        isRequesting = true
        defer { isRequesting = false }
        do {
            guard await store.availableForRequest() else { throw HealthAuthorizationError.unavailable }
            try Task.checkCancellation()
            try await store.requestAuthorization(
                toShare: Set(HealthWriteType.allCases.map { Self.quantityType(for: $0) }),
                read: []
            )
        } catch {
            if error is CancellationError || error is HealthAuthorizationError { throw error }
            let failure = error as NSError
            if failure.domain == HKErrorDomain {
                switch failure.code {
                case HKError.Code.errorHealthDataUnavailable.rawValue:
                    throw HealthAuthorizationError.unavailable
                case HKError.Code.errorHealthDataRestricted.rawValue:
                    throw HealthAuthorizationError.restricted
                default: break
                }
            }
            throw HealthAuthorizationError.requestFailed
        }
    }

    /// Writes one frozen specification after checking current write permission and factory validation.
    /// Never prompts or checks app opt-in; the coordinator owns eligibility and durable acknowledgement.
    /// - Parameter specification: Captured sample values to construct without recalculation.
    /// - Throws: `HealthExportFailure.authorization` for missing permission or platform access failures,
    ///   `.invalidPayload` for factory rejection or a platform invalid-argument error, and `.temporary`
    ///   for an unavailable writer or other platform errors. Raw platform errors do not escape.
    func save(_ specification: HealthSampleSpecification) async throws {
        guard authorization(for: specification.type) == .authorized else { throw HealthExportFailure.authorization }
        let sample: HKQuantitySample
        do { sample = try HealthSampleFactory.makeSample(from: specification) }
        catch { throw HealthExportFailure.invalidPayload }
        guard let writer = store as? any HealthSampleStore else { throw HealthExportFailure.temporary }
        do { try await writer.save(sample) }
        catch { throw Self.exportFailure(for: error) }
    }

    var earliestCleanupDate: Date? { (store as? any HealthDeletionStore)?.earliestCleanupDate }

    func cleanupAccess(for type: HealthWriteType) async -> (allowed: Bool, earliest: Date?) {
        guard let deletionStore = store as? any HealthDeletionStore else { return (false, nil) }
        return await deletionStore.cleanupAccess(for: type)
    }

    /// A missing, ambiguous or mismatched sample never permits a broader deletion.
    func delete(_ target: HealthDeletionTarget) async throws {
        guard target.isValid, let sample = target.sample,
              (try? HealthSampleFactory.makeSample(from: sample)) != nil else {
            throw HealthExportFailure.invalidPayload
        }
        guard let deletionStore = store as? any HealthDeletionStore else { throw HealthExportFailure.temporary }
        do { try await deletionStore.deleteVerified(target) }
        catch let failure as HealthExportFailure { throw failure }
        catch { throw Self.exportFailure(for: error) }
    }

    private static func exportFailure(for error: Error) -> HealthExportFailure {
        let failure = error as NSError
        if failure.domain == HKErrorDomain {
            switch failure.code {
            case HKError.Code.errorAuthorizationDenied.rawValue,
                 HKError.Code.errorAuthorizationNotDetermined.rawValue,
                 HKError.Code.errorHealthDataRestricted.rawValue,
                 HKError.Code.errorHealthDataUnavailable.rawValue:
                return .authorization
            case HKError.Code.errorInvalidArgument.rawValue:
                return .invalidPayload
            default: break
            }
        }
        return .temporary
    }

    nonisolated static func quantityType(for type: HealthWriteType) -> HKQuantityType {
        switch type {
        case .water: return HKQuantityType(.dietaryWater)
        case .caffeine: return HKQuantityType(.dietaryCaffeine)
        case .alcohol: return HKQuantityType(.numberOfAlcoholicBeverages)
        }
    }
}
