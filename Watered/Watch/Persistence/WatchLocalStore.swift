import Foundation
import Observation
import SwiftData

/// Watch history writes commit locally without Health work or waiting for cloud delivery.
@MainActor
final class WatchLocalStore {
    let container: ModelContainer
    enum StoreError: Error { case incompatibleSchema, duplicateEntry }

    /// Preserves the existing cloud configuration when saving offline.
    ///
    /// - Parameter container: The replica already opened by the Watch app, also used to read Today.
    init(container: ModelContainer) {
        self.container = container
    }

    /// Opens a local store without resetting existing data on failure.
    /// - Parameters:
    ///   - url: Explicit synthetic store URL for tests; nil selects the Watch sandbox store.
    ///   - inMemory: Isolates previews/tests from persistent files.
    /// - Throws: Schema compatibility or SwiftData opening errors.
    init(url: URL? = nil, inMemory: Bool = false) throws {
        guard SharedHistorySchema.hasCompatibleDefaults() else {
            wateredLog("Watch local schema validation failed.")
            throw StoreError.incompatibleSchema
        }
        let schema = Schema(SharedHistorySchema.models)
        let configuration: ModelConfiguration
        if let url, !inMemory {
            configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration("WatchHistory", schema: schema,
                isStoredInMemoryOnly: inMemory, groupContainer: .none, cloudKitDatabase: .none)
        }
        do {
            container = try ModelContainer(for: schema, configurations: configuration)
        } catch {
            wateredLog("Watch local store opening failed; no data reset.")
            throw error
        }
    }

    /// Saves captured facts using a fresh context in the supplied history store.
    /// - Parameters:
    ///   - entry: Fully resolved drink with its original identity and snapshot.
    ///   - beforeSave: Test interruption hook after insertion, before the durable commit.
    /// - Throws: Duplicate identity, fetch, save or injected errors. Failed inserts roll back.
    /// - Important: Callers may report success only after this method returns. No Health export occurs.
    func save(_ entry: DrinkEntry, beforeSave: () throws -> Void = {}) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        do {
            try DrinkEntryPersistence.save(entry, in: context, beforeSave: beforeSave)
        } catch DrinkEntryPersistence.SaveError.duplicateEntry {
            throw StoreError.duplicateEntry
        } catch {
            wateredLog("Watch | Add Drink | insertion rolled back")
            throw error
        }
    }
}

// MARK: - Watch Health Storage

/// Owns one worker for the Watch replica. Health storage failure leaves Today usable.
@MainActor @Observable
final class WatchHealthSession {
    private(set) var writes: SharedHistoryWrites?
    private var openingFailed = false
    private var active = false
    private let open: () throws -> ModelContainer
    let client: any HealthExportClient
    let authorization: HealthAuthorizationController
    private var localHealth: ModelContainer?

    var failed: Bool {
        openingFailed || writes?.refreshFailed == true || writes?.worker.persistenceFailed == true
    }

    convenience init() {
        #if targetEnvironment(simulator)
        self.init(client: FakeHealthKitClient(), open: { try Self.makeStore(inMemory: true) })
        #else
        self.init(client: AppleHealthKitClient(), open: { try Self.makeStore() })
        #endif
    }

    init(client: any HealthExportClient, open: @escaping () throws -> ModelContainer) {
        self.client = client
        authorization = HealthAuthorizationController(client: client)
        self.open = open
    }

    /// Keep the queue paired with its history environment and outside the app group.
    static func makeStore(inMemory: Bool = false) throws -> ModelContainer {
        #if DEBUG
        let name = "WatchDevelopmentHealth"
        #else
        let name = "WatchProductionHealth"
        #endif
        let schema = Schema(StorageModelOwnership.deviceLocalModels)
        let configuration = ModelConfiguration(name, schema: schema, isStoredInMemoryOnly: inMemory,
            groupContainer: .none, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    func setActive(_ active: Bool, history: ModelContainer) {
        self.active = active
        if active {
            authorization.refreshAuthorization()
            retry(history: history)
        } else {
            writes?.setActive(false)
        }
    }

    /// Reopen only on an opening failure. Reuse an attached worker even during an outstanding request.
    func retry(history: ModelContainer) {
        guard active else { return }
        if writes == nil {
            do {
                let local = try open()
                writes = SharedHistoryWrites(history: history, health: local, client: client)
                localHealth = local
                openingFailed = false
            } catch {
                openingFailed = true
                wateredLog("Watch | Health | storage unavailable, existing data retained")
                return
            }
        }
        writes?.setActive(true)
    }

    // MARK: - Quick Log and Health Controls

    /// A failed store open permits history-only logging. Never replay that entry on recovery
    /// or attempt a second insert after an error from the shared transaction.
    func save(_ entry: DrinkEntry, history: ModelContainer) throws {
        if let writes {
            try writes.create(entry)
        } else {
            try WatchLocalStore(container: history).save(entry)
        }
    }

    /// Read only the Watch queue, independent of the history environment in SwiftUI.
    func refreshIssues(_ issues: HealthIssueRecords) throws {
        guard let localHealth else { throw HealthExportCoordinator.PersistenceError.notAttached }
        try issues.refresh(in: ModelContext(localHealth), owner: client.queueOwner)
    }

    func dismiss(_ item: HealthIssueRecords.Item, from issues: HealthIssueRecords) throws {
        guard let localHealth else { throw HealthExportCoordinator.PersistenceError.notAttached }
        try issues.dismiss([item], in: localHealth)
    }

    /// Today already observes completed imports. Inactive changes are read on next activation.
    func historyChanged(_ trigger: HistoryDiagnostics.Trigger) {
        guard active else { return }
        writes?.historyChanged(trigger)
    }
}
