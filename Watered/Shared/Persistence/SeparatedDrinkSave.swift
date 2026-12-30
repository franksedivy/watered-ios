import Foundation
import SwiftData

/// Determines whether absent history is evidence of deletion.
/// Incomplete replicas require a durable `deletedAt` marker; absence remains unknown.
enum HealthHistoryPolicy {
    case authoritativeLocal
    case incompleteReplica
}

/// New drinks commit to history alone. Old blocked jobs remain recoverable on upgrade.
@MainActor
enum SeparatedDrinkSave {
    /// Immutable local evidence. Never persist these grants or the installation ID in shared history.
    nonisolated struct Handoff: Sendable {
        let entry: DrinkEntry
        let owner: HealthQueueOwner
        let eligible: Set<HealthWriteType>
        let preferenceOwner: UUID?

        /// A separate context keeps queue I/O off the UI executor, even during a stalled upload.
        @concurrent func persist(in health: ModelContainer, beforeSave: @Sendable () throws -> Void) async throws {
            wateredLog("Health | Preparing local queue work")
            let local = ModelContext(health)
            local.autosaveEnabled = false
            let id = entry.id
            guard try local.fetchCount(FetchDescriptor<PersistentHealthExport>(
                predicate: #Predicate { $0.entryID == id })) == 0 else {
                wateredLog("Health | Existing queue work retained")
                return
            }
            if owner == .unavailable, let preferenceOwner {
                local.insert(PersistentHealthExport(skipped: entry, ownerID: preferenceOwner))
            } else {
                try HealthExportPersistence.capture(entry, eligible: eligible, owner: owner, in: local)
            }
            guard local.hasChanges else {
                wateredLog("Health | No queue work needed")
                return
            }
            try beforeSave()
            try local.save()
            if owner == .unavailable {
                wateredLog("Health | Skipped sync notice saved locally")
            } else {
                wateredLog("Health | Local queue work committed")
            }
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
