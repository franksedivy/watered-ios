import Foundation
import Observation
import SwiftData

/// Owns the history store and a separate device-local Health store.
@MainActor @Observable
final class AppStores {
    let history: ModelContainer
    let health: ModelContainer

    #if DEBUG
    enum LaunchMode: String {
        case isolated, local, development = "development iCloud"

        init(isolated: Bool, cloud: Bool) {
            self = isolated ? .isolated : (cloud ? .development : .local)
        }
    }
    #endif

    enum CopyCheckpoint { case historySaved, healthSaved, beforePublish }
    enum OpenError: Error { case incompleteStores, countMismatch }

    static let productionHistoryDirectoryName = "WateredProductionHistory-v1"
    static let developmentHistoryDirectoryName = "WateredDevelopmentHistory-v1"

    /// Pairs history with the local store that owns consent and export work.
    ///
    /// - Parameters:
    ///   - history: Local history or the selected cloud replica.
    ///   - health: Device-local container retained when history moves to a replica.
    private init(history: ModelContainer, health: ModelContainer) {
        self.history = history
        self.health = health
    }

    // MARK: - Cloud History

    /// Publishes a copy of committed local history before opening it for sync.
    /// - Parameters:
    ///   - local: Existing stores, with app writers and the Health worker stopped.
    ///   - directory: Dedicated destination on the same volume as its staging directory.
    ///   - cloud: Explicit private container, or disabled for local verification.
    /// - Returns: The migrated history and the original device-local Health container.
    /// - Throws: Copy, publication or store opening errors. The source remains available.
    static func openCloudHistory(from local: AppStores, in directory: URL,
                                       cloud: ModelConfiguration.CloudKitDatabase) throws -> AppStores {
        let schema = Schema(SharedHistorySchema.models)
        let configurationName = directory.lastPathComponent == productionHistoryDirectoryName
            ? "WateredProductionHistory" : "WateredDevelopmentHistory"
        func openHistory(in folder: URL, cloud: ModelConfiguration.CloudKitDatabase) throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: ModelConfiguration(
                configurationName, schema: schema, url: folder.appendingPathComponent("history.store"),
                cloudKitDatabase: cloud))
        }

        if try exists(directory) {
            guard try exists(directory.appendingPathComponent("history.store")) else {
                throw OpenError.incompleteStores
            }
        } else {
            let staging = directory.deletingLastPathComponent()
                .appendingPathComponent("Watered-history-staging-" + UUID().uuidString, isDirectory: true)
            let files = FileManager.default
            try files.createDirectory(at: staging, withIntermediateDirectories: false)
            defer { try? files.removeItem(at: staging) }
            try autoreleasepool {
                try HistoryMigration.copy(from: local.history, to: openHistory(in: staging, cloud: .none))
            }
            try files.moveItem(at: staging, to: directory)
            wateredLog("Cloud history copy published; original stores retained.")
        }
        return try AppStores(history: openHistory(in: directory, cloud: cloud), health: local.health)
    }

    // MARK: - Local Stores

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
    static func exists(_ url: URL) throws -> Bool {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: url.path)
            return true
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return false
        }
    }

    // MARK: - In-Memory Stores

    /// Creates isolated stores for previews/tests, optionally copying a synthetic combined fixture.
    /// - Parameter legacy: Optional in-memory fixture, never the production database.
    /// - Returns: Independent in-memory history and Health containers.
    /// - Throws: Container or copy errors.
    static func inMemory(copying legacy: ModelContainer? = nil) throws -> AppStores {
        let stores = try create(directory: nil)
        if let legacy { try copy(from: legacy, to: stores, checkpoint: { _ in }) }
        return stores
    }

    // MARK: - Store Configuration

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

    // MARK: - Migration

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
