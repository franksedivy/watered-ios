import Foundation
import SwiftData
import Testing
import CoreData
@testable import Watered

/// Exercises the existing worker with history and Health models in distinct containers.
@MainActor
struct SeparatedHealthWorkerTests {
    private enum Failure: Error { case injected }
    private let date = Date(timeIntervalSince1970: 1000)

    // MARK: - History Migration and Late Arrivals

    /// Checks both arrival orders for copies of a deleted drink.
    ///
    /// - Parameter markerArrivesLate: Whether the deletion marker follows the unmarked copy.
    @Test(arguments: [false, true])
    func lateMatchingUUIDKeepsDeletionAndSettlesOnlyExistingWork(markerArrivesLate: Bool) async throws {
        let local = try AppStores.inMemory()
        // The migration needs the same history schema as the actual replica.
        let schema = Schema(SharedHistorySchema.models)
        let history = try ModelContainer(for: schema, configurations: ModelConfiguration(
            schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let deleted = entry()
        let visible = entry()
        let absentID = UUID()
        let source = ModelContext(local.history)
        let original = PersistentDrinkEntry(drinkEntry: deleted)
        if !markerArrivesLate { original.deletedAt = date }
        source.insert(original)
        source.insert(PersistentDrinkEntry(drinkEntry: visible))
        try source.save()

        let work = ModelContext(local.health)
        try HealthExportPersistence.setEnabled(true, in: work, at: date)
        let acknowledged = PersistentHealthExport(entryID: deleted.id, type: .water, payload: nil)
        acknowledged.status = "succeeded"
        acknowledged.mayHaveWritten = true
        work.insert(acknowledged)
        let waiting = PersistentHealthExport(entryID: absentID, type: .water, payload: Data([1]))
        waiting.status = "awaitingDrink"
        work.insert(waiting)
        try work.save()

        try HistoryMigration.copy(from: local.history, to: history)
        let client = Client()
        let writes = SharedHistoryWrites(history: history, health: local.health, client: client)
        #expect(try writes.visibleDrinks().contains { $0.id == deleted.id } == markerArrivesLate)
        let imported = ModelContext(history)
        let matching = PersistentDrinkEntry(drinkEntry: deleted)
        if markerArrivesLate { matching.deletedAt = date }
        imported.insert(matching)
        imported.insert(PersistentDrinkEntry(drinkEntry: visible))
        try imported.save()

        #expect(try writes.visibleDrinks().map(\.id) == [visible.id])
        #expect(await writes.reconcile())
        #expect(await writes.reconcile())
        let rowsAfterImport = try ModelContext(history).fetch(FetchDescriptor<PersistentDrinkEntry>())
        let markedCopies = rowsAfterImport.filter { $0.id == deleted.id }
        #expect(markedCopies.count == 2 && markedCopies.allSatisfy { $0.deletedAt == date })
        #expect(try writes.visibleDrinks().map(\.id) == [visible.id])
        #expect(client.writes.isEmpty && client.deletions.count == 1)
        let jobs = try rows(local.health)
        #expect(jobs.count == 1 && jobs.first?.entryID == absentID && jobs.first?.status == "awaitingDrink")
        #expect(jobs.first?.payload == Data([1]))
    }

    @Test func historyMigrationRollsBackAndPreservesSourceAndMarkers() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let schema = Schema(SharedHistorySchema.models)
        func open(_ name: String) throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema,
                url: folder.appendingPathComponent(name), cloudKitDatabase: .none))
        }
        let original = entry()
        let deleted = entry()
        try autoreleasepool {
            let source = try open("source.store")
            let context = ModelContext(source)
            context.insert(PersistentDrinkEntry(drinkEntry: original))
            let marked = PersistentDrinkEntry(drinkEntry: deleted)
            marked.deletedAt = date
            context.insert(marked)
            context.insert(PersistentAppSettings(appSettings: .defaults()))
            try context.save()
            let target = try open("target.store")
            #expect(throws: Failure.self) {
                try HistoryMigration.copy(from: source, to: target) { throw Failure.injected }
            }
            #expect(try ModelContext(target).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0)
            try HistoryMigration.copy(from: source, to: target)
        }
        let source = try open("source.store")
        let target = try open("target.store")
        for container in [source, target] {
            let context = ModelContext(container)
            let records = try context.fetch(FetchDescriptor<PersistentDrinkEntry>())
            #expect(records.count == 2)
            #expect(records.first { $0.id == deleted.id }?.deletedAt == date)
            #expect(records.first { $0.id == original.id }?.drinkEntry()?.catalogueSnapshot == original.catalogueSnapshot)
            #expect(try context.fetchCount(FetchDescriptor<PersistentAppSettings>()) == 1)
        }
        #expect(throws: HistoryMigration.Failure.destinationNotEmpty) {
            try HistoryMigration.copy(from: source, to: target)
        }
        let (_, health) = try stores()
        let client = Client()
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        let writes = SharedHistoryWrites(history: target, health: health, client: client)
        #expect(await writes.reconcile())
        #expect(try rows(health).isEmpty)
        #expect(client.writes.isEmpty && client.deletions.isEmpty)
    }

    // GIVEN a failed queue commit after a successful history commit
    // WHEN the worker restarts with a wider set of permissions
    // THEN the original drink remains visible once and is never backfilled
    @Test func failedHandoffPreservesLocalSuccess() async throws {
        let (history, health) = try stores()
        let client = Client()
        let writes = SharedHistoryWrites(history: history, health: health, client: client)
        try writes.worker.setEnabled(true)
        writes.worker.beforeHandoffSave = { throw Failure.injected }
        let drink = entry()
        try writes.create(drink)
        #expect(try writes.visibleDrinks().map(\.id) == [drink.id])
        await writes.worker.pendingHandoff?.value
        #expect(writes.worker.handoffFailed)
        client.caffeineAuthorized = true
        let reopened = SharedHistoryWrites(history: history, health: health, client: client)
        #expect(await reopened.reconcile())
        #expect(try reopened.visibleDrinks().map(\.id) == [drink.id])
        #expect(try rows(health).isEmpty)
        #expect(client.writes.isEmpty)
    }

    // GIVEN a queue acknowledgement with a reused identity
    // WHEN the post-commit handoff sees existing work
    // THEN it cannot replace the acknowledgement or start a second upload
    @Test func handoffPreservesAcknowledgedWork() async throws {
        let (history, health) = try stores()
        let writes = SharedHistoryWrites(history: history, health: health, client: Client())
        try writes.worker.setEnabled(true)
        let drink = entry()
        let local = ModelContext(health)
        let job = PersistentHealthExport(entryID: drink.id, type: .water, payload: nil)
        job.status = "succeeded"
        job.mayHaveWritten = true
        local.insert(job)
        try local.save()
        try writes.create(drink)
        await writes.worker.pendingHandoff?.value
        #expect(try rows(health).map(\.status) == ["succeeded"])
    }

    // MARK: - Shared History Writes

    #if DEBUG
    @Test func reattachingIgnoresQueuedHintsFromPreviousObservation() async throws {
        let (history, health) = try stores()
        let writes = SharedHistoryWrites(history: history, health: health, client: Client())
        let center = NotificationCenter()
        writes.observeImports(center: center)
        center.post(name: .NSPersistentStoreRemoteChange, object: nil)
        writes.stopObservingImports()
        writes.observeImports(center: center)
        defer { writes.stopObservingImports() }
        center.post(name: .NSPersistentStoreRemoteChange, object: nil)
        for _ in 0..<100 where writes.importRevision == 0 { await Task.yield() }
        #expect(writes.importRevision == 1)
        #expect(!writes.isImporting)
    }

    @Test func importHintRefreshesFreshHistoryWithoutCreatingHealthWork() async throws {
        let (history, health) = try stores()
        let client = Client()
        let writes = SharedHistoryWrites(history: history, health: health, client: client)
        let center = NotificationCenter()
        writes.observeImports(center: center)
        writes.observeImports(center: center)
        defer { writes.stopObservingImports() }
        try writes.worker.setEnabled(true)
        #expect(try writes.visibleDrinks().isEmpty)
        let entry = entry()
        let context = ModelContext(history)
        context.insert(PersistentDrinkEntry(drinkEntry: entry))
        try context.save()
        center.post(name: .NSPersistentStoreRemoteChange, object: nil)
        for _ in 0..<100 where writes.importRevision == 0 { await Task.yield() }
        #expect(writes.importRevision == 1)
        #expect(try writes.visibleDrinks().map(\.id) == [entry.id])
        #expect(await writes.reconcile())
        #expect(try rows(health).isEmpty)
        #expect(client.writes.isEmpty && client.deletions.isEmpty)
        _ = try writes.delete(entryIDs: [entry.id])
        #expect(try writes.visibleDrinks().isEmpty)
        writes.stopObservingImports()
        let revision = writes.importRevision
        center.post(name: .NSPersistentStoreRemoteChange, object: nil)
        await Task.yield()
        #expect(writes.importRevision == revision)
        writes.setActive(true)
        #expect(writes.importRevision == revision + 1)
        writes.setActive(false)
    }
    #endif

    @Test func sharedBoundaryRetainsDeletionAcrossRestartAndRejectsIdentityReuse() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let drink = entry()
        do {
            let (history, health) = try stores(folder: folder)
            let writes = SharedHistoryWrites(history: history, health: health, client: Client(), now: { self.date })
            try writes.worker.setEnabled(true)
            try writes.create(drink)
            await writes.worker.pendingHandoff?.value
            _ = try writes.delete(entryIDs: [drink.id])
        }
        let (history, health) = try stores(folder: folder)
        let client = Client()
        let writes = SharedHistoryWrites(history: history, health: health, client: client,
            now: { self.date.addingTimeInterval(100) })
        #expect(await writes.reconcile())
        _ = try writes.delete(entryIDs: [drink.id])
        #expect(await writes.reconcile())
        let records = try ModelContext(history).fetch(FetchDescriptor<PersistentDrinkEntry>())
        #expect(records.count == 1 && records.first?.deletedAt == date)
        #expect(records.first?.drinkEntry() == nil)
        #expect(throws: DrinkEntryPersistence.SaveError.self) { try writes.create(drink) }
        #expect(try rows(health).isEmpty)
        #expect(client.writes.isEmpty && client.deletions.isEmpty)
    }

    // GIVEN a failed local commit with a stable drink identity
    // WHEN the same drink is imported or explicitly resubmitted while a new grant arrives
    // THEN only resubmission exports the types eligible before the new commit, once
    @Test(arguments: [false, true])
    func rollbackRequiresLocalResubmission(resubmit: Bool) async throws {
        let (history, health) = try stores()
        let client = Client()
        let writes = SharedHistoryWrites(history: history, health: health, client: client)
        try writes.worker.setEnabled(true)
        let drink = entry()
        #expect(throws: Failure.self) {
            try writes.create(drink) { throw Failure.injected }
        }
        #expect(try ModelContext(history).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0)
        #expect(try rows(health).isEmpty)
        #expect(await writes.reconcile())
        if resubmit {
            try writes.create(drink) { client.caffeineAuthorized = true }
            #expect(try writes.visibleDrinks().map(\.id) == [drink.id])
        } else {
            let context = ModelContext(history)
            context.insert(PersistentDrinkEntry(drinkEntry: drink))
            context.insert(PersistentDrinkEntry(drinkEntry: entry())) // Import has no local intent.
            try context.save()
        }
        #expect(await writes.reconcile())
        #expect(await writes.reconcile())
        #expect(client.deletions.isEmpty)
        guard resubmit else {
            #expect(client.writes.isEmpty)
            #expect(try rows(health).isEmpty)
            return
        }
        #expect(client.writes.count == 1)
        let sample = try #require(client.writes.first)
        #expect(sample.entryID == drink.id && sample.loggedAt == drink.loggedAt)
        #expect(sample.type == .water && sample.quantity == 170 && sample.unit == .milliliters)
    }

    // GIVEN a drink already exported from this replica
    // WHEN the marker fails first and cleanup preparation fails on retry
    // THEN only the committed marker hides the drink and further logging still works
    @Test func replicaDeletionSeparatesVisibilityFromCleanup() async throws {
        let (history, health) = try stores()
        let client = Client()
        let writes = SharedHistoryWrites(history: history, health: health, client: client, now: { self.date })
        try writes.worker.setEnabled(true)
        let drink = entry()
        try writes.create(drink)
        #expect(await writes.reconcile())
        let original = try #require(client.writes.first)
        #expect(throws: Failure.self) {
            try SeparatedDrinkDeletion.delete(entryIDs: [drink.id], history: history, health: health,
                at: date, historyPolicy: .incompleteReplica) {
                if case .hideHistory = $0 { throw Failure.injected }
            }
        }
        #expect(try writes.visibleDrinks().map(\.id) == [drink.id])
        #expect(try rows(health).first?.status == "succeeded")
        let outcome = try SeparatedDrinkDeletion.delete(entryIDs: [drink.id], history: history, health: health,
            at: date, historyPolicy: .incompleteReplica) {
            if case .prepareCleanup = $0 { throw Failure.injected }
        }
        #expect(outcome == .deletedWithPendingRecovery)
        #expect(try writes.visibleDrinks().isEmpty)
        let next = entry()
        try writes.create(next)
        #expect(try writes.visibleDrinks().map(\.id) == [next.id])
        #expect(await writes.reconcile())
        #expect(await writes.reconcile())
        #expect(client.deletions.map(\.syncIdentifier) == [original.syncIdentifier])
        #expect(client.writes.map(\.entryID) == [drink.id, next.id])
    }

    // MARK: - Stalled Health Requests

    #if DEBUG
    // GIVEN a foreground refresh and a worker access check held by the device test control
    // WHEN a local save fails, the draft is retried and a second drink is logged and deleted
    // THEN navigation and history progress before release and only the retained drink uploads
    @Test(.timeLimit(.minutes(1)))
    func deviceStallAllowsDraftRetryAndHistoryNavigation() async throws {
        let (history, health) = try stores()
        let stall = DebugHealthStall()
        let client = Client()
        client.stall = stall
        let permissions = HealthAuthorizationController(client: client)
        let writes = SharedHistoryWrites(history: history, health: health, client: client)
        try writes.worker.setEnabled(true)
        stall.arm()
        defer { stall.resume() }
        let refresh = permissions.refreshAuthorization()
        while stall.heldCount == 0 { await Task.yield() }

        var navigation = WateredNavigationState()
        navigation.openAddDrink()
        let draft = AddDrinkSheetDraft(categoryID: "water", drinkID: "still-water",
                                      caffeineVariant: .regular, shotCount: 1, volumeValue: 200, unit: .milliliters)
        navigation.addDrinkDraft = draft
        let first = entry(), second = entry()
        func submit(_ drink: DrinkEntry, fail: Bool = false) throws {
            try writes.create(drink) { if fail { throw Failure.injected } }
            navigation.didSave(method: .form)
        }
        #expect(throws: Failure.self) { try submit(first, fail: true) }
        #expect(navigation.isShowingAddDrinkSheet && navigation.addDrinkDraft == draft)
        #expect(try writes.visibleDrinks().isEmpty)
        try submit(first)
        #expect(!navigation.isShowingAddDrinkSheet && navigation.addDrinkDraft == nil)
        let worker = Task { await writes.reconcile() }
        while stall.heldCount < 2 { await Task.yield() }
        navigation.openAddDrink()
        try submit(second)
        navigation.selectedTab = .stats
        #expect(try writes.visibleDrinks().count == 2)
        _ = try writes.delete(entryIDs: [second.id])
        #expect(try writes.visibleDrinks().map(\.id) == [first.id])
        let handled = navigation.handle(WidgetRoute.today.url)
        #expect(handled)
        #expect(navigation.selectedTab == .today)
        #expect(client.writes.isEmpty && permissions.statuses.isEmpty)
        #expect(permissions.refreshAuthorization() == refresh)
        await writes.worker.pendingHandoff?.value
        stall.resume()
        await refresh.value
        #expect(await worker.value)
        #expect(await writes.reconcile())
        #expect(stall.heldCount == 0 && !stall.isArmed && stall.started == nil)
        #expect(permissions.statuses[.water] == .authorized)
        #expect(client.writes.map(\.entryID) == [first.id])
        #expect(client.deletions.isEmpty)
    }
    #endif

    enum ChangeWhileChecking: CaseIterable { case disable, revoke, replaceOwner, cancel }

    // GIVEN one frozen water job and a held permission lookup
    // WHEN repeated retries coalesce and the original request loses authority
    // THEN no write starts until a fresh pass confirms access for the original owner
    @Test(arguments: ChangeWhileChecking.allCases)
    func delayedUploadAccessRevalidatesIntent(change: ChangeWhileChecking) async throws {
        let (history, health) = try stores()
        let client = Client()
        client.pauseAccess = true
        let writes = SharedHistoryWrites(history: history, health: health, client: client)
        try writes.worker.setEnabled(true)
        let drink = entry()
        try writes.create(drink)
        let check = Task { await writes.reconcile() }
        await client.waitForRequest()
        defer { client.resume() }
        for _ in 0..<10 { await writes.worker.process(retryNow: true) }
        #expect(client.accessChecks == 1)
        switch change {
        case .disable: try writes.worker.setEnabled(false)
        case .revoke: client.accessAllowed = false
        case .replaceOwner: client.queueOwner = .installation(UUID())
        case .cancel: check.cancel()
        }
        client.resume()
        #expect(await check.value)
        #expect(client.writes.isEmpty)
        let pending = try #require(rows(health).first)
        #expect(!pending.mayHaveWritten && pending.attemptCount == 0)
        client.queueOwner = .isolated
        client.accessAllowed = true
        client.caffeineAuthorized = true
        try writes.worker.setEnabled(true)
        #expect(await writes.reconcile())
        #expect(client.writes.map(\.entryID) == [drink.id])
        #expect(client.writes.map(\.type) == [.water])
    }

    // GIVEN a suspended access check or a write already submitted to Health
    // WHEN two new drinks commit and the original is deleted before the reply
    // THEN history stays usable and only a submitted write requires cleanup
    @Test(arguments: [false, true])
    func deletionDuringUploadKeepsLocalActionsAvailable(beforeSubmission: Bool) async throws {
        let (history, health) = try stores()
        let client = Client()
        client.pauseAccess = beforeSubmission
        client.pauseUpload = !beforeSubmission
        let writes = SharedHistoryWrites(history: history, health: health, client: client, now: { self.date })
        try writes.worker.setEnabled(true)
        let drink = entry()
        try writes.create(drink)
        let task = Task { await writes.reconcile() }
        await client.waitForRequest()
        defer { client.resume() }
        let first = entry(), second = entry()
        try writes.create(first)
        try writes.create(second)
        #expect(try writes.visibleDrinks().count == 3)
        #expect(try writes.delete(entryIDs: [drink.id]) == .deletedWithPendingRecovery)
        #expect(Set(try writes.visibleDrinks().map(\.id)) == [first.id, second.id])
        await writes.worker.pendingHandoff?.value
        #expect(try rows(health).count == 3)
        #expect(client.accessChecks == 1)
        client.resume()
        #expect(await task.value)
        #expect(await writes.reconcile())
        #expect(await writes.reconcile())
        #expect(client.writes.count == (beforeSubmission ? 2 : 3))
        #expect(client.deletions.map(\.entryID) == (beforeSubmission ? [] : [drink.id]))
        #expect(Set(try rows(health).map(\.entryID)) == [first.id, second.id])
        let historyRows = try ModelContext(history).fetch(FetchDescriptor<PersistentDrinkEntry>())
        #expect(historyRows.first { $0.id == drink.id }?.deletedAt == date)
    }

    // MARK: - Incomplete History

    /// Missing history preserves captured eligibility across restart and later arrival.
    @Test func incompleteHistoryWaitsAcrossRestart() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let drink = entry()
        try autoreleasepool {
            let (history, health) = try stores(folder: folder)
            try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
            try seedCommittedDrink(drink, history: history, health: health, client: Client())
            let local = ModelContext(health)
            let job = try #require(local.fetch(FetchDescriptor<PersistentHealthExport>()).first)
            job.status = "awaitingDrink"
            try local.save()
            try removeHistoryOnly(history)
            try SeparatedDrinkSave.recover(history: history, health: health, historyPolicy: .incompleteReplica)
            #expect(try rows(health).first?.status == "awaitingDrink")
        }
        let (history, health) = try stores(folder: folder)
        let client = Client()
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health, historyPolicy: .incompleteReplica)
        #if DEBUG
        var events: [HealthExportCoordinator.WorkerOutcome] = []
        worker.logOutcome = { events.append($0) }
        #endif
        await worker.process()
        #if DEBUG
        #expect(events == [.stagedWaiting])
        #endif
        #expect(client.writes.isEmpty && client.deletions.isEmpty)
        #expect(try rows(health).first?.status == "awaitingDrink")
        let shared = ModelContext(history)
        shared.insert(PersistentDrinkEntry(drinkEntry: drink))
        try shared.save()
        await worker.process()
        await worker.process()
        #expect(!worker.persistenceFailed)
        #expect(client.writes.count == 1 && client.deletions.isEmpty)
        #expect(try rows(health).first?.status == "succeeded")
    }

    @Test func missingPendingUploadWaitsWithoutChangingRetryState() async throws {
        let (history, health) = try stores()
        let drink = entry()
        let client = Client()
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        try seedCommittedDrink(drink, history: history, health: health, client: client)
        try removeHistoryOnly(history)
        let local = ModelContext(health)
        let job = try #require(local.fetch(FetchDescriptor<PersistentHealthExport>()).first)
        job.attemptCount = 2
        job.failureCategory = "temporary"
        job.nextAttemptAt = date
        try local.save()
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health, historyPolicy: .incompleteReplica)
        await worker.process(retryNow: true)
        await worker.process(retryNow: true)
        let retained = try #require(rows(health).first)
        #expect(retained.status == "pending" && retained.attemptCount == 2)
        #expect(retained.nextAttemptAt == date && retained.failureCategory == "temporary")
        #expect(client.writes.isEmpty && client.deletions.isEmpty)
        let shared = ModelContext(history)
        shared.insert(PersistentDrinkEntry(drinkEntry: drink))
        try shared.save()
        await worker.process()
        #expect(client.writes.count == 1 && client.deletions.isEmpty)
    }

    /// An absent row after upload is unknown; a durable marker is explicit deletion evidence.
    ///
    /// - Parameter explicitDeletion: Whether to mark the drink deleted or remove the history row without a marker.
    @Test(arguments: [false, true])
    func incompleteHistoryDuringUpload(explicitDeletion: Bool) async throws {
        let (history, health) = try stores()
        let drink = entry()
        let client = Client()
        client.pauseUpload = true
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        try seedCommittedDrink(drink, history: history, health: health, client: client)
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health, historyPolicy: .incompleteReplica)
        let running = Task { await worker.process() }
        await client.waitForRequest()
        if explicitDeletion {
            _ = try worker.delete(entryIDs: [drink.id])
        } else {
            try removeHistoryOnly(history)
        }
        #expect(client.deletions.isEmpty)
        client.resume()
        await running.value
        await worker.process()
        #expect(!worker.persistenceFailed && client.maximumConcurrent == 1)
        #expect(client.writes.count == 1)
        if explicitDeletion {
            #expect(client.deletions.count == 1)
            #expect(try rows(health).isEmpty)
            let marker = try ModelContext(history).fetch(FetchDescriptor<PersistentDrinkEntry>()).first
            #expect(marker?.deletedAt != nil)
        } else {
            #expect(client.deletions.isEmpty)
            #expect(try rows(health).first?.status == "succeeded")
        }
    }

    // MARK: - Imported Drinks and Deletions

    /// Models imported rows through direct persistence only; never invokes local creation capture.
    ///
    /// - Parameter initiallyEnabled: Whether local Health export was enabled when the history arrived.
    @Test(arguments: [false, true])
    func importedHistoryNeverCapturesHealthEligibility(initiallyEnabled: Bool) async throws {
        let (history, health) = try stores()
        let client = Client()
        client.caffeineAuthorized = true
        try HealthExportPersistence.setEnabled(initiallyEnabled, in: ModelContext(health))
        let imported = entry()
        let context = ModelContext(history)
        context.insert(PersistentDrinkEntry(drinkEntry: imported))
        try context.save()
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health)
        await worker.process()
        // Consent changes and repeated processing must not backfill imported history.
        try HealthExportPersistence.setEnabled(!initiallyEnabled, in: ModelContext(health))
        await worker.process(retryNow: true)
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        await worker.process(retryNow: true)
        #expect(!worker.persistenceFailed)
        #expect(try rows(health).isEmpty)
        #expect(client.writes.isEmpty && client.deletions.isEmpty)
        #expect(try ModelContext(history).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 1)
    }

    /// A remote-like physical removal during live upload must wait for its callback before cleanup.
    ///
    /// - Parameter failUpload: Whether the suspended upload reports failure after deletion.
    @Test(arguments: [false, true])
    func importedDeletionDuringUploadRetainsCleanup(failUpload: Bool) async throws {
        let (history, health) = try stores()
        let client = Client()
        client.pauseUpload = true
        client.failUpload = failUpload
        let drink = entry()
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        try seedCommittedDrink(drink, history: history, health: health, client: client)
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health)
        let running = Task { await worker.process() }
        await client.waitForRequest()
        try removeHistoryOnly(history)
        try HealthExportPersistence.setEnabled(false, in: ModelContext(health))
        await worker.process()
        #expect(client.deletions.isEmpty)
        #expect(try rows(health).first?.status == "inFlight")
        client.resume()
        await running.value
        #expect(!worker.persistenceFailed)
        #expect(client.maximumConcurrent == 1)
        #expect(client.writes.count == 1 && client.deletions.count == 1)
        #expect(client.deletions.first?.entryID == drink.id)
        #expect(try rows(health).isEmpty)
        await worker.process()
        #expect(client.deletions.count == 1)
    }

    /// Cleanup remains device-local after history removal, disk reopen and a permission failure.
    ///
    /// - Parameter policy: Determines whether missing history alone can authorise cleanup.
    @Test(arguments: [HealthHistoryPolicy.authoritativeLocal, .incompleteReplica])
    func importedDeletionPreservesBlockedCleanupAcrossReopen(policy: HealthHistoryPolicy) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let drink = entry()
        let id = drink.id
        let retryDate = Date(timeIntervalSince1970: 999999)
        try autoreleasepool {
            let (history, health) = try stores(folder: folder)
            let shared = ModelContext(history)
            shared.insert(PersistentDrinkEntry(drinkEntry: drink))
            try shared.save()
            let local = ModelContext(health)
            // A synthetic existing cleanup job, independent of the row's payload and lifecycle.
            let job = PersistentHealthExport(entryID: id, type: .water, payload: nil)
            job.operation = "delete"
            job.status = "authorizationBlocked"
            job.mayHaveWritten = true
            job.attemptCount = 3
            job.nextAttemptAt = retryDate
            job.failureCategory = "authorization"
            local.insert(job)
            try local.save()
            try removeHistoryOnly(history)
        }
        let (history, health) = try stores(folder: folder)
        for _ in 0..<2 { try SeparatedDrinkDeletion.recover(history: history, health: health, historyPolicy: policy) }
        let retained = try #require(rows(health).first)
        #expect(retained.entryID == id && retained.operation == "delete")
        #expect(retained.status == "authorizationBlocked" && retained.attemptCount == 3)
        #expect(retained.nextAttemptAt == retryDate && retained.failureCategory == "authorization")
        #expect(retained.payload == nil && retained.mayHaveWritten)
        let client = Client()
        client.deletionFailure = .authorization
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health, historyPolicy: policy)
        await worker.process()
        #expect(try rows(health).first?.status == "authorizationBlocked")
        #expect(client.writes.isEmpty && client.deletions.count == 1)
        client.deletionFailure = nil
        await worker.process(retryNow: true)
        #expect(!worker.persistenceFailed && client.writes.isEmpty)
        #expect(client.deletions.count == 2 && client.deletions.first == client.deletions.last)
        #expect(client.deletions.last?.entryID == id)
        #expect(try rows(health).isEmpty)
    }

    // MARK: - Authoritative History

    /// Characterizes the existing local-only precondition, NOT a safe cloud integration contract.
    @Test func authoritativeRecoveryCannotDistinguishPartialImportFromDeletion() throws {
        let (history, health) = try stores()
        let local = ModelContext(health)
        let acknowledged = PersistentHealthExport(entryID: entry().id, type: .water, payload: nil)
        acknowledged.status = "succeeded"
        acknowledged.mayHaveWritten = true
        let staged = PersistentHealthExport(entryID: entry().id, type: .water, payload: nil)
        staged.status = "awaitingDrink"
        local.insert(acknowledged)
        local.insert(staged)
        try local.save()
        // Empty history here represents a hypothetical incomplete replica. These calls are
        // intentionally unsafe for that replica and demonstrate why live attachment is blocked.
        try SeparatedDrinkSave.recover(history: history, health: health)
        try SeparatedDrinkDeletion.recover(history: history, health: health)
        let jobs = try rows(health)
        #expect(jobs.count == 1)
        #expect(jobs.first?.entryID == acknowledged.entryID)
        #expect(jobs.first?.operation == "delete" && jobs.first?.status == "pending")
    }

    /// Simulates history-only delivery of a physical removal, without local deletion hooks.
    ///
    /// - Parameter history: Store to remove drinks from while leaving local Health work untouched.
    /// - Throws: A failure fetching or saving the synthetic history.
    private func removeHistoryOnly(_ history: ModelContainer) throws {
        let context = ModelContext(history)
        for row in try context.fetch(FetchDescriptor<PersistentDrinkEntry>()) { context.delete(row) }
        try context.save()
    }

    // MARK: - Worker Startup and Recovery

    /// Startup activates only captured work and stores acknowledgements in the Health container.
    @Test func startupRecoversFrozenEligibility() async throws {
        let (history, health) = try stores()
        let client = Client()
        let drink = entry()
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        try seedCommittedDrink(drink, history: history, health: health, client: client, legacyBlocked: true)
        let frozen = try #require(rows(health).first).payload
        client.caffeineAuthorized = true // Must not create a newly eligible caffeine export.
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health)
        await worker.process()
        await worker.process()
        #expect(!worker.persistenceFailed)
        #expect(client.writes.count == 1)
        #expect(client.writes.first?.type == .water)
        #expect(try rows(health).first?.status == "succeeded")
        #expect(try rows(health).first?.payload == frozen)
        #expect(try ModelContext(history).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 1)
    }

    /// A failed recovery commit prevents all Health I/O until a subsequent pass succeeds.
    @Test func recoveryFailureStopsWorker() async throws {
        let (history, health) = try stores()
        let client = Client()
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        try seedCommittedDrink(entry(), history: history, health: health, client: client, legacyBlocked: true)
        var fail = true
        let worker = HealthExportCoordinator(client: client, beforeSave: { if fail { throw Failure.injected } })
        worker.attach(history: history, health: health)
        await worker.process()
        #expect(worker.persistenceFailed && client.writes.isEmpty)
        #expect(try rows(health).first?.status == "awaitingDrink")
        fail = false
        await worker.process()
        #expect(!worker.persistenceFailed && client.writes.count == 1)
    }

    #if DEBUG
    @Test func workerReportsCommittedOutcomesOnceAndSkipsIdlePasses() async throws {
        let (history, health) = try stores()
        let client = Client()
        client.caffeineAuthorized = true
        client.failUpload = true
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health)
        var events: [HealthExportCoordinator.WorkerOutcome] = []
        worker.logOutcome = { events.append($0) }
        try seedCommittedDrink(entry(), history: history, health: health, client: client)
        #expect(events.isEmpty)
        await worker.process()
        #expect(client.writes.count == 2)
        #expect(events == [.failed])
        client.failUpload = false
        await worker.process(retryNow: true)
        #expect(events == [.failed, .acknowledged])
        #expect(try rows(health).allSatisfy { $0.status == "succeeded" })
        await worker.process()
        #expect(events == [.failed, .acknowledged])
    }
    #endif

    // MARK: - Upload and Cleanup Acknowledgements

    /// The first status read and a new worker reopening the same files see one committed Water write.
    @Test func waterStatusSurvivesReopeningWithoutRetry() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let client = Client()

        func checkStatus(_ worker: HealthExportCoordinator) throws {
            let snapshot = try worker.exportStatus()
            #expect(snapshot.enabled)
            #expect(snapshot.statuses[.water]?.message(enabled: snapshot.enabled) == "Sent to Apple Health: 1")
            #expect(snapshot.statuses[.caffeine]?.message(enabled: snapshot.enabled) == "No eligible exports")
            #expect(snapshot.statuses[.alcohol]?.message(enabled: snapshot.enabled) == "No eligible exports")
        }

        do {
            let (history, health) = try stores(folder: folder)
            try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
            try seedCommittedDrink(entry(), history: history, health: health, client: client)
            let worker = HealthExportCoordinator(client: client)
            worker.attach(history: history, health: health)
            await worker.process()
            try checkStatus(worker)
        }

        let (history, health) = try stores(folder: folder)
        let reopened = HealthExportCoordinator(client: client)
        reopened.attach(history: history, health: health)
        try checkStatus(reopened)
        #expect(client.writes.count == 1)
        #expect(client.deletions.isEmpty)
    }

    /// Late success or failure after deletion cannot revive history or overlap cleanup with upload.
    /// - Parameter failUpload: Whether the outstanding upload reports an uncertain failure.
    @Test(arguments: [false, true])
    func deletionDuringUploadWaitsForCallback(failUpload: Bool) async throws {
        let (history, health) = try stores()
        let client = Client()
        client.pauseUpload = true
        client.failUpload = failUpload
        let drink = entry()
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        try seedCommittedDrink(drink, history: history, health: health, client: client)
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health)
        let running = Task { await worker.process() }
        await client.waitForRequest()
        #expect(try worker.delete(entryIDs: [drink.id]) == .deletedWithPendingRecovery)
        #expect(try rows(health).first?.operation == "upload")
        #expect(try ModelContext(history).fetch(FetchDescriptor<PersistentDrinkEntry>()).first?.deletedAt != nil)
        try HealthExportPersistence.setEnabled(false, in: ModelContext(health))
        await worker.process() // Coalesces; must not recover while the upload is suspended.
        #expect(client.deletions.isEmpty)
        client.resume()
        await running.value
        #expect(!worker.persistenceFailed)
        #expect(client.maximumConcurrent == 1)
        #expect(client.deletions.count == 1)
        #expect(client.deletions.first?.entryID == drink.id)
        #expect(try rows(health).isEmpty)
        #expect(try ModelContext(history).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0)
        await worker.process()
        #expect(client.deletions.count == 1)
    }

    /// A lost upload acknowledgement reopens as uncertain work and retries the original identity/payload.
    @Test func interruptedAcknowledgementRecoversAfterDiskReopen() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let client = Client()
        try await writeBeforeReopen(folder: folder, client: client)
        let (history, health) = try stores(folder: folder)
        #expect(try rows(health).first?.status == "inFlight")
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health)
        await worker.process()
        #expect(!worker.persistenceFailed)
        #expect(client.writes.count == 2)
        #expect(client.writes.first == client.writes.last)
        #expect(try rows(health).first?.status == "succeeded")
    }

    /// A lost cleanup acknowledgement remains retryable even after the history row is gone.
    @Test func cleanupAcknowledgementFailureRetainsLocalWork() async throws {
        let (history, health) = try stores()
        let client = Client()
        let drink = entry()
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        try seedCommittedDrink(drink, history: history, health: health, client: client)
        let first = HealthExportCoordinator(client: client)
        first.attach(history: history, health: health)
        await first.process()
        _ = try SeparatedDrinkDeletion.delete(entryIDs: [drink.id], history: history, health: health)
        var commits = 0
        let worker = HealthExportCoordinator(client: client, beforeSave: {
            commits += 1
            if commits == 2 { throw Failure.injected }
        })
        worker.attach(history: history, health: health)
        await worker.process()
        #expect(worker.persistenceFailed)
        #expect(try rows(health).first?.status == "inFlight")
        await worker.process()
        #expect(!worker.persistenceFailed)
        #expect(client.deletions.count == 2)
        #expect(client.deletions.first == client.deletions.last)
        #expect(try rows(health).isEmpty)
    }

    // GIVEN a persisted local sync preference
    // WHEN the worker reopens and processes requests or idle passes
    // THEN only acknowledged requests update the last sync result
    @Test func syncResultPersistsAcrossReopenAndOnlyChangesAfterRequests() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let client = Client()
        let drink = entry()
        func preference(_ health: ModelContainer) throws -> PersistentHealthSyncPreference {
            try #require(ModelContext(health).fetch(FetchDescriptor<PersistentHealthSyncPreference>()).first)
        }
        do {
            let (history, health) = try stores(folder: folder)
            let worker = HealthExportCoordinator(client: client, now: { self.date })
            worker.attach(history: history, health: health)
            try worker.setEnabled(true)
            #expect(try preference(health).lastSyncAt == nil)
            try seedCommittedDrink(drink, history: history, health: health, client: client)
            client.failUpload = true
            await worker.process()
            #expect(try preference(health).lastSyncSucceeded == false)
        }
        let (history, health) = try stores(folder: folder)
        let retry = date.addingTimeInterval(1)
        let worker = HealthExportCoordinator(client: client, now: { retry })
        worker.attach(history: history, health: health)
        await worker.process()
        #expect(try preference(health).lastSyncAt == date)
        #expect(try preference(health).lastSyncSucceeded == false)
        client.failUpload = false
        await worker.process(retryNow: true)
        #expect(try preference(health).lastSyncAt == retry)
        #expect(try preference(health).lastSyncSucceeded == true)
        _ = try worker.delete(entryIDs: [drink.id])
        client.deletionFailure = .unconfirmedRemoval
        await worker.process()
        #expect(try preference(health).lastSyncSucceeded == false)
        client.deletionFailure = nil
        await worker.process(retryNow: true)
        #expect(try rows(health).isEmpty)
        #expect(try preference(health).lastSyncSucceeded == true)
    }

    // MARK: - Unconfirmed Removal

    // GIVEN a previously viewed issue
    // WHEN the store reopens and another type or cleanup fails
    // THEN retries stay read and new issues notify once per drink
    @Test func readingIssuesSurvivesReopeningAndRetriesButNewIssuesNotify() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = UUID()
        do {
            let (_, health) = try stores(folder: folder)
            let context = ModelContext(health)
            let job = PersistentHealthExport(entryID: id, type: .water, payload: nil)
            job.failureCategory = "temporary"
            job.nextAttemptAt = .distantFuture
            context.insert(job)
            try context.save()
            let issues = HealthIssueRecords()
            try issues.refresh(in: ModelContext(health))
            #expect(issues.unreadCount == 1)
            try issues.refresh(in: ModelContext(health), markSeen: true)
            #expect(issues.unreadCount == 0 && issues.records.count == 1)
        }
        let (_, health) = try stores(folder: folder)
        let context = ModelContext(health)
        let job = try #require(context.fetch(FetchDescriptor<PersistentHealthExport>()).first)
        #expect(job.nextAttemptAt == Date.distantFuture)
        job.attemptCount += 1
        try context.save()
        let issues = HealthIssueRecords()
        try issues.refresh(in: ModelContext(health))
        #expect(issues.unreadCount == 0 && issues.records.count == 1)
        context.insert(PersistentHealthExport(entryID: id, type: .caffeine, payload: nil, invalid: true))
        try context.save()
        try issues.refresh(in: ModelContext(health))
        #expect(issues.unreadCount == 1 && issues.records.count == 2)
        try issues.refresh(in: ModelContext(health), markSeen: true)
        #expect(issues.unreadCount == 0 && issues.affectedCount == 1)
        job.operation = "delete"
        job.status = "removalUnconfirmed"
        try context.save()
        try issues.refresh(in: ModelContext(health))
        #expect(issues.unreadCount == 1)
    }

    // GIVEN a dismissed upload failure
    // WHEN automatic retries succeed and later cleanup exhausts its attempts
    // THEN dismissal preserves retries and the final warning appears as unread
    @Test func dismissalSurvivesReopeningWithoutCancellingRetriesOrLaterCleanup() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let client = Client()
        let drink = entry()
        client.failUpload = true
        do {
            let (history, health) = try stores(folder: folder)
            let worker = HealthExportCoordinator(client: client, now: { self.date }, jitter: { 0 })
            worker.attach(history: history, health: health)
            try worker.setEnabled(true)
            try seedCommittedDrink(drink, history: history, health: health, client: client)
            await worker.process()
            let issues = HealthIssueRecords()
            try issues.refresh(in: ModelContext(health))
            #expect(issues.records.first?.canDismiss == false)
            try worker.retryIssues(Set(issues.records.map(\.identity)))
            await worker.process()
            try issues.refresh(in: ModelContext(health))
            #expect(issues.records.first?.canDismiss == true)
            try issues.dismiss(issues.records, in: health)
            #expect(issues.records.isEmpty)
            #expect(try DrinkHealthIssue.read(from: health).isEmpty)
            #expect(try rows(health).first?.nextAttemptAt == date.addingTimeInterval(30))
        }
        let (history, health) = try stores(folder: folder)
        let worker = HealthExportCoordinator(client: client, now: { self.date.addingTimeInterval(60) })
        worker.attach(history: history, health: health)
        await worker.process()
        #expect(client.writes.count == 3)
        let issues = HealthIssueRecords()
        try issues.refresh(in: ModelContext(health))
        #expect(issues.records.isEmpty)
        client.failUpload = false
        await worker.process(retryNow: true)
        #expect(try rows(health).first?.status == "succeeded")
        client.deletionFailure = .unconfirmedRemoval
        _ = try worker.delete(entryIDs: [drink.id])
        for _ in 0..<2 { await worker.process(retryNow: true) }
        try issues.refresh(in: ModelContext(health), markSeen: true)
        let temporary = issues.records
        #expect(temporary.first?.canDismiss == true)
        try issues.dismiss(temporary, in: health)
        #expect(issues.records.isEmpty)
        await worker.process(retryNow: true)
        try issues.dismiss(temporary, in: health)
        #expect(issues.unreadCount == 1)
        #expect(issues.records.first?.canRetry == true)
        try issues.dismiss(issues.records, in: health)
        #expect(issues.records.isEmpty)
        #expect(try rows(health).first?.cleanupOutcome == .unconfirmed)
    }

    // GIVEN two independent removal deadlines
    // WHEN one drink is retried
    // THEN the other deadline is preserved
    @Test func explicitRetryPreservesOtherDrinkDeadlines() async throws {
        let (history, health) = try stores()
        let client = Client()
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health)
        let context = ModelContext(health)
        let ids = [UUID(), UUID()]
        for id in ids {
            let job = PersistentHealthExport(entryID: id, type: .water, payload: nil)
            job.operation = "delete"
            job.mayHaveWritten = true
            job.failureCategory = "temporary"
            job.nextAttemptAt = .distantFuture
            context.insert(job)
        }
        try context.save()
        let selected = HealthSampleSpecification.syncIdentifier(entryID: ids[0], type: .water)
        try worker.retryIssues([selected])
        await worker.process()
        #expect(client.deletions.map(\.syncIdentifier) == [selected])
        let remaining = try rows(health)
        #expect(remaining.map(\.entryID) == [ids[1]])
        #expect(remaining.first?.nextAttemptAt == Date.distantFuture)
    }

    // GIVEN a missing sample across store reopens
    // WHEN automatic attempts run out
    // THEN only targeted retries resume removal and confirmation clears the record
    @Test func zeroResultsStopAcrossReopensAndRequireIndividualReview() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let client = Client()
        client.deletionFailure = .unconfirmedRemoval
        let drink = entry()
        do {
            let (history, health) = try stores(folder: folder)
            let worker = HealthExportCoordinator(client: client)
            worker.attach(history: history, health: health)
            try worker.setEnabled(true)
            try seedCommittedDrink(drink, history: history, health: health, client: client)
            await worker.process()
            try worker.setEnabled(false)
            _ = try worker.delete(entryIDs: [drink.id])
        }

        for attempt in 1...3 {
            let (history, health) = try stores(folder: folder)
            let worker = HealthExportCoordinator(client: client, now: { self.date }, jitter: { 0 })
            worker.attach(history: history, health: health)
            await worker.process(retryNow: true)
            await worker.process()
            let job = try #require(rows(health).first)
            #expect(job.attemptCount == attempt)
            #expect(client.deletions.count == attempt)
            if attempt < 3 {
                #expect(job.nextAttemptAt == date.addingTimeInterval(attempt == 1 ? 15 : 30))
            } else {
                #expect(job.cleanupOutcome == .unconfirmed)
                #expect(job.nextAttemptAt == nil)
            }
        }

        let (history, health) = try stores(folder: folder)
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health)
        await worker.process(retryNow: true)
        #expect(client.deletions.count == 3)
        let job = try #require(rows(health).first)
        let identity = job.identity
        try worker.retryIssues([identity])
        await worker.process()
        #expect(client.deletions.count == 4)
        #expect(try rows(health).first?.cleanupOutcome == .unconfirmed)
        #expect(try rows(health).first?.cleanupDrinkName == drink.displayName)
        #expect(try rows(health).first?.cleanupVolumeML == 200)
        client.deletionFailure = nil
        try worker.retryIssues([identity])
        await worker.process()
        #expect(try rows(health).isEmpty)
        #expect(client.deletions.count == 5)
        #expect(client.writes.count == 1)
    }

    // MARK: - Watch Health Lifecycle

    // GIVEN simulator history and a fresh local Health store
    // WHEN the Watch activates
    // THEN consent defaults off and no real Health adapter is attached
    #if targetEnvironment(simulator)
    @Test func watchSimulatorIsolatesFixtureHistory() throws {
        let (history, _) = try stores()
        let session = WatchHealthSession()
        session.setActive(true, history: history)
        defer { session.setActive(false, history: history) }
        let writes = try #require(session.writes)
        #expect(session.client is FakeHealthKitClient)
        #expect(try !writes.worker.exportStatus().enabled)
    }
    #endif

    // GIVEN a queued wake followed by immediate suspension
    // WHEN the Watch relaunches and a deletion marker arrives after upload
    // THEN work resumes once and expired cleanup stays stopped after another activation
    @Test func watchActivationAndImportRespectCleanupWindow() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let client = Client()
        let drink = entry()
        do {
            let (history, health) = try stores(folder: folder)
            let session = WatchHealthSession(client: client) { health }
            session.setActive(true, history: history)
            let writes = try #require(session.writes)
            try writes.worker.setEnabled(true)
            try writes.create(drink)
            session.setActive(false, history: history)
            await writes.worker.pendingHandoff?.value
            #expect(client.writes.isEmpty)
            #expect(try rows(health).first?.status == "pending")
        }
        do {
            let (history, health) = try stores(folder: folder)
            let session = WatchHealthSession(client: client) { health }
            client.earliestCleanupDate = date
            session.setActive(true, history: history)
            defer { session.setActive(false, history: history) }
            let worker = try #require(session.writes?.worker)
            try await waitForPass(worker, after: 0)
            #expect(client.writes.map(\.entryID) == [drink.id])
            try SeparatedDrinkDeletion.hide(entryIDs: [drink.id], history: history, at: date)
            client.earliestCleanupDate = date.addingTimeInterval(1)
            let revision = worker.progressRevision
            session.historyChanged(.importEnded)
            try await waitForPass(worker, after: revision)
            #expect(try rows(health).first?.cleanupOutcome == .unconfirmed)
        }
        let (history, health) = try stores(folder: folder)
        let session = WatchHealthSession(client: client) { health }
        client.earliestCleanupDate = date
        session.setActive(true, history: history)
        defer { session.setActive(false, history: history) }
        let worker = try #require(session.writes?.worker)
        try await waitForPass(worker, after: 0)
        #expect(try rows(health).first?.cleanupOutcome == .unconfirmed)
        #expect(client.deletions.isEmpty && client.writes.count == 1)
    }

    // GIVEN a captured upload that aged out while suspended
    // WHEN automatic processing resumes repeatedly
    // THEN the worker retains the issue without writing a sample
    @Test func expiredWatchUploadRemainsStopped() async throws {
        let (history, health) = try stores()
        let client = Client()
        let writes = SharedHistoryWrites(history: history, health: health, client: client)
        try writes.worker.setEnabled(true)
        try writes.create(entry())
        client.earliestCleanupDate = date.addingTimeInterval(1)
        #expect(await writes.reconcile())
        client.earliestCleanupDate = date
        #expect(await writes.reconcile())
        #expect(client.writes.isEmpty)
        #expect(try rows(health).first?.failureCategory == "outsideQueryWindow")
    }

    /// Wait for the scheduled foreground wake without driving the worker from the test.
    private func waitForPass(_ worker: HealthExportCoordinator, after revision: Int) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while worker.progressRevision == revision && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(worker.progressRevision > revision)
        #expect(!worker.persistenceFailed)
    }

    // MARK: - Watch Quick Log

    // GIVEN a Watch with its own switch and current write grants
    // WHEN Quick Log commits a catalogue drink and receives a second submission
    // THEN each eligible sample uses the original time and frozen quantity once
    @Test(arguments: ["still-water", "latte", "beer"])
    func watchQuickLogExportsCapturedTypes(id: String) async throws {
        let (history, health) = try stores()
        let client = Client()
        client.caffeineAuthorized = true
        client.alcoholAuthorized = true
        let session = WatchHealthSession(client: client) { health }
        session.setActive(true, history: history)
        defer { session.setActive(false, history: history) }
        let writes = try #require(session.writes)
        try writes.worker.setEnabled(true)
        let draft = WatchQuickLog(unit: .milliliters, enabledDrinkIDs: [id])
        draft.selectedDrinkID = id
        let catalogue = try DrinkCatalogueLoader().load()
        let saved = try draft.save(catalogue: { catalogue }, persist: {
            try session.save($0, history: history)
        }, now: { date })
        #expect(saved)
        let duplicate = try draft.save(catalogue: { catalogue }, persist: { _ in
            Issue.record("A completed draft cannot commit again")
        })
        #expect(!duplicate)
        let drink = try #require(draft.savedEntry)
        try await waitForPass(writes.worker, after: 0)
        let expected: Set<HealthWriteType> = id == "latte" ? [.water, .caffeine]
            : id == "beer" ? [.water, .alcohol] : [.water]
        #expect(Set(client.writes.map(\.type)) == expected)
        #expect(client.writes.count == expected.count)
        for sample in client.writes {
            #expect(sample.entryID == drink.id && sample.loggedAt == date)
            #expect(sample.quantity > 0)
            let facts = drink.catalogueSnapshot
            #expect(sample.source == drink.source && sample.catalogueVersion == facts.catalogueVersion)
            switch sample.type {
            case .water:
                #expect(sample.unit == .milliliters && sample.quantity == facts.waterAmount)
            case .caffeine:
                #expect(sample.unit == .milligrams && sample.quantity == facts.caffeineAmount)
            case .alcohol:
                let abv = try #require(facts.alcoholABV)
                let ml = drink.amount.volume.converted(to: .milliliters).value
                #expect(sample.unit == .count)
                #expect(abs(sample.quantity - ml * abv * 0.789 / 14) < 1e-9)
            }
        }
    }

    // GIVEN the iPhone is enabled and Watch caffeine access is denied
    // WHEN Watch consent changes and caffeine is granted after creation
    // THEN only the eligible Watch water resumes and neither gap is backfilled
    @Test func watchConsentAndGrantsRemainLocalAtCreation() async throws {
        let (history, health) = try stores()
        let (_, phone) = try stores()
        try HealthExportPersistence.setEnabled(true, in: ModelContext(phone))
        let client = Client()
        let session = WatchHealthSession(client: client) { health }
        session.setActive(true, history: history)
        defer { session.setActive(false, history: history) }
        let writes = try #require(session.writes)
        try session.save(entry(), history: history)
        try writes.worker.setEnabled(true)
        let eligible = entry()
        try session.save(eligible, history: history)
        try writes.worker.setEnabled(false)
        client.caffeineAuthorized = true
        try session.save(entry(), history: history)
        try await waitForPass(writes.worker, after: 0)
        #expect(client.writes.isEmpty)
        let revision = writes.worker.progressRevision
        try writes.worker.setEnabled(true)
        try await waitForPass(writes.worker, after: revision)
        #expect(client.writes.map(\.entryID) == [eligible.id])
        #expect(client.writes.map(\.type) == [.water])
        #expect(try writes.visibleDrinks().count == 3)
        #expect(try rows(phone).isEmpty)
    }

    // GIVEN no Watch write grants and a Health store that initially cannot open
    // WHEN logging before and after storage recovery and later granting access
    // THEN reactivation reuses one worker, preserves all three drinks and infers no upload
    @Test func watchUnavailableStorageAndPermissionsKeepLoggingAvailable() async throws {
        let (history, health) = try stores()
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        let client = FakeHealthKitClient()
        let existing = entry()
        try WatchLocalStore(container: history).save(existing)
        var attempts = 0
        let session = WatchHealthSession(client: client) {
            attempts += 1
            if attempts == 1 { throw Failure.injected }
            return health
        }
        session.setActive(true, history: history)
        defer { session.setActive(false, history: history) }
        #expect(session.failed && session.writes == nil)
        try session.save(entry(), history: history)
        session.retry(history: history)
        let writes = try #require(session.writes)
        session.setActive(false, history: history)
        session.setActive(true, history: history)
        #expect(!session.failed && attempts == 2)
        #expect(session.writes === writes)
        try session.save(entry(), history: history)
        client.statuses[.water] = .authorized
        try await waitForPass(writes.worker, after: 0)
        let drinks = try writes.visibleDrinks()
        #expect(drinks.count == 3 && drinks.contains { $0.id == existing.id })
        #expect(try rows(health).isEmpty)
        #expect(client.requestCount == 0)
    }

    // MARK: - Owner-only Cleanup

    // GIVEN a previously enabled installation with a delayed owner lookup
    // WHEN a drink is logged and the owner resolves before retry
    // THEN only that installation sees a dismissible notice and no sample can be sent
    @Test func delayedOwnerCannotBackfill() async throws {
        let (history, health) = try stores()
        let client = Client()
        let owner = HealthQueueOwner.installation(UUID())
        client.queueOwner = owner
        let writes = SharedHistoryWrites(history: history, health: health, client: client)
        try writes.worker.setEnabled(true)
        client.queueOwner = .unavailable
        let drink = entry()
        try writes.create(drink)
        #expect(try writes.visibleDrinks().map(\.id) == [drink.id])
        client.queueOwner = owner
        await writes.worker.pendingHandoff?.value
        let issues = HealthIssueRecords()
        try issues.refresh(in: ModelContext(health), owner: .installation(UUID()))
        #expect(issues.records.isEmpty)
        try issues.refresh(in: ModelContext(health), owner: owner)
        let notice = try #require(issues.records.first)
        #expect(notice.canDismiss && !notice.canRetry && notice.sample == nil)
        #expect(notice.noticeLoggedAt == drink.loggedAt)
        #expect(try DrinkHealthIssue.read(from: health, owner: owner)[drink.id] == [:])
        try writes.worker.retryIssues([notice.identity])
        await writes.worker.process(retryNow: true)
        #expect(client.writes.isEmpty && client.deletions.isEmpty)
        try issues.dismiss([notice], in: health)
        #expect(try rows(health).isEmpty)
    }

    // GIVEN a restored copy containing both an upload and a possible deletion
    // WHEN a replacement installation opts in and retries
    // THEN only its own new drink can produce Health I/O
    @Test(arguments: [false, true])
    func copiedWorkCannotTransferBetweenInstallations(unbound: Bool) async throws {
        let (history, original) = try stores()
        let (_, copy) = try stores()
        let first = Client()
        if !unbound { first.queueOwner = .installation(UUID()) }
        let source = SharedHistoryWrites(history: history, health: original, client: first)
        try source.worker.setEnabled(true)
        let deleted = entry()
        try source.create(deleted)
        #expect(await source.reconcile())
        _ = try source.delete(entryIDs: [deleted.id])
        try source.create(entry())
        await source.worker.pendingHandoff?.value
        let restored = ModelContext(copy)
        let preference = try #require(ModelContext(original).fetch(FetchDescriptor<PersistentHealthSyncPreference>()).first)
        restored.insert(PersistentHealthSyncPreference(copying: preference))
        for job in try rows(original) { restored.insert(PersistentHealthExport(copying: job)) }
        try restored.save()
        let second = Client()
        second.queueOwner = .installation(UUID())
        let replacement = SharedHistoryWrites(history: history, health: copy, client: second)
        #expect(try !replacement.worker.exportStatus().enabled)
        #expect(await replacement.reconcile())
        try replacement.worker.setEnabled(true)
        let fresh = entry()
        try replacement.create(fresh)
        try replacement.worker.retryIssues(Set(try rows(original).map(\.identity)))
        await replacement.worker.process(retryNow: true)
        #expect(second.writes.map(\.entryID) == [fresh.id])
        #expect(second.deletions.isEmpty)
        #expect(try rows(copy).count == 3)
    }

    // GIVEN a blocked removal on disk and a suspended permission recheck
    // WHEN the user reads or dismisses the issue before another denial
    // THEN the choice survives reopening and a later grant still permits cleanup
    @Test(arguments: [false, true])
    func delayedCleanupAccessPreservesIssueState(dismiss: Bool) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let client = Client()
        client.queueOwner = .installation(UUID())
        let drink = entry()
        do {
            let (history, health) = try stores(folder: folder)
            let writes = SharedHistoryWrites(history: history, health: health, client: client)
            try writes.worker.setEnabled(true)
            try writes.create(drink)
            #expect(await writes.reconcile())
            _ = try writes.delete(entryIDs: [drink.id])
            client.accessAllowed = false
            #expect(await writes.reconcile())
            let issues = HealthIssueRecords()
            try issues.refresh(in: ModelContext(health), owner: client.queueOwner)
            try #require(issues.unreadCount == 1 && issues.records.first?.needsPermission == true)

            client.pauseAccess = true
            let check = Task { await writes.reconcile() }
            await client.waitForRequest()
            defer { client.resume() }
            try issues.refresh(in: ModelContext(health), markSeen: true, owner: client.queueOwner)
            if dismiss { try issues.dismiss(issues.records, in: health) }
            client.resume()
            #expect(await check.value)
            #expect(client.deletions.isEmpty)
        }

        let (history, health) = try stores(folder: folder)
        let reopened = HealthIssueRecords()
        try reopened.refresh(in: ModelContext(health), owner: client.queueOwner)
        #expect(reopened.unreadCount == 0)
        #expect(reopened.affectedCount == (dismiss ? 0 : 1))
        #expect(try rows(health).first?.status == "authorizationBlocked")
        client.accessAllowed = true
        let writes = SharedHistoryWrites(history: history, health: health, client: client)
        #expect(await writes.reconcile())
        #expect(client.deletions.map(\.entryID) == [drink.id])
        #expect(try rows(health).isEmpty)
    }

    // GIVEN a Health deletion that withholds its reply
    // WHEN the user saves twice, reads history and deletes again
    // THEN all local actions finish before the reply and the late result cannot revive a drink
    @Test(arguments: [false, true])
    func stalledCleanupLeavesLocalActionsAvailable(enabled: Bool) async throws {
        let (history, health) = try stores()
        let client = Client()
        let writes = SharedHistoryWrites(history: history, health: health, client: client)
        try writes.worker.setEnabled(true)
        let old = entry()
        try writes.create(old)
        #expect(await writes.reconcile())
        try writes.worker.setEnabled(enabled)
        _ = try writes.delete(entryIDs: [old.id])
        client.pauseDeletion = true
        let task = Task { await writes.reconcile() }
        await client.waitForRequest()
        defer { client.resume() }
        let first = entry(), second = entry()
        try writes.create(first)
        try writes.create(second)
        #expect(try writes.visibleDrinks().count == 2)
        _ = try writes.delete(entryIDs: [first.id])
        #expect(try writes.visibleDrinks().map(\.id) == [second.id])
        client.resume()
        #expect(await task.value)
        #expect(await writes.reconcile())
        #expect(client.deletions.map(\.entryID) == [old.id])
        #expect(client.writes.map(\.entryID) == (enabled ? [old.id, second.id] : [old.id]))
    }

    // GIVEN a possible write before, on or after the Watch visibility boundary
    // WHEN a deletion marker arrives while uploads are disabled
    // THEN only a visible sample may reach HealthKit
    @Test(arguments: [-1.0, 0.0, 1.0])
    func cleanupChecksCurrentWindow(offset: Double) async throws {
        let (history, health) = try stores()
        let client = Client()
        let writes = SharedHistoryWrites(history: history, health: health, client: client)
        try writes.worker.setEnabled(true)
        let drink = entry()
        try writes.create(drink)
        #expect(await writes.reconcile())
        try writes.worker.setEnabled(false)
        _ = try writes.delete(entryIDs: [drink.id])
        client.earliestCleanupDate = date.addingTimeInterval(-offset)
        #expect(await writes.reconcile())
        #expect(client.deletions.count == (offset < 0 ? 0 : 1))
        if offset < 0 {
            let job = try #require(rows(health).first)
            #expect(job.cleanupOutcome == .unconfirmed)
            #expect(job.attemptCount == 0)
            client.earliestCleanupDate = date
            await writes.worker.process(retryNow: true)
            #expect(client.deletions.isEmpty)
            try writes.worker.retryIssues([job.identity])
            #expect(await writes.reconcile())
            #expect(client.deletions.count == 1)
        }
        #expect(try rows(health).isEmpty)
    }

    // GIVEN a lost acknowledgement on the final automatic removal attempt
    // WHEN the worker resumes and a general retry is requested
    // THEN only an explicit retry of this sample permits another request
    @Test func interruptedFinalRemovalWaitsForIndividualRetry() async throws {
        let (history, health) = try stores()
        let client = Client()
        let writes = SharedHistoryWrites(history: history, health: health, client: client)
        try writes.worker.setEnabled(true)
        let drink = entry()
        try writes.create(drink)
        #expect(await writes.reconcile())
        _ = try writes.delete(entryIDs: [drink.id])
        let local = ModelContext(health)
        let job = try #require(local.fetch(FetchDescriptor<PersistentHealthExport>()).first)
        job.status = "inFlight"
        job.attemptCount = 3
        try local.save()
        await writes.worker.process(retryNow: true)
        #expect(client.deletions.isEmpty)
        #expect(try rows(health).first?.cleanupOutcome == .unconfirmed)
        try writes.worker.retryIssues([job.identity])
        #expect(await writes.reconcile())
        #expect(client.deletions.count == 1)
    }

    // MARK: - Store Fixtures

    /// Releases the first worker/containers before the caller reopens the same fixture files.
    /// - Parameters:
    ///   - folder: Isolated disk directory.
    ///   - client: Recording fake retained across the simulated restart.
    /// - Throws: Setup/save errors.
    private func writeBeforeReopen(folder: URL, client: Client) async throws {
        let (history, health) = try stores(folder: folder)
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        try seedCommittedDrink(entry(), history: history, health: health, client: client)
        var commits = 0
        let worker = HealthExportCoordinator(client: client, beforeSave: {
            commits += 1
            if commits == 2 { throw Failure.injected }
        })
        worker.attach(history: history, health: health)
        #if DEBUG
        worker.logOutcome = { _ in Issue.record("Acknowledgement was not committed") }
        #endif
        await worker.process()
        #expect(worker.persistenceFailed && client.writes.count == 1)
    }

    /// Creates independent cloud-disabled containers, in memory or at isolated fixture URLs.
    /// - Parameter folder: Optional directory for restart testing.
    /// - Returns: History and local Health containers.
    /// - Throws: Container initialization errors.
    private func stores(folder: URL? = nil) throws -> (ModelContainer, ModelContainer) {
        let historySchema = Schema([PersistentDrinkEntry.self])
        let healthSchema = Schema([PersistentHealthExport.self, PersistentHealthSyncPreference.self])
        let historyConfig = folder.map { ModelConfiguration(schema: historySchema,
            url: $0.appendingPathComponent("history.store"), cloudKitDatabase: .none) }
            ?? ModelConfiguration(schema: historySchema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let healthConfig = folder.map { ModelConfiguration(schema: healthSchema,
            url: $0.appendingPathComponent("health.store"), cloudKitDatabase: .none) }
            ?? ModelConfiguration(schema: healthSchema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return (try ModelContainer(for: historySchema, configurations: historyConfig),
                try ModelContainer(for: healthSchema, configurations: healthConfig))
    }

    /// Returns a synthetic drink with water and caffeine facts; grants initially allow only water.
    private func entry() -> DrinkEntry {
        DrinkEntry(amount: .init(value: 200, unit: .milliliters), date: date,
            catalogueSnapshot: .init(drinkID: "synthetic", drinkName: "Synthetic", caffeineVariant: .regular,
                shotCount: nil, hydrationContribution: 170, caffeineAmount: 40,
                catalogueVersion: "original", calculationVersion: "original", catalogueSchemaVersion: 6,
                waterAmount: 170))
    }

    /// Reads committed local jobs through a fresh context; propagates fetch errors.
    ///
    /// - Parameter container: Device-local store containing the worker’s persisted jobs.
    private func rows(_ container: ModelContainer) throws -> [PersistentHealthExport] {
        try ModelContext(container).fetch(FetchDescriptor<PersistentHealthExport>())
    }

    // MARK: - Health Client

    /// Records fake I/O and optionally suspends one upload; never touches HealthKit storage.
    @MainActor private final class Client: HealthExportClient {
        var writes: [HealthSampleSpecification] = []
        var deletions: [HealthDeletionTarget] = []
        var caffeineAuthorized = false
        var alcoholAuthorized = false
        var queueOwner: HealthQueueOwner = .isolated
        var accessAllowed: Bool?
        var pauseAccess = false
        #if DEBUG
        var stall: DebugHealthStall?
        #endif
        var accessChecks = 0
        var pauseDeletion = false
        var pauseUpload = false
        var failUpload = false
        var earliestCleanupDate: Date?
        var deletionFailure: HealthExportFailure?
        var maximumConcurrent = 0
        private var concurrent = 0
        private var continuation: CheckedContinuation<Void, Never>?
        private var observer: CheckedContinuation<Void, Never>?
        var knownWriteGrants: Set<HealthWriteType> {
            var grants: Set<HealthWriteType> = [.water]
            if caffeineAuthorized { grants.insert(.caffeine) }
            if alcoholAuthorized { grants.insert(.alcohol) }
            return grants
        }

        func permissionStatus(for type: HealthWriteType) async -> HealthWriteAuthorization {
            #if DEBUG
            await stall?.waitIfArmed(.permission)
            #endif
            let allowed = type == .water || (type == .caffeine && caffeineAuthorized)
                || (type == .alcohol && alcoholAuthorized)
            return allowed ? .authorized : .denied
        }
        func requestWriteAuthorization() async throws { Issue.record("Unexpected permission request") }
        func saveAuthorized(_ specification: HealthSampleSpecification) async throws {
            concurrent += 1
            maximumConcurrent = max(maximumConcurrent, concurrent)
            defer { concurrent -= 1 }
            writes.append(specification)
            if pauseUpload {
                pauseUpload = false
                await withCheckedContinuation { continuation = $0; observer?.resume(); observer = nil }
            }
            if failUpload { throw HealthExportFailure.temporary }
        }
        func writeAccess(for type: HealthWriteType) async -> (allowed: Bool, earliest: Date?) {
            #if DEBUG
            await stall?.waitIfArmed(.worker)
            #endif
            accessChecks += 1
            if pauseAccess {
                pauseAccess = false
                await withCheckedContinuation { continuation = $0; observer?.resume(); observer = nil }
            }
            return (accessAllowed ?? knownWriteGrants.contains(type), earliestCleanupDate)
        }
        func delete(_ target: HealthDeletionTarget) async throws {
            concurrent += 1
            maximumConcurrent = max(maximumConcurrent, concurrent)
            defer { concurrent -= 1 }
            deletions.append(target)
            if pauseDeletion {
                pauseDeletion = false
                await withCheckedContinuation { continuation = $0; observer?.resume(); observer = nil }
            }
            if let deletionFailure { throw deletionFailure }
        }
        func waitForRequest() async {
            if continuation != nil { return }
            await withCheckedContinuation { observer = $0 }
        }
        func resume() { continuation?.resume(); continuation = nil }
    }
}
