import Observation

/// App-owned permission presentation state, deliberately independent of sync preference.
@MainActor
@Observable
final class HealthAuthorizationController {
    private let client: any HealthKitClient
    private(set) var statuses: [HealthWriteType: HealthWriteAuthorization] = [:]
    private(set) var requestError: HealthAuthorizationError?
    private(set) var isRequesting = false

    init(client: any HealthKitClient) { self.client = client }

    static func statusLabel(for status: HealthWriteAuthorization?) -> String {
        switch status {
        case .authorized: return "Allowed"
        case .denied: return "Not allowed"
        case .notDetermined: return "Not requested"
        case .unavailable: return "Unavailable"
        case .unknown: return "Unknown"
        case nil: return "Checking…"
        }
    }

    @ObservationIgnored private var refresh: Task<Void, Never>?
    @ObservationIgnored private var needsFreshRead = false

    /// Share a single pass across foreground events and screens. A prompt invalidates
    /// the pass, even when the underlying synchronous lookup cannot be cancelled.
    @discardableResult
    func refreshAuthorization() -> Task<Void, Never> {
        if let refresh { return refresh }
        let task = Task {
            defer { refresh = nil }
            while !isRequesting {
                needsFreshRead = false
                var snapshot: [HealthWriteType: HealthWriteAuthorization] = [:]
                for type in HealthWriteType.allCases {
                    snapshot[type] = await client.permissionStatus(for: type)
                    if needsFreshRead { break }
                }
                if !needsFreshRead {
                    client.publishPermissions(snapshot)
                    statuses = snapshot
                    return
                }
            }
        }
        refresh = task
        return task
    }

    /// The Watch diagnostic probe also shares the bounded presentation lookup.
    func currentAuthorization(for type: HealthWriteType) async -> HealthWriteAuthorization {
        await refreshAuthorization().value
        return statuses[type] ?? .unknown
    }

    /// Only a user action can request permission. Refresh even on failure, without
    /// keeping the prompt busy while a system status read is outstanding.
    func requestAuthorizationFromUserAction() async {
        guard !isRequesting, !Task.isCancelled else { return }
        isRequesting = true
        needsFreshRead = true
        client.publishPermissions([:])
        statuses = [:]
        requestError = nil
        do {
            try await client.requestWriteAuthorization()
        } catch is CancellationError {
            // Dismissal is not a permission failure.
        } catch {
            requestError = error as? HealthAuthorizationError ?? .requestFailed
        }
        isRequesting = false
        refreshAuthorization()
    }
}
