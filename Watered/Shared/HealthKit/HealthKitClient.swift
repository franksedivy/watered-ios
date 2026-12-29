import Foundation

/// The reviewed write scope. App opt-in is a separate, persisted lifecycle decision.
nonisolated enum HealthWriteType: String, Codable, CaseIterable, Hashable, Sendable {
    // Persisted identity components; preserve these values when renaming Swift cases.
    case water = "water"
    case caffeine = "caffeine"
    case alcohol = "alcohol"
}

nonisolated enum HealthWriteAuthorization: Equatable, Sendable {
    case notDetermined, authorized, denied, unavailable
    /// A future platform status must never be treated as permission.
    case unknown
}

/// Non-sensitive operation failures; never retain HealthKit payloads or error descriptions.
nonisolated enum HealthAuthorizationError: Error, Equatable {
    case unavailable, restricted, requestFailed, requestInProgress
}

/// Exposes per-type write permission independently of the app's persisted export preference.
@MainActor
protocol HealthKitClient: AnyObject {
    var queueOwner: HealthQueueOwner { get }
    /// Memory only. Drink creation must never ask the system for permission.
    var knownWriteGrants: Set<HealthWriteType> { get }
    func publishPermissions(_ statuses: [HealthWriteType: HealthWriteAuthorization])
    func prepareQueueOwner() async throws
    /// Returns the current write-permission state without prompting or changing app opt-in.
    /// An authorized result does not establish export eligibility or successful sample delivery.
    func authorization(for type: HealthWriteType) -> HealthWriteAuthorization
    /// Refreshes the grant snapshot without blocking the main actor.
    func permissionStatus(for type: HealthWriteType) async -> HealthWriteAuthorization
    /// Requests permission to write water, caffeine and alcoholic-beverage quantities, with no read access.
    /// Call only in response to an explicit permission action, never launch, save or retry.
    /// Successful completion does not imply any grant; callers must refresh each type with
    /// `permissionStatus(for:)`. This request does not change the persisted app opt-in preference.
    /// - Throws: A `HealthAuthorizationError` for an unavailable or restricted service,
    ///   a failed request or an overlapping request; denial is represented by per-type status.
    func requestWriteAuthorization() async throws
}

extension HealthKitClient {
    func publishPermissions(_ statuses: [HealthWriteType: HealthWriteAuthorization]) {}

    // In-memory clients can read immediately.
    func permissionStatus(for type: HealthWriteType) async -> HealthWriteAuthorization {
        authorization(for: type)
    }

    var queueOwner: HealthQueueOwner { .isolated }
    func prepareQueueOwner() async throws {}
}

/// Controllable, HealthKit-free dependency for previews and isolated tests.
@MainActor
final class FakeHealthKitClient: HealthKitClient {
    var statuses: [HealthWriteType: HealthWriteAuthorization]
    var requestError: HealthAuthorizationError?
    private(set) var requestCount = 0

    init(statuses: [HealthWriteType: HealthWriteAuthorization] = [:]) {
        self.statuses = statuses
    }

    var knownWriteGrants: Set<HealthWriteType> {
        Set(statuses.compactMap { $0.value == .authorized ? $0.key : nil })
    }

    func authorization(for type: HealthWriteType) -> HealthWriteAuthorization {
        statuses[type] ?? .unavailable
    }

    func requestWriteAuthorization() async throws {
        requestCount += 1
        if let requestError { throw requestError }
    }
}

nonisolated enum HealthExportFailure: Error, Equatable {
    case temporary, authorization, invalidPayload, unconfirmedRemoval
}

@MainActor
protocol HealthExportClient: HealthKitClient {
    /// Writes one frozen type. Never requests permission; raw platform errors stay private.
    func save(_ specification: HealthSampleSpecification) async throws
    /// A device limit on local sample visibility. Nil means no window check is needed.
    var earliestCleanupDate: Date? { get }
    func cleanupAccess(for type: HealthWriteType) async -> (allowed: Bool, earliest: Date?)
    /// Return normally only for confirmed removal. Zero results throw unconfirmedRemoval.
    func delete(_ target: HealthDeletionTarget) async throws
}

extension HealthExportClient {
    var earliestCleanupDate: Date? { nil }
    func cleanupAccess(for type: HealthWriteType) async -> (allowed: Bool, earliest: Date?) {
        (authorization(for: type) == .authorized, earliestCleanupDate)
    }
}

extension FakeHealthKitClient: HealthExportClient {
    func delete(_ target: HealthDeletionTarget) async throws {
        throw HealthExportFailure.authorization
    }

    func save(_ specification: HealthSampleSpecification) async throws {
        throw HealthExportFailure.authorization
    }
}
