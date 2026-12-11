import Foundation
import Observation
import SwiftData

/// Owns separate local history and Health stores. Neither configuration enables CloudKit.
@MainActor @Observable
final class AppStores {
    let history: ModelContainer
    let health: ModelContainer

    enum CopyCheckpoint { case historySaved, healthSaved, beforePublish }
    enum OpenError: Error { case incompleteStores, countMismatch }

    let isSyntheticMigration: Bool

    private init(history: ModelContainer, health: ModelContainer, isSyntheticMigration: Bool = false) {
        self.history = history
        self.health = health
        self.isSyntheticMigration = isSyntheticMigration
    }

    /// Reuses the existing device-local Health store and merges history before app startup.
    /// - Parameters:
    ///   - local: Existing split stores, with writers and Health worker stopped.
    ///   - replica: Reconciled history for the selected account.
    ///   - checkpoint: Optional interruption hook around the history commit.
    /// - Returns: The selected history and the original Health container.
    /// - Throws: History reconciliation errors. No Health jobs or consent are changed.
    static func migrateExistingInstall(local: AppStores, to replica: ModelContainer,
                                       checkpoint: (HistoryMigration.Checkpoint) throws -> Void = { _ in }) throws -> AppStores {
        try HistoryMigration.mergeExistingInstall(from: local.history, into: replica, checkpoint: checkpoint)
        return AppStores(history: replica, health: local.health)
    }

    #if DEBUG
    enum RehearsalInterruption: Error { case afterCommit }
    enum DelayedImportPhase { case prepare, receive }
    private(set) var preparedStartupOverlapID: UUID?
    @ObservationIgnored private var startupOverlapSender: ModelContainer?

    /// Runs the populated Debug startup rehearsal before the app creates a Health worker.
    /// - Parameters:
    ///   - directory: Dedicated fixture root. Never pass an actual app store directory.
    ///   - cloud: Development private history configuration, or disabled for local tests.
    ///   - interruptAfterCommit: Interrupt once before recording successful startup.
    ///   - delayedImport: Prepare a marked sender or open its separate migration receiver.
    /// - Returns: The persistent replica and the retained synthetic install's Health container.
    /// - Throws: Store or receipt errors, or the requested post-commit interruption.
    static func openExistingInstallRehearsal(in directory: URL, cloud: ModelConfiguration.CloudKitDatabase,
                                            interruptAfterCommit: Bool,
                                            delayedImport: DelayedImportPhase? = nil) throws -> AppStores {
        let original = directory.appendingPathComponent("original", isDirectory: true)
        let finished = directory.appendingPathComponent("migration-completed")
        let interrupted = directory.appendingPathComponent("interruption-injected")
        let migrationFinished = try exists(finished)
        let interruptionRecorded = try exists(interrupted)
        let replicaURL = directory.appendingPathComponent("replica.store")
        if migrationFinished || interruptionRecorded {
            guard try exists(original), try exists(replicaURL) else { throw OpenError.incompleteStores }
        }
        let local = try open(legacyURL: directory.appendingPathComponent("unused-legacy.store"), directory: original)
        let schema = Schema(SharedHistorySchema.models)
        func openReplica(_ cloud: ModelConfiguration.CloudKitDatabase) throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: ModelConfiguration(
                "SyntheticExistingInstallReplica", schema: schema, url: replicaURL, cloudKitDatabase: cloud))
        }

        if let delayedImport {
            let senderDirectory = directory.appendingPathComponent("marked-sender", isDirectory: true)
            let senderURL = senderDirectory.appendingPathComponent("history.store")
            switch delayedImport {
            case .prepare:
                guard !migrationFinished else { throw OpenError.incompleteStores }
                try seedExistingInstallRehearsal(local: local, replica: nil, delayedOverlap: true)
                let id = try SyntheticMigrationSender.prepareMarkedStartupOverlap(from: local.history, at: senderDirectory)
                local.startupOverlapSender = try ModelContainer(for: schema, configurations: ModelConfiguration(
                    SyntheticMigrationSender.configurationName, schema: schema, url: senderURL, cloudKitDatabase: cloud))
                local.preparedStartupOverlapID = id
                return local
            case .receive:
                guard try exists(senderURL) else { throw OpenError.incompleteStores }
            }
        }

        if !migrationFinished {
            try autoreleasepool {
                let replica = try openReplica(.none)
                try seedExistingInstallRehearsal(local: local, replica: delayedImport == nil ? replica : nil,
                                                 delayedOverlap: delayedImport != nil)
                _ = try migrateExistingInstall(local: local, to: replica) { checkpoint in
                    guard case .afterCommit = checkpoint, interruptAfterCommit,
                          !interruptionRecorded else { return }
                    try Data().write(to: interrupted, options: .atomic)
                    wateredLog("Synthetic existing-install migration interrupted after history commit.")
                    throw RehearsalInterruption.afterCommit
                }
            }
            try Data().write(to: finished, options: .atomic)
            wateredLog("Synthetic existing-install migration committed; source and Health retained.")
        }
        return try AppStores(history: openReplica(cloud), health: local.health)
    }

    private static func seedExistingInstallRehearsal(local: AppStores, replica: ModelContainer?,
                                                     delayedOverlap: Bool) throws {
        let source = ModelContext(local.history)
        let jobs = ModelContext(local.health)
        source.autosaveEnabled = false
        jobs.autosaveEnabled = false
        let sourceRows = try source.fetch(FetchDescriptor<PersistentDrinkEntry>())
        let overlap: PersistentDrinkEntry
        let localOnly: PersistentDrinkEntry
        if let retained = sourceRows.first(where: { $0.catalogueVersion == "existing-install-overlap" }),
           let retainedLocal = sourceRows.first(where: { $0.catalogueVersion == "existing-install-local" }) {
            overlap = retained
            localOnly = retainedLocal
        } else {
            guard sourceRows.isEmpty else { throw OpenError.countMismatch }
            func makeDrink(_ amount: Double, version: String, name: String) -> DrinkEntry {
                let now = Date()
                return DrinkEntry(amount: .init(value: amount, unit: .milliliters),
                    date: now, createdAt: now, updatedAt: now,
                    catalogueSnapshot: .init(drinkID: "still-water", drinkName: name,
                        caffeineVariant: .regular, shotCount: nil, hydrationContribution: amount,
                        caffeineAmount: 0, catalogueVersion: version,
                        calculationVersion: "migration-fixture", catalogueSchemaVersion: 6, waterAmount: amount))
            }
            overlap = PersistentDrinkEntry(drinkEntry: makeDrink(delayedOverlap ? 619 : 463, version: "existing-install-overlap",
                                                                 name: "Synthetic overlapping water"))
            source.insert(overlap)
            localOnly = PersistentDrinkEntry(drinkEntry: makeDrink(delayedOverlap ? 647 : 487,
                version: "existing-install-local", name: "Synthetic local-only water"))
            source.insert(localOnly)
            source.insert(PersistentAppSettings(appSettings: .defaults()))
            try source.save()
        }
        if let replica {
            let destination = ModelContext(replica)
            destination.autosaveEnabled = false
            if try destination.fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0 {
                destination.insert(PersistentDrinkEntry(copying: overlap))
                try destination.save()
            }
        }
        if try jobs.fetchCount(FetchDescriptor<PersistentHealthExport>()) == 0 {
            guard let entry = (delayedOverlap ? localOnly : overlap).drinkEntry(),
                  case .sample(let sample) = HealthSampleMapping.resolve(entry, eligibleTypes: [.water])[.water]
            else { throw OpenError.countMismatch }
            let retry = PersistentHealthExport(entryID: entry.id, type: .water, payload: try JSONEncoder().encode(sample))
            retry.attemptCount = 3
            retry.nextAttemptAt = entry.createdAt.addingTimeInterval(7 * 24 * 60 * 60)
            retry.failureCategory = "temporary"
            retry.mayHaveWritten = true
            jobs.insert(retry)
            try HealthExportPersistence.setEnabled(true, in: jobs, at: entry.createdAt)
            try jobs.save()
        }
    }

    /// Opens a separate local app replica of the existing Development cloud container.
    /// Existing cloud fixtures may import; original personal/local diagnostic stores are never copied.
    /// - Parameter migratingSyntheticHistory: Stage an exclusive replica from the synthetic local source.
    /// - Returns: Persistent cloud history and cloud-disabled fake Health jobs.
    /// - Throws: Filesystem or store errors. No reset or personal-store fallback.
    static func isolatedDevelopmentCloud(migratingSyntheticHistory: Bool = false) throws -> AppStores {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
        let folder = base.appendingPathComponent("IsolatedAppCloudHistory-v1", isDirectory: true)
        let directory = migratingSyntheticHistory
            ? base.appendingPathComponent("IsolatedAppCloudMigration-v1", isDirectory: true) : folder
        if migratingSyntheticHistory {
            try prepareSyntheticMigration(in: directory)
        } else {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let schema = Schema(SharedHistorySchema.models)
        let history = try ModelContainer(for: schema, configurations: ModelConfiguration(
            "IsolatedAppCloudHistory", schema: schema, url: directory.appendingPathComponent("history.store"),
            cloudKitDatabase: .private(CloudKitDevelopmentDiagnostic.containerIdentifier)))
        let healthSchema = Schema([PersistentHealthExport.self, PersistentHealthSyncPreference.self])
        let health = try ModelContainer(for: healthSchema, configurations: ModelConfiguration(
            "IsolatedAppFakeHealth", schema: healthSchema, url: directory.appendingPathComponent("fake-health.store"),
            cloudKitDatabase: .none))
        return AppStores(history: history, health: health, isSyntheticMigration: migratingSyntheticHistory)
    }

    @ObservationIgnored private var migrationSenders: [Bool: ModelContainer] = [:]

    /// Publishes one separate physical record per variant from the retained synthetic source.
    /// - Parameter marked: Set a deletion marker on the staged copy before opening it for sync.
    /// - Returns: The synthetic UUID to inspect in the Development private database.
    /// - Throws: Invalid mode, missing fixture, staging or store errors.
    func sendSyntheticMigrationCopy(marked: Bool) throws -> UUID {
        guard isSyntheticMigration else { throw SyntheticMigrationSender.Failure.invalidFixture }
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: false)
        let sourceURL = base.appendingPathComponent("SyntheticLocalMigrationSource-v1/history.store")
        guard try Self.exists(sourceURL) else { throw SyntheticMigrationSender.Failure.invalidFixture }
        let schema = Schema(SharedHistorySchema.models)
        let source = try ModelContainer(for: schema, configurations: ModelConfiguration(
            "IsolatedAppCloudHistory", schema: schema, url: sourceURL,
            allowsSave: false, cloudKitDatabase: .none))
        let directory = base.appendingPathComponent(marked
            ? "SyntheticMarkedMigrationSender-v1" : "SyntheticActiveMigrationSender-v1")
        let id = try SyntheticMigrationSender.prepare(from: source, at: directory, marked: marked)
        if migrationSenders[marked] == nil {
            migrationSenders[marked] = try ModelContainer(for: schema, configurations: ModelConfiguration(
                SyntheticMigrationSender.configurationName, schema: schema,
                url: directory.appendingPathComponent("history.store"),
                cloudKitDatabase: .private(CloudKitDevelopmentDiagnostic.containerIdentifier)))
        }
        wateredLog("Synthetic same-UUID sender opened; cloud delivery unverified.")
        return id
    }

    /// Keeps a synthetic local source alongside the published replica for inspection.
    /// The staging directory is moved only after the cloud-disabled history transaction commits.
    private static func prepareSyntheticMigration(in destination: URL) throws {
        let historyURL = destination.appendingPathComponent("history.store")
        if try exists(destination) {
            guard try exists(historyURL) else { throw OpenError.incompleteStores }
            return
        }

        let base = destination.deletingLastPathComponent()
        let sourceFolder = base.appendingPathComponent("SyntheticLocalMigrationSource-v1", isDirectory: true)
        let schema = Schema(SharedHistorySchema.models)
        let staging = base.appendingPathComponent("Watered-migration-" + UUID().uuidString, isDirectory: true)
        let files = FileManager.default
        try files.createDirectory(at: sourceFolder, withIntermediateDirectories: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staging) }

        func localHistory(at directory: URL) throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: ModelConfiguration("IsolatedAppCloudHistory",
                schema: schema, url: directory.appendingPathComponent("history.store"), cloudKitDatabase: .none))
        }

        try autoreleasepool {
            let source = try localHistory(at: sourceFolder)
            let context = ModelContext(source)
            if try context.fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0 {
                let date = Date()
                let drink = DrinkEntry(amount: .init(value: 451, unit: .milliliters),
                    date: date, createdAt: date, updatedAt: date,
                    catalogueSnapshot: .init(drinkID: "still-water", drinkName: "Synthetic migration water",
                        caffeineVariant: .regular, shotCount: nil, hydrationContribution: 451,
                        caffeineAmount: 0, catalogueVersion: "migration-fixture",
                        calculationVersion: "migration-fixture", catalogueSchemaVersion: 6, waterAmount: 451))
                context.insert(PersistentDrinkEntry(drinkEntry: drink))
                try context.save()
            }
            try HistoryMigration.copy(from: source, to: localHistory(at: staging))
        }
        try files.moveItem(at: staging, to: destination)
        wateredLog("Synthetic local history staged for Development sync; source retained.")
    }
    #endif

    /// Opens published stores or makes a one-time copy while retaining the original database.
    /// - Parameters:
    ///   - legacyURL: Existing combined store location.
    ///   - directory: Final split-store directory on the same local volume as its staging sibling.
    ///   - checkpoint: Optional interruption injection after commits and before publication.
    /// - Returns: Both fully opened local stores. Existing published stores are never recopied.
    /// - Throws: Store, filesystem, verification or injected errors. The original is never deleted.
    /// - Important: Call before starting any writer/worker. Unpublished staging data is disposable;
    ///   a single directory move publishes both saved stores together. A broken published store
    ///   fails visibly instead of silently creating an empty replacement.
    static func open(legacyURL: URL, directory: URL,
                     checkpoint: (CopyCheckpoint) throws -> Void = { _ in }) throws -> AppStores {
        let files = FileManager.default
        if try exists(directory) {
            guard try exists(directory.appendingPathComponent("history.store")),
                  try exists(directory.appendingPathComponent("health.store")) else {
                wateredLog("Separate-store opening failed: published files incomplete.")
                throw OpenError.incompleteStores
            }
            return try create(directory: directory)
        }
        let staging = directory.deletingLastPathComponent()
            .appendingPathComponent("Watered-staging-" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { if files.fileExists(atPath: staging.path) { try? files.removeItem(at: staging) } }
        do {
            wateredLog("Separate-store copy started.")
            try populate(legacyURL: legacyURL, staging: staging, checkpoint: checkpoint)
            try checkpoint(.beforePublish)
            try files.moveItem(at: staging, to: directory)
            wateredLog("Separate-store copy published; original retained.")
            return try create(directory: directory)
        } catch {
            wateredLog("Separate-store opening failed; no original data reset.")
            throw error
        }
    }

    /// Distinguishes a missing file from an inaccessible store; access failures must not mean first run.
    /// - Parameter url: Store file or directory to inspect.
    /// - Returns: False only for an explicit missing-path error.
    /// - Throws: Other filesystem errors, including permission/protection failures.
    private static func exists(_ url: URL) throws -> Bool {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: url.path)
            return true
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return false
        }
    }

    /// Creates isolated stores for previews/tests, optionally copying a synthetic combined fixture.
    /// - Parameter legacy: Optional in-memory fixture, never the production database.
    /// - Returns: Independent in-memory history and Health containers.
    /// - Throws: Container or copy errors.
    static func inMemory(copying legacy: ModelContainer? = nil) throws -> AppStores {
        let stores = try create(directory: nil)
        if let legacy { try copy(from: legacy, to: stores, checkpoint: { _ in }) }
        return stores
    }

    /// Creates configurations with explicit schemas, URLs and cloud/App Group opt-out.
    /// - Parameter directory: Store directory, or nil for isolated in-memory storage.
    /// - Returns: Independent containers.
    /// - Throws: SwiftData opening errors.
    private static func create(directory: URL?) throws -> AppStores {
        let historySchema = Schema(StorageModelOwnership.sharedModels)
        let healthSchema = Schema(StorageModelOwnership.deviceLocalModels)
        let historyConfiguration = directory.map { ModelConfiguration(schema: historySchema,
            url: $0.appendingPathComponent("history.store"), cloudKitDatabase: .none) }
            ?? ModelConfiguration(schema: historySchema, isStoredInMemoryOnly: true,
                groupContainer: .none, cloudKitDatabase: .none)
        let healthConfiguration = directory.map { ModelConfiguration(schema: healthSchema,
            url: $0.appendingPathComponent("health.store"), cloudKitDatabase: .none) }
            ?? ModelConfiguration(schema: healthSchema, isStoredInMemoryOnly: true,
                groupContainer: .none, cloudKitDatabase: .none)
        return try AppStores(history: ModelContainer(for: historySchema, configurations: historyConfiguration),
            health: ModelContainer(for: healthSchema, configurations: healthConfiguration))
    }

    /// Scopes all source/staging contexts to finish before their directory is published.
    /// - Parameters:
    ///   - legacyURL: Original combined store URL; absent means first installation.
    ///   - staging: Unpublished destination directory.
    ///   - checkpoint: Copy interruption hook.
    /// - Throws: Opening, copy or verification errors.
    private static func populate(legacyURL: URL, staging: URL,
                                 checkpoint: (CopyCheckpoint) throws -> Void) throws {
        let stores = try create(directory: staging)
        guard try exists(legacyURL) else { return }
        let schema = PrimaryStoreConfiguration.schema
        let original = try ModelContainer(for: schema, configurations: ModelConfiguration(
            schema: schema, url: legacyURL, cloudKitDatabase: .none))
        try copy(from: original, to: stores, checkpoint: checkpoint)
    }

    /// Copies raw rows without resolving duplicates, recalculating snapshots or creating exports.
    /// - Parameters:
    ///   - source: Original combined container, opened before any worker.
    ///   - stores: Empty unpublished destinations.
    ///   - checkpoint: Failure injection after each independent save.
    /// - Throws: Fetch, save, count verification or injected errors.
    private static func copy(from source: ModelContainer, to stores: AppStores,
                             checkpoint: (CopyCheckpoint) throws -> Void) throws {
        let original = ModelContext(source)
        let history = ModelContext(stores.history)
        let health = ModelContext(stores.health)
        history.autosaveEnabled = false
        health.autosaveEnabled = false
        let drinks = try original.fetch(FetchDescriptor<PersistentDrinkEntry>())
        let settings = try original.fetch(FetchDescriptor<PersistentAppSettings>())
        let goals = try original.fetch(FetchDescriptor<PersistentHydrationGoalChange>())
        let exports = try original.fetch(FetchDescriptor<PersistentHealthExport>())
        let preferences = try original.fetch(FetchDescriptor<PersistentHealthSyncPreference>())
        for row in drinks { history.insert(PersistentDrinkEntry(copying: row)) }
        for row in settings { history.insert(PersistentAppSettings(copying: row)) }
        for row in goals { history.insert(PersistentHydrationGoalChange(copying: row)) }
        try history.save()
        try checkpoint(.historySaved)
        for row in exports { health.insert(PersistentHealthExport(copying: row)) }
        for row in preferences { health.insert(PersistentHealthSyncPreference(copying: row)) }
        try health.save()
        try checkpoint(.healthSaved)
        let h = ModelContext(stores.history)
        let l = ModelContext(stores.health)
        guard try h.fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == drinks.count,
              try h.fetchCount(FetchDescriptor<PersistentAppSettings>()) == settings.count,
              try h.fetchCount(FetchDescriptor<PersistentHydrationGoalChange>()) == goals.count,
              try l.fetchCount(FetchDescriptor<PersistentHealthExport>()) == exports.count,
              try l.fetchCount(FetchDescriptor<PersistentHealthSyncPreference>()) == preferences.count else {
            throw OpenError.countMismatch
        }
    }
}
