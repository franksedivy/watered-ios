import Foundation
import Observation
import SwiftData

#if os(watchOS)
nonisolated let healthWorkerPlatform = "Watch"
#else
nonisolated let healthWorkerPlatform = "iPhone"
#endif

/// One app-lifetime executor. MainActor serialization includes preference/creation commits;
/// a separate context keeps asynchronous acknowledgements away from unrelated UI edits.
@MainActor @Observable
final class HealthExportCoordinator {
    #if DEBUG && os(iOS)
    let debugHarness = DebugHealthExportHarness()
    #endif
    #if DEBUG
    // Coalesce identical outcomes across types and reruns without retaining job data.
    @ObservationIgnored private var reportedOutcomes: Set<WorkerOutcome> = []
    @ObservationIgnored var logOutcome: (WorkerOutcome) -> Void = { wateredLog($0.message) }
    #endif

    let client: any HealthExportClient
    /// Reports a processing or scheduling persistence failure, not a per-type Health failure.
    /// Reset when an attached, non-coalesced processing call starts.
    private(set) var persistenceFailed = false
    private(set) var handoffFailed = false
    @ObservationIgnored var beforeHandoffSave: @Sendable () throws -> Void = {}
    @ObservationIgnored private var needsOptInReload = false
    @ObservationIgnored private var enabledOwner: HealthQueueOwner = .unavailable
    @ObservationIgnored private(set) var pendingHandoff: Task<Void, Never>?
    private(set) var isProcessing = false
    /// Advances after each completed pass, even if a fast pass coalesces busy-state updates.
    /// Presentation uses this to reload durable outcomes from a fresh context.
    private(set) var progressRevision = 0
    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var historyContainer: ModelContainer?
    @ObservationIgnored private var historyPolicy: HealthHistoryPolicy = .authoritativeLocal
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var rerunRequested = false
    @ObservationIgnored private var retryRequested = false
    @ObservationIgnored private var active = false
    @ObservationIgnored private var syncFailed = false
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let jitter: () -> Double
    @ObservationIgnored private let beforeSave: () throws -> Void

    /// Narrow failure and timing seams for deterministic scheduler tests; production uses real reads and sleep.
    @ObservationIgnored private let beforeSchedulingRead: () throws -> Void
    @ObservationIgnored private let sleep: (TimeInterval) async throws -> Void

    // MARK: - Initialisation

    /// Configures the worker without attaching a store or starting Health operations.
    ///
    /// - Parameters:
    ///   - client: Health adapter for permission checks, writes and cleanup.
    ///   - now: Clock for preference changes and retry deadlines.
    ///   - jitter: Supplies a fraction from zero to one for retry backoff.
    ///   - beforeSave: Test hook that can interrupt a worker commit.
    ///   - beforeSchedulingRead: Test hook that can fail the query for the next retry.
    ///   - sleep: Suspends the retry timer for the supplied number of seconds.
    init(client: any HealthExportClient, now: @escaping () -> Date = Date.init,
         jitter: @escaping () -> Double = { Double.random(in: 0...1) },
         beforeSave: @escaping () throws -> Void = {},
         beforeSchedulingRead: @escaping () throws -> Void = {},
         sleep: @escaping (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.client = client
        self.now = now
        self.jitter = jitter
        self.beforeSave = beforeSave
        self.beforeSchedulingRead = beforeSchedulingRead
        self.sleep = sleep
    }

    // MARK: - Debug Recovery

    #if DEBUG && os(iOS)
    /// Holds normal upload/cleanup work while an explicit developer recovery owns Health I/O.
    /// A busy worker is never interrupted; the recovery caller must wait and try again.
    private var recoveryInProgress = false

    func beginRecovery() -> Bool {
        guard !isProcessing, !recoveryInProgress, context != nil else { return false }
        recoveryInProgress = true
        timer?.cancel()
        timer = nil
        return true
    }

    func endRecovery() {
        guard recoveryInProgress else { return }
        recoveryInProgress = false
        wake()
    }
    #endif

    // MARK: - Store Attachment

    /// Attaches a combined store only if the worker has no context yet.
    ///
    /// - Parameter container: Legacy or test container with both history and Health models.
    func attach(to container: ModelContainer) {
        guard context == nil else { return }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        #if DEBUG && os(iOS)
        if let fixture = client as? DebugHealthUITestClient {
            do { try fixture.seed(in: context) }
            catch { preconditionFailure("Could not prepare isolated Health UI fixture") }
        }
        #endif
        self.context = context
        loadOptIn(from: context)
    }

    /// Attaches separate stores without changing the app's existing combined-store attachment.
    /// - Parameters:
    ///   - history: Open drink history interpreted according to the selected policy.
    ///   - health: Device-local consent, jobs, retries and acknowledgements.
    ///   - historyPolicy: Explicit absence semantics; incomplete replicas require durable deletion markers.
    /// - Important: This policy does not provide CloudKit deletion delivery or account isolation.
    func attach(history: ModelContainer, health: ModelContainer,
                historyPolicy: HealthHistoryPolicy = .authoritativeLocal) {
        guard context == nil else { return }
        historyContainer = history
        self.historyPolicy = historyPolicy
        let local = ModelContext(health)
        local.autosaveEnabled = false
        context = local
        loadOptIn(from: local)
        wateredLog("Separate-store Health worker attached.")
    }

    // MARK: - Local Drink Creation

    private func loadOptIn(from context: ModelContext) {
        do {
            let preference = try context.fetch(FetchDescriptor<PersistentHealthSyncPreference>()).first
            needsOptInReload = false
            guard let preference, preference.isEnabled else { return }
            enabledOwner = preference.ownerID.map(HealthQueueOwner.installation) ?? .isolated
        } catch {
            needsOptInReload = true
            persistenceFailed = true
            wateredLog("Health | Could not load local sync preference")
        }
    }

    /// Freeze only in-memory evidence. No Health store access, recovery or export before local success.
    /// - Throws: Only history errors. A failed handoff must never invite another drink submission.
    func saveDrink(_ entry: DrinkEntry, in history: ModelContext, beforeSave: () throws -> Void = {}) throws {
        let owner = client.queueOwner
        let grants = owner == enabledOwner && owner != .unavailable ? client.knownWriteGrants : []
        let skipped = owner == .unavailable && enabledOwner.id != nil
        let handoff = SeparatedDrinkSave.Handoff(entry: entry, owner: owner, eligible: grants,
                                                preferenceOwner: enabledOwner.id)
        try DrinkEntryPersistence.save(entry, in: history, beforeSave: beforeSave)
        wateredLog("\(healthWorkerPlatform) | Storage | drink committed locally")
        guard !grants.isEmpty || skipped, let health = context?.container else { return }

        // Serialize only short local inserts. Never wait here for the upload worker or its callbacks.
        let previous = pendingHandoff
        pendingHandoff = Task {
            await previous?.value
            do {
                try await handoff.persist(in: health, beforeSave: beforeHandoffSave)
                wake()
            } catch {
                handoffFailed = true
                wateredLog("Health | Drink saved, local handoff failed")
            }
        }
    }

    // MARK: - Deletion and Recovery

    /// Hides drinks immediately and lets the serialized worker settle any outstanding upload first.
    /// - Parameter entryIDs: Logical identities requested for deletion.
    /// - Returns: Durable deletion, with pending recovery when a worker request is still active.
    /// - Throws: Not-attached or history marker errors before deletion is durable.
    /// - Important: Use this entry point for separate stores, not direct recovery during live I/O.
    func delete(entryIDs: Set<UUID>) throws -> SeparatedDrinkDeletion.Outcome {
        guard let historyContainer, let context else { throw PersistenceError.notAttached }
        guard !entryIDs.isEmpty else { return .deleted }
        let result: SeparatedDrinkDeletion.Outcome
        if isProcessing {
            try SeparatedDrinkDeletion.hide(entryIDs: entryIDs, history: historyContainer,
                at: now(), beforeSave: beforeSave)
            result = .deletedWithPendingRecovery
            wateredLog("Separate-store cleanup waits for active Health request.")
        } else {
            result = try SeparatedDrinkDeletion.delete(entryIDs: entryIDs, history: historyContainer,
                health: context.container, at: now(), historyPolicy: historyPolicy, beforeCommit: { _ in try self.beforeSave() })
        }
        wake()
        return result
    }

    /// Uses fresh history reads for split stores; combined-store callers retain their context.
    /// - Parameter local: Context owning Health work.
    /// - Returns: A context that can fetch drink rows.
    private func historyContext(for local: ModelContext) -> ModelContext {
        historyContainer.map { ModelContext($0) } ?? local
    }

    /// Settles interrupted cross-store writes only between Health operations.
    /// - Parameter local: Context identifying the device-local store.
    /// - Throws: Recovery persistence errors, preventing further Health I/O in this pass.
    private func recoverSeparateStores(in local: ModelContext) throws {
        guard let historyContainer else { return }
        try SeparatedDrinkSave.recover(history: historyContainer, health: local.container,
            historyPolicy: historyPolicy, reportWaiting: { reportOutcome(.stagedWaiting) }, beforeSave: beforeSave)
        try SeparatedDrinkDeletion.recover(history: historyContainer, health: local.container, historyPolicy: historyPolicy,
            beforeCommit: { _ in try self.beforeSave() })
    }

    // MARK: - Export Status

    /// Reads committed outcomes from the worker’s local store, independent of the navigation stack.
    /// - Returns: The sync preference and per-type upload counts without retaining managed records.
    /// - Throws: A missing attachment or a persistence read failure.
    func exportStatus() throws -> (enabled: Bool, statuses: [HealthWriteType: HealthExportStatus]) {
        guard let context else { throw PersistenceError.notAttached }
        let snapshot = ModelContext(context.container)
        let enabled = try HealthExportPersistence.isEnabled(in: snapshot, owner: client.queueOwner)
        let records = try snapshot.fetch(FetchDescriptor<PersistentHealthExport>()).filter { client.queueOwner.owns($0.ownerID) }
        let statuses = Dictionary(uniqueKeysWithValues: HealthWriteType.allCases.map {
            ($0, HealthExportStatus(records: records, type: $0))
        })
        return (enabled, statuses)
    }

    // MARK: - Worker Controls

    /// Controls foreground wake-ups and scheduled retries; activation requests a processing pass.
    /// Deactivation cancels the timer, not an ongoing Health operation or its acknowledgement.
    /// A pass started while active stops starting further record attempts after deactivation.
    /// Direct `process()` calls can still run while inactive for deterministic tests.
    ///
    /// - Parameter active: Whether the foreground scene permits scheduled processing.
    func setActive(_ active: Bool) {
        self.active = active
        if active { wake() } else { timer?.cancel(); timer = nil }
    }

    /// Commits the local preference. Disabling uploads still permits cleanup.
    /// - Returns: True only for a committed off-to-on transition.
    @discardableResult
    func setEnabled(_ enabled: Bool) throws -> Bool {
        guard let context else { throw PersistenceError.notAttached }
        let preferenceContext = ModelContext(context.container)
        let wasEnabled = try HealthExportPersistence.isEnabled(in: preferenceContext, owner: client.queueOwner)
        try HealthExportPersistence.setEnabled(enabled, in: preferenceContext, at: now(), owner: client.queueOwner, beforeSave: beforeSave)
        needsOptInReload = false
        enabledOwner = enabled ? client.queueOwner : .unavailable
        wake()
        return enabled && !wasEnabled
    }

    /// Requests a retry without prompting for permissions or resubmitting the local drink.
    /// Bypasses pending backoff only; authorization, upload preference and terminal states
    /// still apply. Cleanup remains eligible with sync disabled. Inactive requests wait for a pass.
    func retryNow() { wake(retryNow: true) }

    /// Coalesces a processing request and cancels any scheduled retry timer.
    /// Starts processing only while active; otherwise retains the request for a later pass.
    /// - Parameter retryNow: Whether the next pass should bypass pending retry deadlines.
    func wake(retryNow: Bool = false) {
        retryRequested = retryRequested || retryNow
        rerunRequested = true
        timer?.cancel()
        timer = nil
        guard active, !isProcessing else { return }
        Task { [weak self] in
            // Suspension can happen between queuing the wake and starting this task.
            guard let self, active, rerunRequested else { return }
            await process()
        }
    }

    // MARK: - Processing

    /// Processes durable upload and cleanup work, including uncertain in-flight attempts.
    /// Requires attachment but can be called directly while inactive for deterministic tests.
    /// Concurrent calls request another pass and return without awaiting the running worker;
    /// no second worker starts I/O. Unattached calls retain a request and return.
    ///
    /// Uploads require sync enabled; cleanup does not. Both retain authorization checks,
    /// and succeeded or invalid records are not retried. Persistence failures are reported
    /// through `persistenceFailed`, not thrown; Health failures become per-record outcomes.
    /// Finishing processing advances `progressRevision` and schedules retries only while active.
    ///
    /// - Parameter retryNow: Bypasses pending retry deadlines without overriding other checks.
    func process(retryNow: Bool = false) async {
        #if DEBUG && os(iOS)
        guard !recoveryInProgress else { rerunRequested = true; return }
        #endif
        retryRequested = retryRequested || retryNow
        guard !isProcessing, let context else { rerunRequested = true; return }
        #if DEBUG
        reportedOutcomes.removeAll()
        #endif
        let startedActive = active
        isProcessing = true
        syncFailed = false
        persistenceFailed = false
        defer {
            isProcessing = false
            progressRevision += 1
            scheduleNextAttempt()
        }
        do {
            if needsOptInReload { loadOptIn(from: ModelContext(context.container)) }
            await pendingHandoff?.value
            try await client.prepareQueueOwner()
            guard client.queueOwner != .unavailable else { throw HealthQueueOwner.Failure.unavailable }
            repeat {
                rerunRequested = false
                let force = retryRequested
                retryRequested = false
                try recoverSeparateStores(in: context)
                let scan = ModelContext(context.container)
                let identities = try scan.fetch(FetchDescriptor<PersistentHealthExport>(sortBy: [SortDescriptor(\.identity)])).map(\.identity)
                for identity in identities {
                    if Task.isCancelled || (startedActive && !active) { break }
                    let attempt = ModelContext(context.container)
                    attempt.autosaveEnabled = false
                    let enabled = try HealthExportPersistence.isEnabled(in: attempt, owner: client.queueOwner)
                    guard let record = try attempt.fetch(FetchDescriptor<PersistentHealthExport>(predicate: #Predicate { $0.identity == identity })).first else { continue }
                    guard client.queueOwner.owns(record.ownerID) else { continue }
                    guard ["upload", "delete"].contains(record.operation), ["pending", "inFlight", "authorizationBlocked"].contains(record.status) else { continue }
                    if record.operation == "upload" && !enabled { continue }
                    if !force, record.status == "pending", let due = record.nextAttemptAt, due > now() { continue }
                    if record.operation == "delete" { try await cleanup(record, in: attempt) }
                    else { try await upload(record, in: attempt) }
                }
                if historyContainer != nil {
                    try recoverSeparateStores(in: context)
                } else {
                    let purge = ModelContext(context.container)
                    try HealthExportPersistence.purgeCompletedDeletions(in: purge)
                    if purge.hasChanges { try commit(purge) }
                }
            } while rerunRequested && !Task.isCancelled
        } catch {
            context.rollback()
            persistenceFailed = true
            if historyContainer != nil { wateredLog("Separate-store Health worker persistence failed; retry needed.") }
        }
    }

    // MARK: - Access and History

    /// A permission lookup can outlive a change of ownership, retry or dismissal.
    /// Only value types cross to HealthKit. Resume with a fresh local row so an
    /// older context cannot overwrite changes made while the worker was suspended.
    private func checkedJob(_ record: PersistentHealthExport, type: HealthWriteType,
                            in context: ModelContext) async throws
        -> (job: PersistentHealthExport, context: ModelContext, allowed: Bool, earliest: Date?)? {
        let identity = record.identity
        let entryID = record.entryID
        let operation = record.operation
        let status = record.status
        let attempts = record.attemptCount
        let payload = record.payload
        let syncVersion = record.syncVersion
        let policyVersion = record.policyVersion
        let owner = client.queueOwner
        let startedActive = active
        let access = await client.writeAccess(for: type)
        guard !Task.isCancelled, !startedActive || active, owner == client.queueOwner else { return nil }

        let fresh = ModelContext(context.container)
        fresh.autosaveEnabled = false
        guard let job = try fresh.fetch(FetchDescriptor<PersistentHealthExport>(
            predicate: #Predicate { $0.identity == identity })).first,
              owner.owns(job.ownerID), job.operation == operation, job.entryID == entryID,
              job.typeID == type.rawValue, job.status == status, job.attemptCount == attempts,
              job.syncVersion == syncVersion, job.policyVersion == policyVersion, job.payload == payload else { return nil }
        return (job, fresh, access.allowed, access.earliest)
    }

    /// Looks up the drink associated with local Health work.
    ///
    /// - Parameters:
    ///   - id: Logical drink identity shared by replica copies.
    ///   - context: Health context used directly only for a combined store.
    /// - Returns: A matching row, preferring a deletion marker on a replica. Nil alone does not establish deletion on a replica.
    /// - Throws: A history fetch error.
    private func historyEntry(id: UUID, for context: ModelContext) throws -> PersistentDrinkEntry? {
        let rows = try historyContext(for: context).fetch(
            FetchDescriptor<PersistentDrinkEntry>(predicate: #Predicate { $0.id == id }))
        if historyPolicy == .incompleteReplica {
            // A marker can arrive on a second physical row while an upload is suspended.
            return rows.first { $0.deletedAt != nil } ?? rows.first
        }
        return rows.first
    }

    /// Recheck after access as well as before it. Missing replica rows may arrive later.
    private func uploadStillNeeded(_ record: PersistentHealthExport, in context: ModelContext) throws -> Bool {
        let entryID = record.entryID
        let entry = try historyEntry(id: entryID, for: context)
        if entry == nil && historyPolicy == .incompleteReplica {
            reportOutcome(.waiting)
            return false
        }
        guard let entry, entry.deletedAt == nil else {
            // Conservative recovery if an older caller removed the drink without a tombstone.
            if record.mayHaveWritten {
                record.captureCleanupDetails(from: entry)
                record.operation = "delete"
                record.attemptCount = 0
                rerunRequested = true
                record.status = "pending"
                record.nextAttemptAt = nil
            } else { context.delete(record) }
            try commit(context)
            return false
        }
        return true
    }

    // MARK: - Upload

    /// Attempts a frozen upload and rechecks deletion state after Health responds.
    ///
    /// - Parameters:
    ///   - record: Local job with the original payload and stable per-type identity.
    ///   - context: Context owning the job before the asynchronous request.
    /// - Throws: A storage error reading history or persisting work. Health failures are recorded on the job.
    private func upload(_ record: PersistentHealthExport, in context: ModelContext) async throws {
        guard try uploadStillNeeded(record, in: context) else { return }
        let entryID = record.entryID
        guard let type = HealthWriteType(rawValue: record.typeID), let data = record.payload,
              let specification = try? JSONDecoder().decode(HealthSampleSpecification.self, from: data),
              specification.entryID == record.entryID, specification.type == type,
              specification.syncIdentifier == record.identity,
              specification.policyVersion == record.policyVersion,
              specification.syncVersion == record.syncVersion,
              (try? HealthSampleFactory.makeSample(from: specification)) != nil else {
            record.status = "invalid"
            record.failureCategory = "invalidPayload"
            record.nextAttemptAt = nil
            try commit(context)
            return
        }
        guard let access = try await checkedJob(record, type: type, in: context) else { return }
        let job = access.job
        let fresh = access.context
        guard try uploadStillNeeded(job, in: fresh),
              try HealthExportPersistence.isEnabled(in: fresh, owner: client.queueOwner) else { return }
        let identity = job.identity
        // Avoid automatic writes that this device can no longer inspect for cleanup.
        if let earliest = access.earliest, specification.loggedAt < earliest {
            job.status = "invalid"
            job.failureCategory = "outsideQueryWindow"
            job.nextAttemptAt = nil
            try commit(fresh)
            return
        }
        guard access.allowed else {
            job.status = "authorizationBlocked"
            job.failureCategory = "authorization"
            job.nextAttemptAt = nil
            try commit(fresh)
            return
        }
        job.status = "inFlight"
        job.mayHaveWritten = true
        job.attemptCount = min(job.attemptCount, 1_000_000) + 1
        job.nextAttemptAt = nil
        try commit(fresh)

        let attempt = job.attemptCount

        let failure: HealthExportFailure?
        do {
            #if DEBUG && os(iOS)
            try debugHarness.beforeWrite()
            #endif
            try await client.saveAuthorized(specification)
            #if DEBUG && os(iOS)
            await debugHarness.afterSuccessfulWrite(type: specification.type)
            #endif
            failure = nil
        } catch { failure = error as? HealthExportFailure ?? .temporary }

        // Re-fetch through a fresh context after suspension: deletion/preference commits may
        // have happened in the UI context. Never overwrite deletion with a late upload result.
        let acknowledgement = ModelContext(fresh.container)
        acknowledgement.autosaveEnabled = false
        guard let current = try acknowledgement.fetch(FetchDescriptor<PersistentHealthExport>(predicate: #Predicate { $0.identity == identity })).first else {
            throw PersistenceError.missingIntent
        }
        guard client.queueOwner.owns(current.ownerID), current.entryID == entryID,
              current.operation == "delete" || (current.status == "inFlight" && current.attemptCount == attempt)
        else { return }
        let currentEntry = try historyEntry(id: entryID, for: acknowledgement)
        if current.operation == "delete" || currentEntry?.deletedAt != nil || (currentEntry == nil && historyPolicy == .authoritativeLocal) {
            current.captureCleanupDetails(from: currentEntry)
            current.operation = "delete"
            current.attemptCount = 0
            rerunRequested = true
            current.status = "pending"
            current.nextAttemptAt = nil
            current.failureCategory = nil
        } else {
            apply(failure, to: current)
        }
        try commitSyncResult(failure, in: acknowledgement)
        if historyContainer != nil {
            if current.operation == "delete" {
                reportOutcome(.lateCleanup)
            } else if failure == nil {
                reportOutcome(.acknowledged)
            } else {
                reportOutcome(.failed)
            }
        }
    }

    // MARK: - Cleanup

    /// Bypass backoff only for the selected drink’s unresolved types. Leave the
    /// automatic attempt budget, permission checks and unrelated deadlines intact.
    /// - Parameter identities: Local upload or cleanup identities shown on one issue row.
    /// - Throws: A missing attachment or local storage failure.
    func retryIssues(_ identities: Set<String>) throws {
        guard let context else { throw PersistenceError.notAttached }
        let local = ModelContext(context.container)
        local.autosaveEnabled = false
        let enabled = try HealthExportPersistence.isEnabled(in: local, owner: client.queueOwner)
        let selected = Array(identities)
        let jobs = try local.fetch(FetchDescriptor<PersistentHealthExport>(
            predicate: #Predicate { selected.contains($0.identity) }))
        for job in jobs where client.queueOwner.owns(job.ownerID) {
            guard job.operation == "delete" || (job.operation == "upload" && enabled) else { continue }
            if job.cleanupOutcome == .unconfirmed && job.failureCategory != "unsafeMatch" {
                job.status = "pending"
            }
            if job.status == "pending" { job.nextAttemptAt = nil }
        }
        if local.hasChanges { try commit(local) }
        wake()
    }

    /// Attempts cleanup by stable identity, even when new uploads are disabled.
    ///
    /// - Parameters:
    ///   - record: Local deletion job for a type that may have been written.
    ///   - context: Context used to persist the attempt before calling Health.
    /// - Throws: A storage error reading or committing cleanup state.
    private func cleanup(_ record: PersistentHealthExport, in context: ModelContext) async throws {
        let entryID = record.entryID
        let entry = try historyEntry(id: entryID, for: context)
        guard historyPolicy == .incompleteReplica || entry == nil || entry?.deletedAt != nil,
              let type = HealthWriteType(rawValue: record.typeID),
              record.identity == HealthSampleSpecification.syncIdentifier(entryID: entryID, type: type) else {
            apply(.invalidPayload, to: record)
            try commit(context)
            return
        }
        if record.status == "inFlight" && record.attemptCount >= 3 {
            record.stopCleanup(reason: "unconfirmedRemoval")
            try commit(context)
            return
        }
        guard let access = try await checkedJob(record, type: type, in: context) else { return }
        let job = access.job
        let refreshed = access.context
        let identity = job.identity
        let latest = try historyEntry(id: entryID, for: refreshed)
        guard historyPolicy == .incompleteReplica || latest == nil || latest?.deletedAt != nil else { return }
        if let earliest = access.earliest,
           job.cleanupSample.map({ $0.loggedAt >= earliest }) != true {
            job.stopCleanup(reason: "outsideQueryWindow")
            try commit(refreshed)
            return
        }
        guard access.allowed else {
            if job.status != "authorizationBlocked" {
                apply(.authorization, to: job)
                try commit(refreshed)
            }
            return
        }
        let target = HealthDeletionTarget(entryID: entryID, type: type, syncIdentifier: identity,
                                          sample: job.cleanupSample)
        job.status = "inFlight"
        job.attemptCount = min(job.attemptCount, 1_000_000) + 1
        job.nextAttemptAt = nil
        try commit(refreshed)
        let attempt = job.attemptCount
        let failure: HealthExportFailure?
        do {
            #if DEBUG && os(iOS)
            try debugHarness.beforeDeletion()
            #endif
            try await client.delete(target)
            #if DEBUG && os(iOS)
            await debugHarness.afterSuccessfulDeletion(type: type)
            #endif
            failure = nil
        } catch { failure = error as? HealthExportFailure ?? .temporary }
        let acknowledgement = ModelContext(refreshed.container)
        acknowledgement.autosaveEnabled = false
        guard let current = try acknowledgement.fetch(FetchDescriptor<PersistentHealthExport>(predicate: #Predicate { $0.identity == identity })).first,
              current.operation == "delete" else { throw PersistenceError.missingIntent }
        guard client.queueOwner.owns(current.ownerID), current.entryID == entryID,
              current.status == "inFlight", current.attemptCount == attempt else { return }
        if failure == .invalidPayload {
            current.stopCleanup(reason: "unsafeMatch")
        } else {
            apply(failure, to: current)
        }
        if failure == nil {
            if historyContainer != nil {
                acknowledgement.delete(current)
            } else {
                // Orphaned intents from an older caller have no drink left to purge.
                if try historyEntry(id: entryID, for: acknowledgement) == nil {
                    acknowledgement.delete(current)
                } else {
                    try HealthExportPersistence.purgeCompletedDeletions(in: acknowledgement)
                }
            }
        }
        try commitSyncResult(failure, in: acknowledgement)
        if historyContainer != nil {
            reportOutcome(failure == nil ? .cleanedUp : .cleanupQueued)
        }
    }

    // MARK: - Outcomes and Persistence

    enum WorkerOutcome: String {
        var message: String {
            switch self {
            case .stagedWaiting, .acknowledged, .failed: "\(healthWorkerPlatform) | \(rawValue)"
            default: rawValue
            }
        }

        case stagedWaiting = "Storage | staged work waiting for history"
        case waiting = "Health upload deferred pending history arrival."
        case lateCleanup = "Separate-store late upload settled into cleanup."
        case acknowledged = "Health worker | upload acknowledged"
        case failed = "Health worker | upload failure recorded"
        case cleanedUp = "Separate-store Health cleanup acknowledged."
        case cleanupQueued = "Separate-store Health cleanup remains queued."
    }

    private func reportOutcome(_ outcome: WorkerOutcome) {
        #if DEBUG
        if reportedOutcomes.insert(outcome).inserted { logOutcome(outcome) }
        #endif
    }

    /// Updates a job after an attempt without committing its context.
    ///
    /// - Parameters:
    ///   - failure: Nil acknowledges success. Temporary failures and bounded missing results schedule retries.
    ///   - current: The job in the context that will commit the outcome.
    private func apply(_ failure: HealthExportFailure?, to current: PersistentHealthExport) {
        switch failure {
        case nil:
            current.status = "succeeded"
            current.failureCategory = nil
            current.nextAttemptAt = nil
        case .authorization:
            current.status = "authorizationBlocked"
            current.failureCategory = "authorization"
            current.nextAttemptAt = nil
        case .invalidPayload:
            current.status = "invalid"
            current.failureCategory = "invalidPayload"
            current.nextAttemptAt = nil
        case .unconfirmedRemoval where current.attemptCount >= 3:
            // Count durable cleanup attempts across launches, including interrupted requests.
            current.stopCleanup(reason: "unconfirmedRemoval")
        case .temporary, .unconfirmedRemoval:
            current.status = "pending"
            current.failureCategory = failure == .temporary ? "temporary" : "unconfirmedRemoval"
            let delay = Self.retryDelay(attempt: current.attemptCount, jitter: jitter())
            current.nextAttemptAt = now().addingTimeInterval(delay)
        }
    }

    /// Save the device-local result atomically with the job acknowledgement, even for
    /// deletions that retire the job. A later success cannot hide a failure in this pass.
    private func commitSyncResult(_ failure: HealthExportFailure?, in context: ModelContext) throws {
        let preference = try context.fetch(FetchDescriptor<PersistentHealthSyncPreference>()).first
            ?? PersistentHealthSyncPreference()
        if preference.modelContext == nil { context.insert(preference) }
        if !client.queueOwner.owns(preference.ownerID) {
            preference.ownerID = client.queueOwner.id
            preference.isEnabled = false
            preference.enabledAt = nil
        }
        syncFailed = syncFailed || failure != nil
        preference.lastSyncAt = now()
        preference.lastSyncSucceeded = !syncFailed
        try commit(context)
    }

    /// Saves a worker transaction and rolls it back on failure.
    ///
    /// - Parameter context: Worker-owned context containing the pending state changes.
    /// - Throws: The injected failure or the underlying save error.
    private func commit(_ context: ModelContext) throws {
        do { try beforeSave(); try context.save() }
        catch { context.rollback(); throw error }
    }

    // MARK: - Retry Scheduling

    /// Equal jitter: first delay 15–30 seconds, doubling to a hard 6-hour cap.
    ///
    /// - Parameters:
    ///   - attempt: One-based attempt count. Values below one use the initial delay.
    ///   - jitter: Fraction clamped to zero through one. Nonfinite values use the midpoint.
    /// - Returns: Delay in seconds before the next automatic attempt.
    static func retryDelay(attempt: Int, jitter: Double) -> TimeInterval {
        let ceiling = min(21_600.0, 30 * pow(2, Double(min(20, max(0, attempt - 1)))))
        let fraction = jitter.isFinite ? min(1, max(0, jitter)) : 0.5
        return ceiling * (0.5 + fraction * 0.5)
    }

    private func scheduleNextAttempt() {
        guard active, let context else { return }
        let delay: TimeInterval
        do {
            try beforeSchedulingRead()
            let context = ModelContext(context.container)
            let enabled = try HealthExportPersistence.isEnabled(in: context, owner: client.queueOwner)
            let records = try context.fetch(FetchDescriptor<PersistentHealthExport>())
            // Missing replica rows wait for a caller wake after delivery, not a due-date spin.
            let available: Set<UUID>?
            if historyPolicy == .incompleteReplica {
                available = Set(try historyContext(for: context)
                    .fetch(FetchDescriptor<PersistentDrinkEntry>()).map(\.id))
            } else { available = nil }
            let due = records.filter { client.queueOwner.owns($0.ownerID) }
                .filter { $0.operation == "delete" || available?.contains($0.entryID) != false }
                .filter { ($0.operation == "delete" || (enabled && $0.operation == "upload")) && $0.status == "pending" }
                .compactMap(\.nextAttemptAt).min()
            guard persistenceFailed || due != nil else { return }
            delay = persistenceFailed ? 30 : max(1, due!.timeIntervalSince(now()))
        } catch {
            // A failed queue read must not prevent the next recovery attempt.
            persistenceFailed = true
            delay = 30
        }
        timer = Task { [weak self, sleep] in
            do { try await sleep(delay) } catch { return }
            guard !Task.isCancelled, let self, self.active else { return }
            // A later wake may cancel a sleeping timer, never the pass it already started.
            self.timer = nil
            await self.process()
        }
    }

    enum PersistenceError: Error { case notAttached, missingIntent }
}
