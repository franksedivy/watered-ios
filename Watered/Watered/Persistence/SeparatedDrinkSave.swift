import Foundation
import SwiftData

/// Recoverable save boundary for a future shared-history/local-Health store split.
///
/// The production app still uses its combined store. This boundary accepts separate containers
/// and performs no Health I/O. Save/recovery must run serially on the main actor, before a future
/// split-store worker starts. There is no suspension between the durable writes.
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

    /// Commits frozen eligibility first, the drink second, then unblocks the captured Health work.
    ///
    /// - Parameters:
    ///   - entry: A new drink with its own identity and captured catalogue facts.
    ///   - history: The locally available shared-history container; no network is consulted.
    ///   - health: The device-local Health container, including committed consent.
    ///   - client: Supplies creation-time write grants without prompting or exporting.
    ///   - beforeCommit: Optional failure injection immediately before each commit.
    /// - Returns: Durable drink success, indicating whether Health activation needs recovery.
    /// - Throws: A duplicate-entry, existing-Health-work, capture, staging or drink-save error before the drink commits.
    ///   Staged work after a failed drink save stays blocked until recovery discards it.
    /// - Important: Callers report success only after return. A pending activation is still success.
    static func save(_ entry: DrinkEntry, history: ModelContainer, health: ModelContainer,
                     client: any HealthKitClient,
                     beforeCommit: (Checkpoint) throws -> Void = { _ in }) throws -> Outcome {
        let historyContext = ModelContext(history)
        historyContext.autosaveEnabled = false
        let id = entry.id
        guard try historyContext.fetchCount(FetchDescriptor<PersistentDrinkEntry>(
            predicate: #Predicate { $0.id == id })) == 0 else {
            throw DrinkEntryPersistence.SaveError.duplicateEntry
        }
        // Settle previously interrupted saves before staging any new work.
        try recover(history: history, health: health)
        let local = ModelContext(health)
        local.autosaveEnabled = false
        guard try local.fetchCount(FetchDescriptor<PersistentHealthExport>(
            predicate: #Predicate { $0.entryID == id })) == 0 else {
            throw SaveError.existingHealthWork
        }
        do {
            try HealthExportPersistence.capture(entry, client: client, in: local)
            let captured = try local.fetch(FetchDescriptor<PersistentHealthExport>(
                predicate: #Predicate { $0.entryID == id }))
            for row in captured {
                row.status = row.status == "invalid" ? "awaitingDrinkInvalid" : "awaitingDrink"
            }
            try beforeCommit(.stageHealth)
            try local.save()
        } catch {
            local.rollback()
            throw error
        }
        // This call commits only history. Eligibility was already frozen in the local store.
        try DrinkEntryPersistence.save(entry, in: historyContext, beforeSave: {
            try beforeCommit(.saveDrink)
        })
        do {
            try recover(history: history, health: health, beforeSave: {
                try beforeCommit(.activateHealth)
            })
            return .saved
        } catch {
            return .savedWithPendingHealthActivation
        }
    }

    /// Settles only staged intents; never captures new eligibility or changes existing retries/acks.
    ///
    /// - Parameters:
    ///   - history: The local authoritative drink store for these saves, not a partially restored cloud replica.
    ///   - health: The local store containing blocked creation-time intents.
    ///   - beforeSave: Optional failure injection before the local recovery commit.
    /// - Throws: A fetch, callback or save error. Mutations roll back so another attempt is safe.
    /// - Important: Run before the split-store worker and after reopening both stores. Missing/hidden
    ///   drinks discard never-started work. Repeated recovery leaves activated jobs untouched.
    static func recover(history: ModelContainer, health: ModelContainer,
                        beforeSave: () throws -> Void = {}) throws {
        let local = ModelContext(health)
        local.autosaveEnabled = false
        let shared = ModelContext(history)
        let pending = try local.fetch(FetchDescriptor<PersistentHealthExport>(predicate: #Predicate {
            $0.status == "awaitingDrink" || $0.status == "awaitingDrinkInvalid"
        }))
        guard !pending.isEmpty else { return }
        do {
            for row in pending {
                let id = row.entryID
                let visible = try shared.fetch(FetchDescriptor<PersistentDrinkEntry>(
                    predicate: #Predicate { $0.id == id && $0.deletedAt == nil }))
                if visible.isEmpty {
                    local.delete(row)
                } else {
                    row.status = row.status == "awaitingDrinkInvalid" ? "invalid" : "pending"
                }
            }
            try beforeSave()
            try local.save()
        } catch {
            local.rollback()
            throw error
        }
    }
}
