#if DEBUG
import Foundation
import Observation

/// Only conclusive, current-source lookups may drive recovery. Platform failures throw, never mean missing.
enum HealthRecoveryMatch { case missing, matching }

enum HealthRecoveryFailure: Error, Equatable {
    case unavailable, authorization, query, duplicate, conflict, save, verification, selectionChanged, busy, cancelled

    var message: String {
        switch self {
        case .unavailable: "Health recovery is unavailable. Keep Watered open and the device unlocked."
        case .authorization: "Existing write permission is required for every selected type. No permissions were changed."
        case .query: "Could not establish the current Health state. No absence is inferred from this error."
        case .duplicate: "Multiple samples match an original identifier. Recovery stopped without deleting anything."
        case .conflict: "A matching Health sample differs from the original export. Recovery stopped without overwriting it."
        case .save: "A Health write failed. Some writes may already have completed; preview again before retrying."
        case .verification: "Could not verify every selected sample. Preview again before retrying."
        case .selectionChanged: "Local export records changed. Create a new preview before recovery."
        case .busy: "The export worker is busy. Wait for it to finish, then try again."
        case .cancelled: "Recovery stopped. An operation already in progress may have completed. Preview again before retrying."
        }
    }
}

@MainActor
protocol HealthRecoveryClient: AnyObject {
    func match(_ spec: HealthSampleSpecification) async throws -> HealthRecoveryMatch
    func save(_ spec: HealthSampleSpecification) async throws
}

/// Explicit preview/confirmation workflow. Local state is immutable; retry discovers completed Health writes.
@MainActor @Observable
final class HealthRecoverySession {
    struct Plan {
        let selection: HealthRecoverySelection
        let missing: Int
        let existing: Int
    }
    struct Result {
        var saved = 0
        var skipped = 0
        var verified = 0
        var failed = 0
        var completed = false
    }
    private(set) var plan: Plan?
    private(set) var result: Result?
    private(set) var error: HealthRecoveryFailure?
    private(set) var isBusy = false
    private(set) var phase = ""
    private var cancelled = false
    private let client: any HealthRecoveryClient
    private let selection: (DateInterval) throws -> HealthRecoverySelection
    private let acquire: () -> Bool
    private let release: () -> Void

    init(client: any HealthRecoveryClient,
         selection: @escaping (DateInterval) throws -> HealthRecoverySelection,
         acquire: @escaping () -> Bool, release: @escaping () -> Void) {
        self.client = client
        self.selection = selection
        self.acquire = acquire
        self.release = release
    }

    func invalidate() {
        guard !isBusy else { return }
        plan = nil
        result = nil
        error = nil
    }

    func cancel() { cancelled = true }

    func preview(interval: DateInterval) async {
        guard !isBusy else { return }
        isBusy = true
        cancelled = false
        plan = nil
        result = nil
        error = nil
        phase = "Checking local exports and Health…"
        defer { isBusy = false; phase = "" }
        do {
            let snapshot = try selection(interval)
            var missing = 0
            for spec in snapshot.specifications {
                try checkCancellation()
                if try await client.match(spec) == .missing { missing += 1 }
            }
            try checkCancellation()
            try validate(snapshot)
            plan = Plan(selection: snapshot, missing: missing, existing: snapshot.specifications.count - missing)
        } catch { self.error = sanitized(error) }
    }

    /// Called only after UI confirmation. Preflights the entire selection before any write, then rechecks each item.
    func recover() async {
        guard !isBusy, let plan else { return }
        guard acquire() else { error = .busy; return }
        isBusy = true
        cancelled = false
        error = nil
        result = Result()
        phase = "Rechecking the selection…"
        self.plan = nil // Every attempt consumes its confirmation, even when it fails.
        defer { isBusy = false; phase = ""; release() }
        do {
            try validate(plan.selection)
            for spec in plan.selection.specifications {
                try checkCancellation()
                _ = try await client.match(spec)
            }
            for spec in plan.selection.specifications {
                try checkCancellation()
                try validate(plan.selection)
                let match = try await client.match(spec)
                try checkCancellation()
                try validate(plan.selection) // A deletion can occur while Health's query is suspended.
                if match == .matching {
                    result?.skipped += 1
                } else {
                    try await client.save(spec)
                    result?.saved += 1
                }
                phase = "Processed \((result?.saved ?? 0) + (result?.skipped ?? 0)) of \(plan.selection.specifications.count)"
            }
            for spec in plan.selection.specifications {
                try checkCancellation()
                guard try await client.match(spec) == .matching else { throw HealthRecoveryFailure.verification }
                result?.verified += 1
            }
            try checkCancellation()
            try validate(plan.selection)
            result?.completed = true
        } catch {
            let failure = sanitized(error)
            self.error = failure
            if failure != .cancelled { result?.failed = 1 }
        }
    }

    private func validate(_ previous: HealthRecoverySelection) throws {
        guard try selection(previous.interval).specifications == previous.specifications else {
            throw HealthRecoveryFailure.selectionChanged
        }
    }

    private func checkCancellation() throws {
        if cancelled || Task.isCancelled { throw HealthRecoveryFailure.cancelled }
    }

    private func sanitized(_ error: Error) -> HealthRecoveryFailure {
        error as? HealthRecoveryFailure ?? .query
    }
}
#endif
