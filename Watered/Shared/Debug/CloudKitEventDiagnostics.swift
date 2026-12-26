#if DEBUG
import CloudKit
import CoreData

/// Suppresses repeated diagnostics across observer reattachment in this process.
/// Event IDs stay in memory and never enter the public log or control refreshes.
nonisolated struct CloudKitEventDiagnostics {
    enum Failure: String {
        case network, account, throttled, other

        init(_ error: Error) {
            switch (error as? CKError)?.code {
            case .networkFailure, .networkUnavailable: self = .network
            case .notAuthenticated, .accountTemporarilyUnavailable: self = .account
            case .requestRateLimited: self = .throttled
            default: self = .other
            }
        }
    }

    enum Phase: Equatable {
        case started, succeeded, failed(Failure?)

        init(ended: Bool, succeeded: Bool, error: Error?) {
            if !ended { self = .started }
            else if succeeded { self = .succeeded }
            else { self = .failed(error.map(Failure.init)) }
        }

        var description: String {
            switch self {
            case .started: "started"
            case .succeeded: "finished successfully"
            case .failed(let reason?): "failed (\(reason.rawValue))"
            case .failed(nil): "failed"
            }
        }
    }

    // Bound both unfinished and finished observations in case notifications are missed.
    private var recent: [(id: UUID, phase: Phase)] = []

    mutating func message(id: UUID, type: NSPersistentCloudKitContainer.EventType, phase: Phase) -> String? {
        let activity: String
        switch type {
        case .setup: activity = "setup"
        case .import: activity = "import"
        case .export: activity = "export"
        @unknown default: return nil
        }

        if let index = recent.firstIndex(where: { $0.id == id }) {
            guard recent[index].phase == .started, phase != .started else { return nil }
            recent.remove(at: index)
        }
        recent.append((id, phase))
        if recent.count > 128 { recent.removeFirst() }
        return "\(activity) \(phase.description)"
    }

    @MainActor private static var diagnostics = CloudKitEventDiagnostics()

    @MainActor static func observe(_ event: NSPersistentCloudKitContainer.Event) {
        #if os(watchOS)
        let platform = "Watch"
        #else
        let platform = "iPhone"
        #endif
        let phase = Phase(ended: event.endDate != nil, succeeded: event.succeeded, error: event.error)
        if let message = diagnostics.message(id: event.identifier, type: event.type, phase: phase) {
            wateredLog("\(platform) | CloudKit | \(message)")
        }
    }
}
#endif
