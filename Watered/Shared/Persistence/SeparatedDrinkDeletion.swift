import Foundation
import SwiftData

/// Recoverable deletion for separate local history and Health stores, without Health I/O.
///
/// Run synchronously on the main actor with the worker idle after both stores open. Persisted
/// in-flight jobs may represent an interrupted process; no actual Health request may be running.
@MainActor
enum SeparatedDrinkDeletion {
    /// Both outcomes mean requested drinks are durably hidden from visible history.
    enum Outcome: Equatable { case deleted, deletedWithPendingRecovery }

    /// Fault-injection boundaries immediately before the corresponding durable write.
    enum Checkpoint { case hideHistory, prepareCleanup, purgeHistory }

    // MARK: - Deletion and History Markers

    /// Hides drinks first, commits local cleanup second, then purges hidden rows only for authoritative local history.
    /// - Parameters:
    ///   - entryIDs: Logical drink identities to delete; absent entries are harmless.
    ///   - history: History whose present rows can receive a durable deletion marker.
    ///   - health: This device's consent/export store.
    ///   - date: Deletion timestamp, retained if a drink is already hidden.
    ///   - historyPolicy: Incomplete replicas retain deletion markers and never infer deletion from absence.
    ///   - beforeCommit: Optional failure injection before each durable write.
    /// - Returns: Durable local deletion, indicating whether cleanup preparation/purge needs retry.
    /// - Throws: A fetch, callback or save error before deletion commits. That transaction rolls back.
    /// - Important: Cleanup completion is independent of this return value. No Health deletion runs here.
    static func delete(entryIDs: Set<UUID>, history: ModelContainer, health: ModelContainer,
                       at date: Date = Date(),
                       historyPolicy: HealthHistoryPolicy = .authoritativeLocal,
                       beforeCommit: (Checkpoint) throws -> Void = { _ in }) throws -> Outcome {
        guard !entryIDs.isEmpty else { return .deleted }
        try hide(entryIDs: entryIDs, history: history, at: date, beforeSave: {
            try beforeCommit(.hideHistory)
        })
        do {
            try recover(history: history, health: health, historyPolicy: historyPolicy, beforeCommit: beforeCommit)
            return .deleted
        } catch {
            wateredLog("Separate-store deletion saved; recovery deferred.")
            return .deletedWithPendingRecovery
        }
    }

    /// Commits only the history marker while the worker may still own an outstanding request.
    /// - Parameters:
    ///   - entryIDs: Logical identities to hide.
    ///   - history: History container that owns the marker, including a partial replica.
    ///   - date: Timestamp for newly hidden records.
    ///   - beforeSave: Optional failure injection before the marker commit.
    /// - Throws: Fetch, callback or save errors; the marker transaction rolls back.
    /// - Important: The worker must subsequently recover cleanup after its current request settles.
    static func hide(entryIDs: Set<UUID>, history: ModelContainer, at date: Date,
                     beforeSave: () throws -> Void = {}) throws {
        let context = ModelContext(history)
        context.autosaveEnabled = false
        do {
            let rows = try context.fetch(FetchDescriptor<PersistentDrinkEntry>())
            for row in rows where entryIDs.contains(row.id) && row.deletedAt == nil {
                row.deletedAt = date
            }
            if context.hasChanges {
                try beforeSave()
                try context.save()
                wateredLog("\(healthWorkerPlatform) | Storage | deletion marker committed locally")
            }
        } catch {
            context.rollback()
            wateredLog("Separate-store deletion marker failed.")
            throw error
        }
    }

    // MARK: - Replica Arrivals

    /// Applies persisted deletion evidence to unmarked copies of the same drink UUID.
    /// Existing timestamps and captured facts are preserved. Physical cloud records are retained.
    /// - Parameter replica: The shared history store after a possible import.
    /// - Throws: Fetch or save errors. An unsuccessful save rolls back.
    static func reconcileArrivals(in replica: ModelContainer) throws {
        let context = ModelContext(replica)
        context.autosaveEnabled = false
        let rows = try context.fetch(FetchDescriptor<PersistentDrinkEntry>())
        for copies in Dictionary(grouping: rows, by: \.id).values where copies.count > 1 {
            propagateMarker(in: copies)
        }
        guard context.hasChanges else { return }
        do { try context.save() }
        catch {
            context.rollback()
            throw error
        }
    }

    /// Copies the earliest known deletion time to unmarked rows without rewriting existing markers.
    ///
    /// - Parameter copies: Rows sharing one logical drink UUID in the caller’s context.
    private static func propagateMarker(in copies: [PersistentDrinkEntry]) {
        guard let marker = copies.compactMap(\.deletedAt).min() else { return }
        for copy in copies where copy.deletedAt == nil { copy.deletedAt = marker }
    }

    // MARK: - Cleanup Recovery

    /// Reconciles hidden/missing drinks with local work, preserving established cleanup retries.
    ///
    /// Never-started exports are cancelled. Potentially written uploads become deletion jobs with
    /// their original identity/payload. Existing deletion jobs retain attempts, backoff and state;
    /// acknowledged cleanup is removed. Local changes commit before hidden history is purged.
    /// - Parameters:
    ///   - history: History interpreted by policy; incomplete replicas require a persisted deletion marker.
    ///   - health: The device-local export store, independently retaining cleanup after history removal.
    ///   - historyPolicy: Incomplete replicas retain deletion markers and never infer deletion from absence.
    ///   - beforeCommit: Optional failure injection before cleanup preparation or history purge.
    /// - Throws: A fetch, callback or save error. Only the failing transaction rolls back;
    ///   earlier commits remain durable and repeated recovery is safe.
    /// - Important: Run before worker startup or while it is idle. This does not settle live I/O,
    ///   fetch remote changes or perform Health operations.
    static func recover(history: ModelContainer, health: ModelContainer,
                        historyPolicy: HealthHistoryPolicy = .authoritativeLocal,
                        beforeCommit: (Checkpoint) throws -> Void = { _ in }) throws {
        let shared = ModelContext(history)
        shared.autosaveEnabled = false
        let local = ModelContext(health)
        local.autosaveEnabled = false
        do {
            let drinks = try shared.fetch(FetchDescriptor<PersistentDrinkEntry>())
            let visible = Set(drinks.filter { $0.deletedAt == nil }.map(\.id))
            let hidden = drinks.filter { $0.deletedAt != nil }
            let jobs = try local.fetch(FetchDescriptor<PersistentHealthExport>())
            let markers = Dictionary(hidden.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for job in jobs where historyPolicy == .authoritativeLocal
                ? !visible.contains(job.entryID)
                : (job.operation == "delete" || markers[job.entryID] != nil) {
                if job.mayHaveWritten && !job.cleanupFinished {
                    job.captureCleanupDetails(from: markers[job.entryID])
                }
                if job.operation == "delete" {
                    if job.cleanupFinished { local.delete(job) }
                    // Never reset a previously prepared cleanup retry or acknowledgement.
                } else if job.mayHaveWritten {
                    job.operation = "delete"
                    job.status = "pending"
                    job.attemptCount = 0
                    job.nextAttemptAt = nil
                    job.failureCategory = nil
                } else {
                    local.delete(job)
                }
            }
            if local.hasChanges {
                try beforeCommit(.prepareCleanup)
                try local.save()
                wateredLog("\(healthWorkerPlatform) | Storage | deletion recovery changes committed locally")
            }
            // No cross-store transaction: local jobs now survive independently of these rows.
            if historyPolicy == .authoritativeLocal && !hidden.isEmpty {
                for drink in hidden { shared.delete(drink) }
                try beforeCommit(.purgeHistory)
                try shared.save()
                wateredLog("\(healthWorkerPlatform) | Storage | marked local history purged")
            }
        } catch {
            local.rollback()
            shared.rollback()
            wateredLog("Separate-store deletion recovery failed; retry needed.")
            throw error
        }
    }
}
