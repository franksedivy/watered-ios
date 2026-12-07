#if DEBUG
import Foundation
import SwiftData
import CoreData
import Testing
@testable import Watered

@MainActor
struct CloudKitHealthDiagnosticTests {
    @Test func markerCleanupAndReceiptsSurviveReopen() async throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let sixth = CloudKitHealthFixtures.drink(.deletion).id
        do {
            let receiver = try make(folder)
            for fixture in CloudKitDevelopmentDiagnostic.Fixture.allCases {
                _ = try CloudKitDevelopmentDiagnostic.saveSyntheticDrink(in: receiver.history, fixture: fixture)
            }
            try CloudKitHealthFixtures.create(.deletion, in: receiver.history)
            try receiver.seed(.deletion)
            await receiver.reconcile()
            #expect(receiver.client.count(sixth, deletion: true) == 0)
            try CloudKitHealthFixtures.markDeleted(in: receiver.history)
            await receiver.reconcile()
            await receiver.reconcile()
            #expect(receiver.client.count(sixth, deletion: true) == 1)
            #expect(try jobs(receiver).isEmpty)
            #expect(try CloudKitHealthFixtures.state(.deletion, in: receiver.history) == true)
            for fixture in CloudKitDevelopmentDiagnostic.Fixture.allCases {
                #expect(try CloudKitDevelopmentDiagnostic.verifyReceivedDrink(in: receiver.history, fixture: fixture))
            }
            #expect(throws: (any Error).self) { try receiver.seed(.deletion) }
            #expect(throws: (any Error).self) { try CloudKitHealthFixtures.create(.deletion, in: receiver.history) }
        }
        let reopened = try make(folder)
        await reopened.reconcile()
        #expect(reopened.client.count(sixth, deletion: true) == 1)
        #expect(try jobs(reopened).isEmpty)
    }

    @Test func arrivalNotificationWakesOnlyPreviouslySeededWork() async throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let center = NotificationCenter()
        let receiver = try make(folder, center: center)
        let seventh = CloudKitHealthFixtures.drink(.arrival).id
        try receiver.seed(.arrival)
        receiver.startObserving()
        receiver.startObserving()
        defer { receiver.stopObserving() }
        // A hint before arrival is never interpreted as delivery or deletion.
        center.post(name: .NSPersistentStoreRemoteChange, object: nil)
        await receiver.reconcile()
        #expect(receiver.client.count(seventh, deletion: false) == 0)
        #expect(try jobs(receiver).first?.status == "awaitingDrink")
        try CloudKitHealthFixtures.create(.arrival, in: receiver.history)
        center.post(name: .NSPersistentStoreRemoteChange, object: nil)
        for _ in 0..<100 {
            if receiver.client.count(seventh, deletion: false) == 1 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(receiver.client.count(seventh, deletion: false) == 1)
        await receiver.reconcile()
        #expect(try jobs(receiver).first?.status == "succeeded")
        #expect(receiver.client.count(seventh, deletion: false) == 1)
    }

    @Test func unseededImportsNeverCreateJobs() async throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let receiver = try make(folder)
        try CloudKitHealthFixtures.create(.deletion, in: receiver.history)
        try CloudKitHealthFixtures.create(.arrival, in: receiver.history)
        await receiver.reconcile()
        try CloudKitHealthFixtures.markDeleted(in: receiver.history)
        await receiver.reconcile()
        #expect(try jobs(receiver).isEmpty)
        #expect(receiver.client.count(CloudKitHealthFixtures.drink(.deletion).id, deletion: true) == 0)
        #expect(receiver.client.count(CloudKitHealthFixtures.drink(.arrival).id, deletion: false) == 0)
        #expect(throws: (any Error).self) { try receiver.seed(.arrival) }
    }

    @Test func missedNotificationReconcilesAfterRestart() async throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            let receiver = try make(folder)
            try receiver.seed(.arrival)
            await receiver.reconcile()
            try CloudKitHealthFixtures.create(.arrival, in: receiver.history)
        }
        let receiver = try make(folder)
        await receiver.reconcile()
        let id = CloudKitHealthFixtures.drink(.arrival).id
        #expect(receiver.client.count(id, deletion: false) == 1)
        #expect(try jobs(receiver).first?.status == "succeeded")
    }

    @Test func unexpectedMarkerFailsClosed() async throws {
        let folder = try directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let receiver = try make(folder)
        try CloudKitHealthFixtures.create(.deletion, in: receiver.history)
        try receiver.seed(.deletion)
        let context = ModelContext(receiver.history)
        let row = try #require(context.fetch(FetchDescriptor<PersistentDrinkEntry>()).first)
        row.deletedAt = Date(timeIntervalSince1970: 42)
        try context.save()
        await receiver.reconcile()
        #expect(receiver.message.contains("failed"))
        #expect(receiver.client.count(row.id, deletion: true) == 0)
        #expect(try jobs(receiver).first?.status == "succeeded")
    }

    private func directory() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func make(_ folder: URL, center: NotificationCenter = NotificationCenter()) throws -> CloudKitHealthDiagnostic {
        let shared = Schema(SharedHistorySchema.models)
        let local = Schema([PersistentHealthExport.self, PersistentHealthSyncPreference.self])
        return CloudKitHealthDiagnostic(history: try ModelContainer(for: shared,
            configurations: ModelConfiguration(schema: shared, url: folder.appendingPathComponent("history.store"), cloudKitDatabase: .none)),
            health: try ModelContainer(for: local,
                configurations: ModelConfiguration(schema: local, url: folder.appendingPathComponent("health.store"), cloudKitDatabase: .none)),
            client: try CloudKitFakeHealthClient(url: folder.appendingPathComponent("receipts.json")), center: center)
    }

    private func jobs(_ receiver: CloudKitHealthDiagnostic) throws -> [PersistentHealthExport] {
        try ModelContext(receiver.health).fetch(FetchDescriptor<PersistentHealthExport>())
    }
}
#endif
