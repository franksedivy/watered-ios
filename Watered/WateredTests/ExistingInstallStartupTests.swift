#if DEBUG
import Foundation
import SwiftData
import Testing
@testable import Watered

@MainActor
struct ExistingInstallStartupTests {
    @Test func startupInterruptsOnceAndRelaunchRetainsHistoryAndRetry() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(throws: AppStores.RehearsalInterruption.afterCommit) {
            try AppStores.openExistingInstallRehearsal(in: directory, cloud: .none, interruptAfterCommit: true)
        }
        let originalDirectory = directory.appendingPathComponent("original")
        #expect(FileManager.default.fileExists(atPath: originalDirectory.appendingPathComponent("history.store").path))
        let schema = Schema(SharedHistorySchema.models)
        let committedIDs = try autoreleasepool {
            let committed = try ModelContainer(for: schema, configurations: ModelConfiguration(
                "SyntheticExistingInstallReplica", schema: schema,
                url: directory.appendingPathComponent("replica.store"), cloudKitDatabase: .none))
            return try ModelContext(committed).fetch(FetchDescriptor<PersistentDrinkEntry>()).map(\.id)
        }
        #expect(committedIDs.count == 2 && Set(committedIDs).count == 2)
        let receipt = directory.appendingPathComponent("migration-completed")
        #expect(!FileManager.default.fileExists(atPath: receipt.path))
        let original = try AppStores.open(legacyURL: directory.appendingPathComponent("unused-legacy.store"),
                                          directory: originalDirectory)
        let before = try #require(ModelContext(original.health).fetch(FetchDescriptor<PersistentHealthExport>()).first)
        let retryID = before.identity
        let payload = before.payload
        let due = before.nextAttemptAt
        #expect(due != nil && payload != nil)

        let relaunched = try AppStores.openExistingInstallRehearsal(in: directory, cloud: .none,
                                                                   interruptAfterCommit: true)
        let client = DebugHealthUITestClient(scenario: "sharedHistory")
        let writes = SharedHistoryWrites(history: relaunched.history, health: relaunched.health, client: client)
        let visible = try writes.visibleDrinks()
        #expect(Set(visible.map(\.id)) == Set(committedIDs))
        #expect(visible.count == 2)
        #expect(await writes.reconcile())
        let jobs = try ModelContext(relaunched.health).fetch(FetchDescriptor<PersistentHealthExport>())
        let retained = try #require(jobs.first)
        #expect(retained.identity == retryID && retained.payload == payload && retained.nextAttemptAt == due)
        #expect(retained.status == "pending" && retained.attemptCount == 3 && retained.mayHaveWritten)
        #expect(jobs.count == 1)

        let prior = try #require(visible.first)
        let fresh = DrinkEntry(amount: prior.amount, date: prior.date, catalogueSnapshot: prior.catalogueSnapshot)
        _ = try writes.create(fresh)
        #expect(try writes.visibleDrinks().contains { $0.id == fresh.id })
        let sourceIDs = try ModelContext(original.history).fetch(FetchDescriptor<PersistentDrinkEntry>()).map(\.id)
        #expect(Set(sourceIDs) == Set(committedIDs))
        #expect(FileManager.default.fileExists(atPath: receipt.path))
    }

    @Test func markedSenderPrecedesStartupAndLateImportPreservesLoggingAndRetry() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let overlapID = try autoreleasepool {
            let sender = try AppStores.openExistingInstallRehearsal(in: directory, cloud: .none,
                interruptAfterCommit: false, delayedImport: .prepare)
            #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("replica.store").path))
            return try #require(sender.preparedStartupOverlapID)
        }
        let schema = Schema(SharedHistorySchema.models)
        let sender = try ModelContainer(for: schema, configurations: ModelConfiguration(
            SyntheticMigrationSender.configurationName, schema: schema,
            url: directory.appendingPathComponent("marked-sender/history.store"), cloudKitDatabase: .none))
        let senderContext = ModelContext(sender)
        let marker = try #require(senderContext.fetch(FetchDescriptor<PersistentDrinkEntry>()).first)
        #expect(marker.id == overlapID && marker.deletedAt != nil)

        let receiver = try AppStores.openExistingInstallRehearsal(in: directory, cloud: .none,
            interruptAfterCommit: false, delayedImport: .receive)
        let client = DebugHealthUITestClient(scenario: "sharedHistory")
        let writes = SharedHistoryWrites(history: receiver.history, health: receiver.health, client: client)
        let before = try writes.visibleDrinks()
        let localOnly = try #require(before.first { $0.amount.value == 647 })
        #expect(before.count == 2 && before.contains { $0.id == overlapID })
        let initialJob = try #require(ModelContext(receiver.health).fetch(FetchDescriptor<PersistentHealthExport>()).first)
        #expect(initialJob.entryID == localOnly.id && initialJob.attemptCount == 3)
        let payload = initialJob.payload
        let deadline = initialJob.nextAttemptAt

        let fresh = DrinkEntry(amount: localOnly.amount, date: .now, catalogueSnapshot: localOnly.catalogueSnapshot)
        _ = try writes.create(fresh)
        #expect(try writes.visibleDrinks().count == 3)
        let incoming = ModelContext(receiver.history)
        incoming.insert(PersistentDrinkEntry(copying: marker))
        try incoming.save()
        #expect(await writes.reconcile())
        #expect(Set(try writes.visibleDrinks().map(\.id)) == Set([localOnly.id, fresh.id]))
        let relaunched = try AppStores.openExistingInstallRehearsal(in: directory, cloud: .none,
            interruptAfterCommit: false, delayedImport: .receive)
        let after = SharedHistoryWrites(history: relaunched.history, health: relaunched.health, client: client)
        #expect(try after.visibleDrinks().count == 2)
        #expect(Set(try after.visibleDrinks().map(\.id)) == Set([localOnly.id, fresh.id]))
        let jobs = try ModelContext(relaunched.health).fetch(FetchDescriptor<PersistentHealthExport>())
        let retained = try #require(jobs.first { $0.entryID == localOnly.id })
        #expect(retained.status == "pending" && retained.attemptCount == 3)
        #expect(retained.payload == payload && retained.nextAttemptAt == deadline)
        #expect(jobs.count == 2 && jobs.contains { $0.entryID == fresh.id && $0.status == "succeeded" })
        #expect(!jobs.contains { $0.entryID == overlapID })
    }

    @Test func interruptionRequiresExplicitRehearsalMode() {
        let interruption = "-debugInterruptExistingInstallMigration"
        #expect(!AppLaunchConfiguration(arguments: [interruption]).interruptsExistingInstallMigration)
        let config = AppLaunchConfiguration(arguments: ["-debugExistingInstallMigrationCheck", interruption])
        #expect(config.usesExistingInstallMigrationCheck && config.interruptsExistingInstallMigration)
        #expect(config.usesCloudHistoryCheck && !config.usesInMemoryStorage)
        #expect(config.healthTestScenario == "sharedHistory")
    }
}
#endif
