#if DEBUG
import Foundation
import SwiftData
import Testing
@testable import Watered

@MainActor
struct CloudKitDevelopmentDiagnosticTests {
    private enum Injected: Error { case save }

    @Test func restorationReceiverNeverReplacesExistingStorage() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(throws: CloudKitDevelopmentDiagnostic.Failure.self) {
            try CloudKitDevelopmentDiagnostic.reserveRestorationURL(in: root, create: false)
        }
        let url = try CloudKitDevelopmentDiagnostic.reserveRestorationURL(in: root, create: true)
        try Data("preserve".utf8).write(to: url)
        #expect(throws: CloudKitDevelopmentDiagnostic.Failure.self) {
            try CloudKitDevelopmentDiagnostic.reserveRestorationURL(in: root, create: true)
        }
        #expect(try CloudKitDevelopmentDiagnostic.reserveRestorationURL(in: root, create: false) == url)
        #expect(try Data(contentsOf: url) == Data("preserve".utf8))
    }

    /// Local insertion ordering exercises the verifier, not CloudKit import or delivery.
    @Test func restorationVerifierPreservesIndependentIdenticalDrinkAcrossReopen() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("receiver.store")
        try autoreleasepool {
            let receiver = try localContainer(url: url)
            #expect(try CloudKitDevelopmentDiagnostic.saveRestorationLocalDrink(in: receiver))
            #expect(try !CloudKitDevelopmentDiagnostic.verifyRestoration(in: receiver))
            // Simulate availability in a separate context; this is deliberately not an import engine.
            let context = ModelContext(receiver)
            for fixture in [CloudKitDevelopmentDiagnostic.Fixture.first, .offline] {
                context.insert(PersistentDrinkEntry(drinkEntry: CloudKitDevelopmentDiagnostic.syntheticDrink(for: fixture)))
            }
            try context.save()
            #expect(try CloudKitDevelopmentDiagnostic.verifyRestoration(in: receiver))
            #expect(try !CloudKitDevelopmentDiagnostic.saveRestorationLocalDrink(in: receiver))
        }
        let receiver = try localContainer(url: url)
        #expect(try CloudKitDevelopmentDiagnostic.verifyRestoration(in: receiver))
        #expect(try ModelContext(receiver).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 3)
        let context = ModelContext(receiver)
        context.insert(PersistentDrinkEntry(drinkEntry: CloudKitDevelopmentDiagnostic.syntheticDrink(for: .restorationLocal)))
        try context.save()
        #expect(throws: CloudKitDevelopmentDiagnostic.Failure.self) {
            try CloudKitDevelopmentDiagnostic.verifyRestoration(in: receiver)
        }
    }

    @Test func alreadyRestoredFixtureDoesNotClaimPendingImport() throws {
        let receiver = try localContainer()
        _ = try CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: receiver)
        #expect(try !CloudKitDevelopmentDiagnostic.saveRestorationLocalDrink(in: receiver))
        #expect(try CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: receiver, fixture: .restorationLocal))
    }

    @Test func offlineFixtureFailureRetryAndReopenPreserveFirst() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("synthetic.store")
        try autoreleasepool {
            let container = try localContainer(url: url)
            #expect(try CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: container))
            #expect(try !CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: container, fixture: .offline))
            #expect(throws: Injected.self) {
                try CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: container, fixture: .offline) {
                    throw Injected.save
                }
            }
            #expect(try CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: container))
            #expect(try !CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: container, fixture: .offline))
            #expect(try CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: container, fixture: .offline))
        }
        let reopened = try localContainer(url: url)
        for fixture in [CloudKitDevelopmentDiagnostic.Fixture.first, .offline] {
            #expect(try CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: reopened, fixture: fixture))
            #expect(try !CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: reopened, fixture: fixture))
        }
        #expect(try ModelContext(reopened).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 2)
    }

    @Test func offlineVerificationDoesNotMistakeFirstFixtureForReceipt() throws {
        let container = try localContainer()
        _ = try CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: container, fixture: .offline)
        #expect(try !CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: container))
        #expect(try CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: container, fixture: .offline))
        let context = ModelContext(container)
        let row = try #require(context.fetch(FetchDescriptor<PersistentDrinkEntry>()).first)
        row.hydrationContribution = 0
        try context.save()
        #expect(throws: CloudKitDevelopmentDiagnostic.Failure.self) {
            try CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: container, fixture: .offline)
        }
    }

    @Test func saveReopenAndRepeatedSave() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("synthetic.store")
        try autoreleasepool {
            let container = try localContainer(url: url)
            #expect(try !CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: container))
            #expect(try CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: container))
        }
        let reopened = try localContainer(url: url)
        #expect(try CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: reopened))
        #expect(try !CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: reopened))
        #expect(try ModelContext(reopened).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 1)
    }

    @Test func failedSaveRollsBackAndCanRetry() throws {
        let container = try localContainer()
        #expect(throws: Injected.self) {
            try CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: container) { throw Injected.save }
        }
        #expect(try !CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: container))
        #expect(try CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: container))
        #expect(try CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: container))
    }

    @Test(arguments: ["amount", "logged", "created", "updated", "unknown", "zero", "negative", "snapshot", "deleted", "duplicate"])
    func rejectsChangedOrDuplicateFixture(change: String) throws {
        let container = try localContainer()
        _ = try CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: container)
        let context = ModelContext(container)
        let row = try #require(context.fetch(FetchDescriptor<PersistentDrinkEntry>()).first)
        switch change {
        case "amount": row.volumeValue = 251
        case "logged": row.loggedAt.addTimeInterval(1)
        case "created": row.createdAt.addTimeInterval(1)
        case "updated": row.updatedAt.addTimeInterval(1)
        case "unknown": row.caffeineAmount = 0
        case "zero": row.waterAmount = nil
        case "negative": row.hydrationContribution = 0
        case "snapshot": row.catalogueVersion = "changed"
        case "deleted": row.deletedAt = Date()
        default: context.insert(PersistentDrinkEntry(drinkEntry: CloudKitDevelopmentDiagnostic.syntheticDrink))
        }
        try context.save()
        #expect(throws: CloudKitDevelopmentDiagnostic.Failure.self) {
            try CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: container)
        }
        #expect(throws: CloudKitDevelopmentDiagnostic.Failure.self) {
            try CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: container)
        }
    }

    /// Opens only test-owned local storage; these tests never invoke the cloud-opening action.
    private func localContainer(url: URL? = nil) throws -> ModelContainer {
        let schema = Schema(SharedHistorySchema.models)
        let configuration = url.map { ModelConfiguration(schema: schema, url: $0, cloudKitDatabase: .none) }
            ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true,
                groupContainer: .none, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }
}

/// No CloudKit I/O: controlled background operations exercise the real queue and exclusion state.
@MainActor
@Suite(.serialized)
struct CloudKitSchemaInitializationTests {
    private enum Injected: Error { case initialization, timedOut }

    @Test func backgroundWorkKeepsMainActorResponsiveAndBlocksOpeningUntilFinished() async throws {
        let state = CloudKitSchemaInitializationState()
        let started = AsyncStream<Bool>.makeStream()
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        let task = Task { @MainActor in
            try await state.initialize {
                started.continuation.yield(Thread.isMainThread)
                started.continuation.finish()
                guard release.wait(timeout: .now() + 5) == .success else { throw Injected.timedOut }
            }
        }
        var iterator = started.stream.makeAsyncIterator()
        #expect(await iterator.next() == false)
        // These main-actor assertions execute while the background operation is still blocked.
        #expect(state.isInitializing)
        #expect(throws: CloudKitDevelopmentDiagnostic.Failure.self) { try state.beginOpening() }
        do {
            try await state.initialize { throw Injected.initialization }
            Issue.record("A second initializer must not start while the first is active.")
        } catch CloudKitDevelopmentDiagnostic.Failure.busy { }
        #expect(!state.requiresRestart)
        task.cancel()
        await Task.yield()
        #expect(state.isInitializing)
        #expect(throws: CloudKitDevelopmentDiagnostic.Failure.self) { try state.beginOpening() }
        release.signal()
        try await task.value
        #expect(!state.isInitializing)
        try state.beginOpening()
        #expect(state.storeOpeningAttempted)
        do {
            try await state.initialize { throw Injected.initialization }
            Issue.record("Initialization must remain blocked after SwiftData opening.")
        } catch CloudKitDevelopmentDiagnostic.Failure.restartRequired { }
    }

    @Test func backgroundFailureClearsBusyButRequiresRestart() async throws {
        let state = CloudKitSchemaInitializationState()
        do {
            try await state.initialize { throw Injected.initialization }
            Issue.record("The operation's failure must propagate.")
        } catch Injected.initialization { }
        #expect(!state.isInitializing)
        #expect(state.requiresRestart)
        #expect(throws: CloudKitDevelopmentDiagnostic.Failure.self) { try state.beginOpening() }
        do {
            try await state.initialize { }
            Issue.record("An initialization failure requires a restart before retrying.")
        } catch CloudKitDevelopmentDiagnostic.Failure.restartRequired { }
    }

    @Test func cancellationBeforeStartingDoesNotBeginWork() async throws {
        let state = CloudKitSchemaInitializationState()
        let task = Task { @MainActor in
            try await state.initialize { throw Injected.initialization }
        }
        task.cancel()
        do {
            try await task.value
            Issue.record("Cancellation before starting must be observed.")
        } catch is CancellationError { }
        #expect(!state.isInitializing)
        #expect(!state.requiresRestart)
        try state.beginOpening()
    }
}
#endif
