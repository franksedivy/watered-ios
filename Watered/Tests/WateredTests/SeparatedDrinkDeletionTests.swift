import Foundation
import SwiftData
import Testing
@testable import Watered

/// Separate-file deletion/recovery tests; Health samples and user databases are never touched.
@MainActor
struct SeparatedDrinkDeletionTests {
    private enum Failure: Error { case interrupted }

    // MARK: - Interrupted Deletion

    /// Every interrupted durable boundary reopens safely; a failed first commit leaves history visible.
    /// - Parameter checkpoint: The commit to interrupt.
    /// - Throws: Fixture or persistence errors outside the injected failure.
    @Test(arguments: [SeparatedDrinkDeletion.Checkpoint.hideHistory, .prepareCleanup, .purgeHistory])
    func interruptedDeletionRecoversAfterReopening(checkpoint: SeparatedDrinkDeletion.Checkpoint) throws {
        let id = UUID()
        try withDiskStores { (history, health) throws in
            try seed(id: id, history: history, health: health, mayHaveWritten: true)
            if case .hideHistory = checkpoint {
                #expect(throws: Failure.self) {
                    try SeparatedDrinkDeletion.delete(entryIDs: [id], history: history, health: health) {
                        if case .hideHistory = $0 { throw Failure.interrupted }
                    }
                }
                #expect(try drinks(history).first?.deletedAt == nil)
            } else {
                let result = try SeparatedDrinkDeletion.delete(entryIDs: [id], history: history, health: health) {
                    switch (checkpoint, $0) {
                    case (.prepareCleanup, .prepareCleanup), (.purgeHistory, .purgeHistory):
                        throw Failure.interrupted
                    default: break
                    }
                }
                #expect(result == .deletedWithPendingRecovery)
                #expect(try drinks(history).first?.deletedAt != nil)
            }
        } reopened: { (history, health) throws in
            try SeparatedDrinkDeletion.recover(history: history, health: health)
            try SeparatedDrinkDeletion.recover(history: history, health: health)
            let job = try #require(jobs(health).first)
            if case .hideHistory = checkpoint {
                #expect(try drinks(history).count == 1)
                #expect(job.operation == "upload")
            } else {
                #expect(try drinks(history).isEmpty)
                #expect(job.operation == "delete" && job.status == "pending")
                #expect(job.entryID == id)
                #expect(job.payload == Data([1, 2, 3]))
                #expect(job.identity == HealthSampleSpecification.syncIdentifier(entryID: id, type: .water))
            }
        }
    }

    // MARK: - Health Cleanup

    /// Never-started exports disappear, including blocked save intents; no cleanup is manufactured.
    @Test func cancelsNeverStartedExports() throws {
        try withDiskStores { (history, health) throws in
            let id = UUID()
            try seed(id: id, history: history, health: health, mayHaveWritten: false, status: "pending")
            let context = ModelContext(health)
            let staged = PersistentHealthExport(entryID: id, type: .caffeine, payload: nil)
            staged.status = "awaitingDrinkInvalid"
            context.insert(staged)
            try context.save()
            #expect(try SeparatedDrinkDeletion.delete(entryIDs: [id], history: history, health: health) == .deleted)
            #expect(try jobs(health).isEmpty)
            #expect(try drinks(history).isEmpty)
        } reopened: { (history, health) throws in
            try SeparatedDrinkDeletion.recover(history: history, health: health)
            #expect(try jobs(health).isEmpty)
        }
    }

    /// An interrupted upload retains cleanup after its history disappears; retries are not reset.
    /// - Parameter retryStatus: An already established cleanup state to preserve.
    @Test(arguments: ["pending", "authorizationBlocked", "inFlight"])
    func orphanedPossibleWritePreservesCleanupRetryAndAcknowledgement(retryStatus: String) throws {
        let id = UUID()
        try withDiskStores { (history, health) throws in
            try seed(id: id, history: history, health: health, mayHaveWritten: true, status: "inFlight")
            // Simulate removal by another history caller before local recovery runs.
            let context = ModelContext(history)
            for row in try context.fetch(FetchDescriptor<PersistentDrinkEntry>()) { context.delete(row) }
            try context.save()
        } reopened: { (history, health) throws in
            try SeparatedDrinkDeletion.recover(history: history, health: health)
            let context = ModelContext(health)
            let job = try #require(context.fetch(FetchDescriptor<PersistentHealthExport>()).first)
            #expect(job.operation == "delete" && job.status == "pending")
            job.status = retryStatus
            job.attemptCount = 4
            job.failureCategory = "temporary"
            job.nextAttemptAt = Date(timeIntervalSince1970: 9000)
            try context.save()
            _ = try SeparatedDrinkDeletion.delete(entryIDs: [id], history: history, health: health)
            let retry = try #require(jobs(health).first)
            #expect(retry.status == retryStatus)
            #expect(retry.attemptCount == 4)
            #expect(retry.failureCategory == "temporary")
            #expect(retry.nextAttemptAt == Date(timeIntervalSince1970: 9000))
            job.status = "succeeded"
            try context.save()
            try SeparatedDrinkDeletion.recover(history: history, health: health)
            try SeparatedDrinkDeletion.recover(history: history, health: health)
            #expect(try jobs(health).isEmpty)
        }
    }

    /// Recovery must not alter a visible drink's export state or prepare cleanup for it.
    @Test func visibleDrinksRemainUntouched() throws {
        try withDiskStores { (history, health) throws in
            try seed(id: UUID(), history: history, health: health, mayHaveWritten: true)
            try SeparatedDrinkDeletion.recover(history: history, health: health)
            #expect(try jobs(health).first?.operation == "upload")
            #expect(try drinks(history).count == 1)
        } reopened: { _, _ in }
    }

    // MARK: - Purge Recovery

    /// Mixed jobs retain only possible writes; a history purge failure cannot lose local cleanup.
    @Test func cleanupCommitSurvivesRepeatedPurgeFailure() throws {
        try withDiskStores { (history, health) throws in
            let id = UUID()
            try seed(id: id, history: history, health: health, mayHaveWritten: true)
            let context = ModelContext(health)
            context.insert(PersistentHealthExport(entryID: id, type: .caffeine, payload: nil))
            try context.save()
            let result = try SeparatedDrinkDeletion.delete(entryIDs: [id], history: history, health: health) {
                if case .purgeHistory = $0 { throw Failure.interrupted }
            }
            #expect(result == .deletedWithPendingRecovery)
            #expect(try jobs(health).count == 1)
            #expect(try jobs(health).first?.operation == "delete")
            #expect(throws: Failure.self) {
                try SeparatedDrinkDeletion.recover(history: history, health: health) {
                    if case .purgeHistory = $0 { throw Failure.interrupted }
                }
            }
        } reopened: { (history, health) throws in
            try SeparatedDrinkDeletion.recover(history: history, health: health)
            #expect(try drinks(history).isEmpty)
            #expect(try jobs(health).count == 1)
        }
    }

    // MARK: - Store Helpers

    /// Seeds one synthetic drink and frozen export row in separate stores.
    /// - Parameters:
    ///   - id: Stable fixture identity.
    ///   - history: Synthetic history store.
    ///   - health: Synthetic local export store.
    ///   - mayHaveWritten: Whether the job needs conservative cleanup.
    ///   - status: The persisted upload state.
    /// - Throws: Store save errors.
    private func seed(id: UUID, history: ModelContainer, health: ModelContainer,
                      mayHaveWritten: Bool, status: String = "succeeded") throws {
        let entry = DrinkEntry(id: id, amount: .init(value: 200, unit: .milliliters),
            date: Date(timeIntervalSince1970: 1000),
            catalogueSnapshot: .init(drinkID: "synthetic", drinkName: "Synthetic", caffeineVariant: .regular,
                shotCount: nil, hydrationContribution: 170, caffeineAmount: 40,
                catalogueVersion: "original", calculationVersion: "original", catalogueSchemaVersion: 6))
        let shared = ModelContext(history)
        shared.insert(PersistentDrinkEntry(drinkEntry: entry))
        try shared.save()
        let local = ModelContext(health)
        let job = PersistentHealthExport(entryID: id, type: .water, payload: Data([1, 2, 3]))
        job.mayHaveWritten = mayHaveWritten
        job.status = status
        local.insert(job)
        try local.save()
    }

    /// Returns committed history rows; propagates fetch errors.
    ///
    /// - Parameter container: History store, including any rows retained for cleanup.
    private func drinks(_ container: ModelContainer) throws -> [PersistentDrinkEntry] {
        try ModelContext(container).fetch(FetchDescriptor<PersistentDrinkEntry>())
    }

    /// Returns committed local jobs; propagates fetch errors.
    ///
    /// - Parameter container: Device-local Health store reopened after the deletion attempt.
    private func jobs(_ container: ModelContainer) throws -> [PersistentHealthExport] {
        try ModelContext(container).fetch(FetchDescriptor<PersistentHealthExport>())
    }

    /// Releases containers before reopening, cleaning up only this fixture's directory afterward.
    /// - Parameters:
    ///   - operation: Initial scenario using the separate disk stores.
    ///   - reopened: Recovery checks after reopening the same files.
    /// - Throws: Fixture setup or scenario errors.
    private func withDiskStores(_ operation: (ModelContainer, ModelContainer) throws -> Void,
                                reopened: (ModelContainer, ModelContainer) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try open(folder: folder, operation: operation)
        try open(folder: folder, operation: reopened)
    }

    /// Opens two cloud-disabled fixture files for the duration of an operation.
    /// - Parameters:
    ///   - folder: Isolated fixture directory.
    ///   - operation: Scenario to run against freshly opened containers.
    /// - Throws: Container setup or scenario errors.
    private func open(folder: URL, operation: (ModelContainer, ModelContainer) throws -> Void) throws {
        let history = try ModelContainer(for: PersistentDrinkEntry.self,
            configurations: ModelConfiguration(url: folder.appendingPathComponent("history.store"), cloudKitDatabase: .none))
        let schema = Schema([PersistentHealthExport.self, PersistentHealthSyncPreference.self])
        let health = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema,
            url: folder.appendingPathComponent("health.store"), cloudKitDatabase: .none))
        try operation(history, health)
    }
}
