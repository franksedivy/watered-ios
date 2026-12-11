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

    #if DEBUG
    @Test func migrationSenderPublishesEachVariantOnceWithoutChangingSource() throws {
        let local = try AppStores.inMemory()
        let context = ModelContext(local.history)
        let fixture = PersistentDrinkEntry(drinkEntry: entry())
        #expect(throws: SyntheticMigrationSender.Failure.invalidFixture) {
            try SyntheticMigrationSender.prepare(from: local.history,
                at: FileManager.default.temporaryDirectory, marked: false)
        }
        fixture.volumeValue = 451
        fixture.catalogueDrinkName = "Synthetic migration water"
        fixture.catalogueVersion = "migration-fixture"
        context.insert(fixture)
        try context.save()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let schema = Schema(SharedHistorySchema.models)
        for marked in [false, true] {
            let directory = folder.appendingPathComponent(marked ? "marked" : "active")
            for _ in 0..<2 {
                #expect(try SyntheticMigrationSender.prepare(from: local.history, at: directory,
                    marked: marked) == fixture.id)
            }
            let sender = try ModelContainer(for: schema, configurations: ModelConfiguration(
                SyntheticMigrationSender.configurationName, schema: schema,
                url: directory.appendingPathComponent("history.store"), cloudKitDatabase: .none))
            let rows = try ModelContext(sender).fetch(FetchDescriptor<PersistentDrinkEntry>())
            #expect(rows.count == 1 && rows.first?.id == fixture.id)
            #expect((rows.first?.deletedAt != nil) == marked)
            #expect(rows.first?.createdAt == fixture.createdAt)
        }
        let originals = try ModelContext(local.history).fetch(FetchDescriptor<PersistentDrinkEntry>())
        #expect(originals.count == 1 && originals.first?.deletedAt == nil)
        #expect(try rows(local.health).isEmpty)
    }
    #endif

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

        let migrated = try AppStores.migrateExistingInstall(local: local, to: history)
        let client = Client()
        let writes = SharedHistoryWrites(history: migrated.history, health: migrated.health, client: client)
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
        // A restart can repeat the migration after duplicate physical rows have arrived.
        _ = try AppStores.migrateExistingInstall(local: local, to: history)
        let rowsAfterImport = try ModelContext(history).fetch(FetchDescriptor<PersistentDrinkEntry>())
        let markedCopies = rowsAfterImport.filter { $0.id == deleted.id }
        #expect(markedCopies.count == 2 && markedCopies.allSatisfy { $0.deletedAt == date })
        #expect(try writes.visibleDrinks().map(\.id) == [visible.id])
        #expect(client.writes.isEmpty && client.deletions.count == 1)
        let jobs = try rows(local.health)
        #expect(jobs.count == 1 && jobs.first?.entryID == absentID && jobs.first?.status == "awaitingDrink")
        #expect(jobs.first?.payload == Data([1]))
    }

    @Test(arguments: [false, true])
    func existingInstallResumesWithOverlapsAndOriginalHealthJobs(interruptAfterCommit: Bool) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let legacy = folder.appendingPathComponent("unused-legacy.store")
        let originalDirectory = folder.appendingPathComponent("original")
        let schema = Schema(SharedHistorySchema.models)
        func openReplica() throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: ModelConfiguration(
                schema: schema, url: folder.appendingPathComponent("replica.store"), cloudKitDatabase: .none))
        }
        let localOnly = entry()
        let cloudOnly = entry()
        let localDelete = entry()
        let cloudDelete = entry()
        let equalOverlap = entry()
        let historyIDs = Set([localOnly.id, cloudOnly.id, localDelete.id, cloudDelete.id, equalOverlap.id])
        let retryDate = date.addingTimeInterval(200)
        let payload = Data([1, 2, 3])
        let goal = HydrationGoalChange(goal: .init(amount: .init(value: 2100, unit: .milliliters)),
                                      changedAt: date, source: .appDefault)

        try autoreleasepool {
            let local = try AppStores.open(legacyURL: legacy, directory: originalDirectory)
            let replica = try openReplica()
            let source = ModelContext(local.history)
            let cloud = ModelContext(replica)
            for entry in [localOnly, localDelete, cloudDelete, equalOverlap] {
                let row = PersistentDrinkEntry(drinkEntry: entry)
                if entry.id == localDelete.id { row.deletedAt = date }
                source.insert(row)
            }
            source.insert(PersistentAppSettings(appSettings: .defaults()))
            source.insert(PersistentHydrationGoalChange(change: goal))
            try source.save()
            for entry in [cloudOnly, localDelete, cloudDelete, equalOverlap] {
                let row = PersistentDrinkEntry(drinkEntry: entry)
                if entry.id == cloudDelete.id { row.deletedAt = date }
                if entry.id == localDelete.id { row.updatedAt = retryDate }
                cloud.insert(row)
            }
            try cloud.save()
            let jobs = ModelContext(local.health)
            try HealthExportPersistence.setEnabled(true, in: jobs, at: date)
            let retry = PersistentHealthExport(entryID: localOnly.id, type: .water, payload: payload)
            retry.attemptCount = 3
            retry.nextAttemptAt = retryDate
            retry.failureCategory = "temporary"
            retry.mayHaveWritten = true
            jobs.insert(retry)
            let acknowledged = PersistentHealthExport(entryID: cloudDelete.id, type: .water, payload: nil)
            acknowledged.status = "succeeded"
            acknowledged.mayHaveWritten = true
            jobs.insert(acknowledged)
            try jobs.save()

            #expect(throws: Failure.self) {
                try AppStores.migrateExistingInstall(local: local, to: replica) { checkpoint in
                    switch (interruptAfterCommit, checkpoint) {
                    case (false, .beforeCommit), (true, .afterCommit): throw Failure.injected
                    default: break
                    }
                }
            }
        }

        let local = try AppStores.open(legacyURL: legacy, directory: originalDirectory)
        let replica = try openReplica()
        let beforeRetry = try ModelContext(replica).fetch(FetchDescriptor<PersistentDrinkEntry>())
        #expect(beforeRetry.count == (interruptAfterCommit ? 5 : 4))
        #expect(beforeRetry.first { $0.id == localDelete.id }?.deletedAt == (interruptAfterCommit ? date : nil))
        let migrated = try AppStores.migrateExistingInstall(local: local, to: replica)
        _ = try AppStores.migrateExistingInstall(local: local, to: replica)
        let context = ModelContext(migrated.history)
        let records = try context.fetch(FetchDescriptor<PersistentDrinkEntry>())
        #expect(records.count == 5 && Set(records.map(\.id)) == historyIDs)
        #expect(records.first { $0.id == localDelete.id }?.deletedAt == date)
        #expect(records.first { $0.id == localDelete.id }?.updatedAt == retryDate)
        #expect(records.first { $0.id == cloudDelete.id }?.deletedAt == date)
        #expect(records.first { $0.id == localOnly.id }?.drinkEntry()?.catalogueSnapshot == localOnly.catalogueSnapshot)
        #expect(try context.fetch(FetchDescriptor<PersistentHydrationGoalChange>()).map(\.id) == [goal.id])
        #expect(try context.fetchCount(FetchDescriptor<PersistentAppSettings>()) == 1)
        let sourceRows = try ModelContext(local.history).fetch(FetchDescriptor<PersistentDrinkEntry>())
        #expect(sourceRows.count == 4 && sourceRows.first { $0.id == cloudDelete.id }?.deletedAt == nil)

        #expect(migrated.health === local.health)
        let jobs = try rows(migrated.health)
        #expect(jobs.count == 2)
        let retry = try #require(jobs.first { $0.entryID == localOnly.id })
        #expect(retry.payload == payload && retry.attemptCount == 3 && retry.nextAttemptAt == retryDate)
        #expect(retry.failureCategory == "temporary" && retry.mayHaveWritten)
        #expect(jobs.first { $0.entryID == cloudDelete.id }?.status == "succeeded")
        #expect(try ModelContext(migrated.health).fetch(FetchDescriptor<PersistentHealthSyncPreference>()).first?.isEnabled == true)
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

    #if DEBUG
    @Test func importHintRefreshesFreshHistoryWithoutCreatingHealthWork() async throws {
        let (history, health) = try stores()
        let client = Client()
        let writes = SharedHistoryWrites(history: history, health: health, client: client)
        let center = NotificationCenter()
        writes.observeImports(center: center)
        writes.observeImports(center: center)
        defer { writes.stopObservingImports() }
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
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
        try autoreleasepool {
            let (history, health) = try stores(folder: folder)
            let writes = SharedHistoryWrites(history: history, health: health, client: Client(), now: { self.date })
            try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
            _ = try writes.create(drink)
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

    @Test func sharedBoundaryFailureWaitsForArrivalWithoutImportBackfill() async throws {
        let (history, health) = try stores()
        let client = Client()
        let writes = SharedHistoryWrites(history: history, health: health, client: client)
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        let drink = entry()
        #expect(throws: Failure.self) {
            try writes.create(drink) { if case .saveDrink = $0 { throw Failure.injected } }
        }
        #expect(try ModelContext(history).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0)
        _ = try writes.delete(entryIDs: [drink.id]) // Missing is not proof of deletion.
        #expect(await writes.reconcile())
        #expect(try rows(health).first?.status == "awaitingDrink")
        let context = ModelContext(history)
        context.insert(PersistentDrinkEntry(drinkEntry: drink))
        context.insert(PersistentDrinkEntry(drinkEntry: entry())) // Import has no local intent.
        try context.save()
        #expect(await writes.reconcile())
        #expect(await writes.reconcile())
        #expect(client.writes.count == 1 && client.deletions.isEmpty)
        #expect(try rows(health).count == 1)
    }

    @Test func sharedBoundaryDeletionDuringUploadRetainsMarkerAndCleansOnce() async throws {
        let (history, health) = try stores()
        let client = Client()
        client.pauseUpload = true
        let writes = SharedHistoryWrites(history: history, health: health, client: client, now: { self.date })
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        let drink = entry()
        _ = try writes.create(drink)
        let task = Task { await writes.reconcile() }
        await client.waitForUpload()
        #expect(try writes.delete(entryIDs: [drink.id]) == .deletedWithPendingRecovery)
        client.resume()
        #expect(await task.value)
        #expect(await writes.reconcile())
        #expect(await writes.reconcile())
        #expect(client.writes.count == 1 && client.deletions.count == 1)
        #expect(try rows(health).isEmpty)
        #expect(try ModelContext(history).fetch(FetchDescriptor<PersistentDrinkEntry>()).first?.deletedAt == date)
    }

    /// Missing history preserves captured eligibility across restart and later arrival.
    @Test func incompleteHistoryWaitsAcrossRestart() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let drink = entry()
        try autoreleasepool {
            let (history, health) = try stores(folder: folder)
            try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
            _ = try SeparatedDrinkSave.save(drink, history: history, health: health, client: Client())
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
        await worker.process()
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
        _ = try SeparatedDrinkSave.save(drink, history: history, health: health, client: client)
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
    @Test(arguments: [false, true])
    func incompleteHistoryDuringUpload(explicitDeletion: Bool) async throws {
        let (history, health) = try stores()
        let drink = entry()
        let client = Client()
        client.pauseUpload = true
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        _ = try SeparatedDrinkSave.save(drink, history: history, health: health, client: client)
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health, historyPolicy: .incompleteReplica)
        let running = Task { await worker.process() }
        await client.waitForUpload()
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

    /// Models imported rows through direct persistence only; never invokes local creation capture.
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
    @Test(arguments: [false, true])
    func importedDeletionDuringUploadRetainsCleanup(failUpload: Bool) async throws {
        let (history, health) = try stores()
        let client = Client()
        client.pauseUpload = true
        client.failUpload = failUpload
        let drink = entry()
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        _ = try SeparatedDrinkSave.save(drink, history: history, health: health, client: client)
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health)
        let running = Task { await worker.process() }
        await client.waitForUpload()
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
    private func removeHistoryOnly(_ history: ModelContainer) throws {
        let context = ModelContext(history)
        for row in try context.fetch(FetchDescriptor<PersistentDrinkEntry>()) { context.delete(row) }
        try context.save()
    }

    /// Startup activates only captured work and stores acknowledgements in the Health container.
    @Test func startupRecoversFrozenEligibility() async throws {
        let (history, health) = try stores()
        let client = Client()
        let drink = entry()
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        let outcome = try SeparatedDrinkSave.save(drink, history: history, health: health, client: client) {
            if case .activateHealth = $0 { throw Failure.injected }
        }
        #expect(outcome == .savedWithPendingHealthActivation)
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
        _ = try SeparatedDrinkSave.save(entry(), history: history, health: health, client: client) {
            if case .activateHealth = $0 { throw Failure.injected }
        }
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
        _ = try SeparatedDrinkSave.save(drink, history: history, health: health, client: client)
        let worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health)
        let running = Task { await worker.process() }
        await client.waitForUpload()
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
        _ = try SeparatedDrinkSave.save(drink, history: history, health: health, client: client)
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

    /// Existing production attachment still uploads and cleans up atomically in its combined store.
    @Test func combinedStoreAttachmentRemainsSupported() async throws {
        let schema = Schema([PersistentDrinkEntry.self, PersistentHealthExport.self, PersistentHealthSyncPreference.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(
            schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let client = Client()
        try HealthExportPersistence.setEnabled(true, in: ModelContext(container))
        try DrinkEntryPersistence.save(entry(), in: ModelContext(container), healthClient: client)
        let worker = HealthExportCoordinator(client: client)
        worker.attach(to: container)
        await worker.process()
        #expect(!worker.persistenceFailed && client.writes.count == 1)
        let context = ModelContext(container)
        let entries = try context.fetch(FetchDescriptor<PersistentDrinkEntry>())
        _ = try DrinkEntryPersistence.delete(entries, in: context, tracksHealthExports: true)
        await worker.process()
        #expect(!worker.persistenceFailed && client.deletions.count == 1)
        #expect(try rows(container).isEmpty)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0)
    }

    /// Releases the first worker/containers before the caller reopens the same fixture files.
    /// - Parameters:
    ///   - folder: Isolated disk directory.
    ///   - client: Recording fake retained across the simulated restart.
    /// - Throws: Setup/save errors.
    private func writeBeforeReopen(folder: URL, client: Client) async throws {
        let (history, health) = try stores(folder: folder)
        try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
        _ = try SeparatedDrinkSave.save(entry(), history: history, health: health, client: client)
        var commits = 0
        let worker = HealthExportCoordinator(client: client, beforeSave: {
            commits += 1
            if commits == 2 { throw Failure.injected }
        })
        worker.attach(history: history, health: health)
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
    private func rows(_ container: ModelContainer) throws -> [PersistentHealthExport] {
        try ModelContext(container).fetch(FetchDescriptor<PersistentHealthExport>())
    }

    /// Records fake I/O and optionally suspends one upload; never touches HealthKit storage.
    @MainActor private final class Client: HealthExportClient {
        var writes: [HealthSampleSpecification] = []
        var deletions: [HealthDeletionTarget] = []
        var caffeineAuthorized = false
        var pauseUpload = false
        var failUpload = false
        var deletionFailure: HealthExportFailure?
        var maximumConcurrent = 0
        private var concurrent = 0
        private var continuation: CheckedContinuation<Void, Never>?
        private var observer: CheckedContinuation<Void, Never>?
        func authorization(for type: HealthWriteType) -> HealthWriteAuthorization {
            type == .water || (type == .caffeine && caffeineAuthorized) ? .authorized : .denied
        }
        func requestWriteAuthorization() async throws { Issue.record("Unexpected permission request") }
        func save(_ specification: HealthSampleSpecification) async throws {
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
        func delete(_ target: HealthDeletionTarget) async throws {
            concurrent += 1
            maximumConcurrent = max(maximumConcurrent, concurrent)
            defer { concurrent -= 1 }
            deletions.append(target)
            if let deletionFailure { throw deletionFailure }
        }
        func waitForUpload() async {
            if continuation != nil { return }
            await withCheckedContinuation { observer = $0 }
        }
        func resume() { continuation?.resume(); continuation = nil }
    }
}
