import Foundation
import SwiftData
import Observation

/// Serializes shared-history writes with device-local Health work. No store is opened here.
/// Own one instance per store pair; do not attach another Health worker to those stores.
/// There is deliberately no upsert, full-record replacement, marker clearing or purge API.
@MainActor @Observable
final class SharedHistoryWrites {
    private let history: ModelContainer
    private let health: ModelContainer
    private let client: any HealthExportClient
    /// The same worker is supplied to existing Health status/consent UI; never attach a second worker.
    let worker: HealthExportCoordinator

    /// Binds already opened history and local Health stores; starts no I/O.
    /// - Parameters:
    ///   - history: Explicit shared-history replica, or an isolated synthetic equivalent.
    ///   - health: Device-local consent and work; never a cloud-backed store.
    ///   - client: Health adapter; isolated checks supply a fake.
    ///   - now: Clock for deletion markers and retries.
    init(history: ModelContainer, health: ModelContainer, client: any HealthExportClient,
         now: @escaping () -> Date = Date.init) {
        self.history = history
        self.health = health
        self.client = client
        worker = HealthExportCoordinator(client: client, now: now)
        worker.attach(history: history, health: health, historyPolicy: .incompleteReplica)
    }

    /// Creates a new identity with frozen facts and creation-time Health eligibility.
    /// - Parameters:
    ///   - entry: New local drink; never an imported record or replacement for an old UUID.
    ///   - beforeCommit: Test failure seam at existing durable save boundaries.
    /// - Returns: Local save success; pending Health activation must not invite another creation.
    /// - Throws: Duplicate identity (including marked rows), existing work or persistence errors.
    func create(_ entry: DrinkEntry,
                beforeCommit: (SeparatedDrinkSave.Checkpoint) throws -> Void = { _ in }) throws -> SeparatedDrinkSave.Outcome {
        let result = try SeparatedDrinkSave.save(entry, history: history, health: health,
            client: client, historyPolicy: .incompleteReplica, beforeCommit: beforeCommit)
        worker.wake()
        wateredLog("Shared-history creation committed; cloud delivery unverified.")
        return result
    }

    /// Retains marked rows indefinitely; repeated requests never clear or replace their markers.
    /// - Parameter entryIDs: Existing identities to hide. Missing history is not deletion evidence.
    /// - Returns: Durable local hiding, with deferred cleanup when a Health request is active.
    /// - Throws: Marker fetch/save errors before local deletion is committed.
    func delete(entryIDs: Set<UUID>) throws -> SeparatedDrinkDeletion.Outcome {
        let result = try worker.delete(entryIDs: entryIDs)
        wateredLog("Shared-history deletion request committed; markers retained.")
        return result
    }

    /// Runs persisted recovery serially with Health I/O; imports never create new export jobs.
    /// - Important: Call on reopen or an arrival hint. Completion is not cloud-delivery proof.
    /// - Returns: True if no persistence failure is currently recorded. A busy worker coalesces this hint;
    ///   the result does not guarantee that its outstanding pass has finished. Per-type retries stay durable.
    func reconcile() async -> Bool {
        await worker.process()
        return !worker.persistenceFailed
    }

    /// Enables foreground retry scheduling or suspends new scheduled work in the background.
    /// - Parameter active: Whether the owning scene permits processing.
    func setActive(_ active: Bool) { worker.setActive(active) }
}
