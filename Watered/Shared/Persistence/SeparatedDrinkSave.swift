import Foundation
import SwiftData

/// Determines whether absent history is evidence of deletion.
/// Incomplete replicas require a durable `deletedAt` marker; absence remains unknown.
enum HealthHistoryPolicy {
    case authoritativeLocal
    case incompleteReplica
}

/// Recoverable save boundary for drink creation across history and device-local Health stores.
///
/// Accepts separate containers and performs no Health I/O. Save/recovery runs serially
/// on the main actor between worker operations. There is no suspension between durable writes.
@MainActor
enum SeparatedDrinkSave {
    /// Both outcomes mean the drink is durable; activation failure must not invite a duplicate save.
    enum Outcome: Equatable {
        case saved
        case savedWithPendingHealthActivation
    }

    /// Existing local work with the same identity must never be overwritten by a new save.
    enum SaveError: Error { case existingHealthWork }

    /// Fault-injection boundaries, each immediately before one durable write.
    enum Checkpoint { case stageHealth, saveDrink, activateHealth }

    // MARK: - Saving and Health Staging

    /// Commits frozen eligibility first, the drink second, then unblocks the captured Health work.
    ///
    /// - Parameters:
    ///   - entry: A new drink with its own identity and captured catalogue facts.
    ///   - history: The locally available shared-history container; no network is consulted.
    ///   - health: The device-local Health container, including committed consent.
    ///   - client: Supplies creation-time write grants without prompting or exporting.
    ///   - historyPolicy: Recovery semantics for other staged jobs; defaults to authoritative local history.
    ///   - beforeCommit: Optional failure injection immediately before each commit.
    /// - Returns: Durable drink success, indicating whether Health activation needs recovery.
    /// - Throws: A duplicate-entry, existing-Health-work, capture, staging or drink-save error before the drink commits.
    ///   A known rollback cancels this attempt’s staging. An interruption with no known
    ///   outcome leaves staging blocked until recovery has evidence of creation or deletion.
    /// - Important: Callers report success only after return. A pending activation is still success.
    static func save(_ entry: DrinkEntry, history: ModelContainer, health: ModelContainer,
                     client: any HealthKitClient,
                     historyPolicy: HealthHistoryPolicy = .authoritativeLocal,
                     beforeCommit: (Checkpoint) throws -> Void = { _ in }) throws -> Outcome {
        let historyContext = ModelContext(history)
        historyContext.autosaveEnabled = false
        let id = entry.id
        guard try historyContext.fetchCount(FetchDescriptor<PersistentDrinkEntry>(
            predicate: #Predicate { $0.id == id })) == 0 else {
            wateredLog("Separate-store save rejected: duplicate drink.")
            throw DrinkEntryPersistence.SaveError.duplicateEntry
        }
        if client.queueOwner == .unavailable {
            try DrinkEntryPersistence.save(entry, in: historyContext, beforeSave: { try beforeCommit(.saveDrink) })
            // Only the original installation can see this notice after its identity resolves.
            do {
                let context = ModelContext(health)
                context.autosaveEnabled = false
                if let preference = try context.fetch(FetchDescriptor<PersistentHealthSyncPreference>()).first,
                   preference.isEnabled, let ownerID = preference.ownerID {
                    context.insert(PersistentHealthExport(skipped: entry, ownerID: ownerID))
                    try context.save()
                }
            } catch { wateredLog("Could not record skipped Health sync.") }
            return .saved
        }
        // Settle previously interrupted saves before staging any new work.
        try recover(history: history, health: health, historyPolicy: historyPolicy)
        let local = ModelContext(health)
        local.autosaveEnabled = false
        guard try local.fetchCount(FetchDescriptor<PersistentHealthExport>(
            predicate: #Predicate { $0.entryID == id })) == 0 else {
            wateredLog("Separate-store save rejected: existing Health work.")
            throw SaveError.existingHealthWork
        }
        let captured: [PersistentHealthExport]
        do {
            try HealthExportPersistence.capture(entry, client: client, in: local)
            captured = try local.fetch(FetchDescriptor<PersistentHealthExport>(
                predicate: #Predicate { $0.entryID == id }))
            for row in captured {
                row.status = row.status == "invalid" ? "awaitingDrinkInvalid" : "awaitingDrink"
            }
            try beforeCommit(.stageHealth)
            try local.save()
            if !captured.isEmpty { wateredLog("\(healthWorkerPlatform) | Storage | local work staged") }
        } catch {
            local.rollback()
            wateredLog("Separate-store Health staging failed.")
            throw error
        }
        // This call commits only history. Eligibility was already frozen in the local store.
        do {
            try DrinkEntryPersistence.save(entry, in: historyContext, beforeSave: {
                try beforeCommit(.saveDrink)
            })
            wateredLog("\(healthWorkerPlatform) | Storage | drink committed locally")
        } catch {
            // The synchronous history transaction rolled back. Only this call's new,
            // never-started jobs may be removed. The same draft can then retry its UUID.
            for job in captured { local.delete(job) }
            if local.hasChanges {
                do { try local.save() }
                catch {
                    local.rollback()
                    wateredLog("Could not discard staging after rollback; work remains blocked.")
                }
            }
            wateredLog("Separate-store drink save failed; draft retained.")
            throw error
        }
        do {
            try recover(history: history, health: health, historyPolicy: historyPolicy, beforeSave: {
                try beforeCommit(.activateHealth)
            })
            return .saved
        } catch {
            wateredLog("Separate-store drink saved; Health activation deferred.")
            return .savedWithPendingHealthActivation
        }
    }

    // MARK: - Recovery

    /// Settles only staged intents; never captures new eligibility or changes existing retries/acks.
    ///
    /// - Parameters:
    ///   - history: Drink history interpreted according to the explicit recovery policy.
    ///   - health: The local store containing blocked creation-time intents.
    ///   - historyPolicy: Whether absence means deletion or pending arrival.
    ///   - reportWaiting: Debug notification when incomplete history leaves staged work blocked.
    ///   - beforeSave: Optional failure injection before the local recovery commit.
    /// - Throws: A fetch, callback or save error. Mutations roll back so another attempt is safe.
    /// - Important: Run before the split-store worker and after reopening both stores. Missing/hidden
    ///   drinks discard never-started work only when deletion is known. Incomplete absence waits.
    static func recover(history: ModelContainer, health: ModelContainer,
                        historyPolicy: HealthHistoryPolicy = .authoritativeLocal,
                        reportWaiting: () -> Void = { wateredLog("\(healthWorkerPlatform) | Storage | staged work waiting for history") },
                        beforeSave: () throws -> Void = {}) throws {
        let local = ModelContext(health)
        local.autosaveEnabled = false
        let shared = ModelContext(history)
        do {
            let pending = try local.fetch(FetchDescriptor<PersistentHealthExport>(predicate: #Predicate {
                $0.status == "awaitingDrink" || $0.status == "awaitingDrinkInvalid"
            }))
            guard !pending.isEmpty else { return }
            #if DEBUG
            var activated = false
            var settled = false
            var waiting = false
            #endif
            for row in pending {
                let id = row.entryID
                let visible = try shared.fetch(FetchDescriptor<PersistentDrinkEntry>(
                    predicate: #Predicate { $0.id == id }))
                if visible.isEmpty && historyPolicy == .incompleteReplica {
                    #if DEBUG
                    waiting = true
                    #endif
                    continue
                }
                if visible.isEmpty || visible.contains(where: { $0.deletedAt != nil }) {
                    local.delete(row)
                    #if DEBUG
                    settled = true
                    #endif
                } else {
                    row.status = row.status == "awaitingDrinkInvalid" ? "invalid" : "pending"
                    #if DEBUG
                    if row.status == "pending" { activated = true } else { settled = true }
                    #endif
                }
            }
            try beforeSave()
            try local.save()
            #if DEBUG
            if activated { wateredLog("\(healthWorkerPlatform) | Storage | staged work activation committed") }
            if settled { wateredLog("\(healthWorkerPlatform) | Storage | staged work resolved without activation") }
            if waiting { reportWaiting() }
            #endif
        } catch {
            local.rollback()
            wateredLog("Separate-store Health recovery failed; retry needed.")
            throw error
        }
    }
}
