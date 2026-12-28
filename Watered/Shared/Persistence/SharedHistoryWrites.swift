import Foundation
import SwiftData
import Observation
import CoreData

/// Serializes shared-history writes with device-local Health work. No store is opened here.
/// Own one instance per store pair; do not attach another Health worker to those stores.
/// There is deliberately no upsert, full-record replacement, marker clearing or purge API.
@MainActor @Observable
final class SharedHistoryWrites {
    /// Invalidates readers after each refresh attempt, including failures. This is no delivery receipt.
    private(set) var importRevision = 0
    private(set) var refreshFailed = false
    @ObservationIgnored private(set) var refreshRevisions = HistoryDiagnostics.Revisions()
    #if DEBUG
    @ObservationIgnored private var remoteHints = HistoryDiagnostics.RemoteHints()
    #endif
    private var activeImports: Set<UUID> = []

    /// True while CloudKit is actively importing changes into shared history.
    var isImporting: Bool { !activeImports.isEmpty }
    @ObservationIgnored private var importTokens: [NSObjectProtocol] = []
    @ObservationIgnored private var importCenter: NotificationCenter?

    @ObservationIgnored private var observationGeneration = 0

    // MARK: - Import Observation

    /// Process-wide import hints cause fresh reads, never acknowledgements of record delivery.
    /// - Parameter center: Notification source; tests supply an isolated center.
    func observeImports(center: NotificationCenter = .default) {
        guard importTokens.isEmpty else { return }
        let generation = observationGeneration
        importCenter = center
        importTokens.append(center.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: nil) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, observationGeneration == generation else { return }
                #if DEBUG
                if remoteHints.shouldLog() { wateredLog("\(healthWorkerPlatform) | CloudKit | remote change observed") }
                #endif
                historyChanged(.remoteChange)
            }
        })
        importTokens.append(center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: nil) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event else { return }
            #if !DEBUG
            guard event.type == .import else { return }
            #endif
            let id = event.identifier
            let ended = event.endDate != nil
            Task { @MainActor [weak self] in
                guard let self, observationGeneration == generation else { return }
                #if DEBUG
                CloudKitEventDiagnostics.observe(event)
                guard event.type == .import else { return }
                #endif
                if ended {
                    activeImports.remove(id)
                    historyChanged(.importEnded)
                } else {
                    activeImports.insert(id)
                }
            }
        })
    }

    /// Ends observation when an isolated owner is disposed or replaced.
    func stopObservingImports() {
        observationGeneration += 1
        #if DEBUG
        remoteHints = HistoryDiagnostics.RemoteHints()
        #endif
        for token in importTokens { importCenter?.removeObserver(token) }
        importTokens.removeAll()
        activeImports.removeAll()
        importCenter = nil
    }

    /// Hosts with existing import observers can forward a change without registering another observer.
    func historyChanged(_ trigger: HistoryDiagnostics.Trigger) {
        refreshArrivals(trigger)
        worker.wake()
    }

    // MARK: - Visible History

    /// Returns freshly committed visible drinks without creating Health work or changing history.
    /// - Returns: Captured entries; marked rows remain hidden.
    /// - Throws: Fetch errors; callers must retain their previous display rather than show false emptiness.
    func visibleDrinks() throws -> [DrinkEntry] {
        let rows = try ModelContext(history).fetch(FetchDescriptor<PersistentDrinkEntry>())
        return PersistentDrinkEntry.visibleEntries(in: rows).sorted {
            if $0.loggedAt != $1.loggedAt { return $0.loggedAt < $1.loggedAt }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    // MARK: - Store Dependencies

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

    // MARK: - Drink Writes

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
        return result
    }

    /// Retains marked rows indefinitely; repeated requests never clear or replace their markers.
    /// - Parameter entryIDs: Existing identities to hide. Missing history is not deletion evidence.
    /// - Returns: Durable local hiding, with deferred cleanup when a Health request is active.
    /// - Throws: Marker fetch/save errors before local deletion is committed.
    func delete(entryIDs: Set<UUID>) throws -> SeparatedDrinkDeletion.Outcome {
        try worker.delete(entryIDs: entryIDs)
    }

    // MARK: - Reconciliation and Lifecycle

    /// Runs persisted recovery serially with Health I/O; imports never create new export jobs.
    /// - Important: Call on reopen or an arrival hint. Completion is not cloud-delivery proof.
    /// - Returns: True if no persistence failure is currently recorded. A busy worker coalesces this hint;
    ///   the result does not guarantee that its outstanding pass has finished. Per-type retries stay durable.
    func reconcile() async -> Bool {
        let refreshed = refreshArrivals(.reconciliation)
        await worker.process()
        return refreshed && !worker.persistenceFailed
    }

    /// Enables foreground retry scheduling or suspends new scheduled work in the background.
    /// - Parameter active: Whether the owning scene permits processing.
    func setActive(_ active: Bool) {
        if active { refreshArrivals(.activation) }
        worker.setActive(active)
    }

    /// Propagates known deletion markers before the worker retries existing local jobs.
    @discardableResult
    private func refreshArrivals(_ trigger: HistoryDiagnostics.Trigger) -> Bool {
        refreshRevisions.record(trigger, revision: importRevision + 1)
        defer { importRevision += 1 }
        do {
            try SeparatedDrinkDeletion.reconcileArrivals(in: history)
            refreshFailed = false
            return true
        } catch {
            refreshFailed = true
            wateredLog("Shared-history marker reconciliation failed; retry needed.")
            return false
        }
    }

}
