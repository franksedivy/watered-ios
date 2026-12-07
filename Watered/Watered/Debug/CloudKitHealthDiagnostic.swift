#if DEBUG && !os(watchOS)
import Foundation
import SwiftData
import CoreData
import Observation

/// Explicitly opened synthetic receiver. Never constructs an Apple Health client.
@MainActor @Observable
final class CloudKitHealthDiagnostic {
    static var retained: CloudKitHealthDiagnostic?
    let history: ModelContainer
    let health: ModelContainer
    let client: CloudKitFakeHealthClient
    let worker: HealthExportCoordinator
    private(set) var message = "Receiver opened. No fixture delivery verified."
    private(set) var isProcessing = false
    private var rerun = false
    private var tokens: [NSObjectProtocol] = []
    private let center: NotificationCenter

    /// Opens dedicated history, local jobs and fake receipts; no consent prompt or real Health I/O.
    /// - Returns: The process-retained receiver, resuming existing databases after relaunch.
    /// - Throws: Filesystem, receipt decoding or store-opening errors. Never resets storage.
    static func open() throws -> CloudKitHealthDiagnostic {
        if let retained { return retained }
        let folder = try CloudKitHealthFixtures.directory()
        let schema = Schema([PersistentHealthExport.self, PersistentHealthSyncPreference.self])
        let health = try ModelContainer(for: schema, configurations: ModelConfiguration("SyntheticHealthJobs",
            schema: schema, url: folder.appendingPathComponent("fake-health.store"), cloudKitDatabase: .none))
        let client = try CloudKitFakeHealthClient(url: folder.appendingPathComponent("fake-receipts.json"))
        let receiver = CloudKitHealthDiagnostic(history: try CloudKitHealthFixtures.open(), health: health, client: client)
        retained = receiver
        return receiver
    }

    /// Tests provide cloud-disabled temporary stores and a private notification center.
    init(history: ModelContainer, health: ModelContainer, client: CloudKitFakeHealthClient,
         center: NotificationCenter = .default) {
        self.history = history
        self.health = health
        self.client = client
        self.center = center
        worker = HealthExportCoordinator(client: client)
        worker.attach(history: history, health: health, historyPolicy: .incompleteReplica)
    }

    /// Registers process-wide hints once. Every hint triggers validation and fresh persisted reads.
    /// No notification is interpreted as a fixture acknowledgement or deletion.
    func startObserving() {
        guard tokens.isEmpty else { return }
        tokens.append(center.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: nil) { [weak self] _ in
            Task { @MainActor [weak self] in await self?.reconcile() }
        })
        tokens.append(center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil, queue: nil) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event, event.type == .import, event.endDate != nil else { return }
            Task { @MainActor [weak self] in await self?.reconcile() }
        })
        wateredLog("CloudKit fake Health arrival observer active; events are wake hints only.")
    }

    func stopObserving() {
        for token in tokens { center.removeObserver(token) }
        tokens.removeAll()
    }

    /// Seeds synthetic prior local work explicitly, never as a side effect of import.
    /// - Parameter kind: Sixth fixture requires a visible original; seventh must still be absent.
    /// - Throws: Unexpected fixture, existing-work or persistence errors; completed cleanup cannot be reseeded.
    func seed(_ kind: CloudKitHealthFixtures.Kind) throws {
        guard !isProcessing else { throw CloudKitDevelopmentDiagnostic.Failure.busy }
        let state = try CloudKitHealthFixtures.state(kind, in: history)
        guard kind == .deletion ? state == false : state == nil else {
            throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed
        }
        let drink = CloudKitHealthFixtures.drink(kind)
        let context = ModelContext(health)
        let id = drink.id
        guard try context.fetchCount(FetchDescriptor<PersistentHealthExport>(predicate: #Predicate { $0.entryID == id })) == 0,
              client.count(id, deletion: true) == 0, client.count(id, deletion: false) == 0,
              case .sample(let specification) = HealthSampleMapping.resolve(drink, eligibleTypes: [.water])[.water] else {
            throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed
        }
        let job = PersistentHealthExport(entryID: id, type: .water, payload: try JSONEncoder().encode(specification))
        job.status = kind == .deletion ? "succeeded" : "awaitingDrink"
        job.mayHaveWritten = kind == .deletion
        context.insert(job)
        // Consent is synthetic and in this dedicated local database only.
        try HealthExportPersistence.setEnabled(true, in: context)
        try context.save()
        wateredLog("CloudKit fake Health prior work seeded explicitly.")
    }

    /// Coalesces hints, foreground/relaunch checks and manual reconciliation into one serialized pass.
    /// Reads only the isolated stores; failures report no success and leave durable work for retry.
    func reconcile() async {
        if isProcessing { rerun = true; return }
        isProcessing = true
        defer { isProcessing = false }
        repeat {
            rerun = false
            do {
                _ = try CloudKitHealthFixtures.state(.deletion, in: history)
                _ = try CloudKitHealthFixtures.state(.arrival, in: history)
                let allowed = Set([CloudKitHealthFixtures.drink(.deletion).id, CloudKitHealthFixtures.drink(.arrival).id])
                let jobs = try ModelContext(health).fetch(FetchDescriptor<PersistentHealthExport>())
                guard jobs.allSatisfy({ allowed.contains($0.entryID) && $0.typeID == HealthWriteType.water.rawValue }) else {
                    throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed
                }
                await worker.process()
                guard !worker.persistenceFailed else { throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed }
                try refresh()
                wateredLog("CloudKit fake Health reconciliation completed; persisted facts checked.")
            } catch {
                message = "Diagnostic failed validation or persistence. No success confirmed; stores retained."
                wateredLog("CloudKit fake Health reconciliation failed; no reset performed.")
            }
        } while rerun
    }

    /// Read-only inspection does not itself trigger worker processing.
    func refresh() throws {
        let deletion = try CloudKitHealthFixtures.state(.deletion, in: history)
        let arrival = try CloudKitHealthFixtures.state(.arrival, in: history)
        let jobs = try ModelContext(health).fetch(FetchDescriptor<PersistentHealthExport>())
        let sixth = CloudKitHealthFixtures.drink(.deletion).id
        let seventh = CloudKitHealthFixtures.drink(.arrival).id
        let sixthJob = jobs.first { $0.entryID == sixth }?.status ?? "none"
        let seventhJob = jobs.first { $0.entryID == seventh }?.status ?? "none"
        message = "Sixth: \(deletion == nil ? "absent" : deletion! ? "marker present" : "original present"); job \(sixthJob); fake deletes \(client.count(sixth, deletion: true)). Seventh: \(arrival == nil ? "absent" : "present"); job \(seventhJob); fake saves \(client.count(seventh, deletion: false)). Counts persist across relaunch; they do not prove current cloud delivery."
    }
}

/// Durable fake call receipts. This client has no HKHealthStore and cannot access Apple Health.
@MainActor
final class CloudKitFakeHealthClient: HealthExportClient {
    private struct Receipts: Codable { var saves: [String: Int] = [:]; var deletes: [String: Int] = [:] }
    private var receipts: Receipts
    private let url: URL

    init(url: URL) throws {
        self.url = url
        receipts = FileManager.default.fileExists(atPath: url.path)
            ? try JSONDecoder().decode(Receipts.self, from: Data(contentsOf: url)) : Receipts()
    }
    func authorization(for type: HealthWriteType) -> HealthWriteAuthorization { type == .water ? .authorized : .denied }
    func requestWriteAuthorization() async throws { }
    func count(_ id: UUID, deletion: Bool) -> Int {
        (deletion ? receipts.deletes : receipts.saves)[id.uuidString, default: 0]
    }
    func save(_ specification: HealthSampleSpecification) async throws {
        guard specification.entryID == CloudKitHealthFixtures.drink(.arrival).id, specification.type == .water else {
            throw HealthExportFailure.invalidPayload
        }
        try record(specification.entryID, deletion: false)
    }
    func delete(_ target: HealthDeletionTarget) async throws {
        guard target.entryID == CloudKitHealthFixtures.drink(.deletion).id, target.type == .water else {
            throw HealthExportFailure.invalidPayload
        }
        try record(target.entryID, deletion: true)
    }
    private func record(_ id: UUID, deletion: Bool) throws {
        var next = receipts
        if deletion { next.deletes[id.uuidString, default: 0] += 1 }
        else { next.saves[id.uuidString, default: 0] += 1 }
        try JSONEncoder().encode(next).write(to: url, options: .atomic)
        receipts = next
        wateredLog(deletion ? "CloudKit fake Health delete recorded locally." : "CloudKit fake Health save recorded locally.")
    }
}
#endif
