#if DEBUG
import Foundation
import CoreData
import CloudKit
import SwiftData
import Observation

/// Configuration for an isolated synthetic history store shared by the development diagnostics.
/// Creating this configuration does not open a database or connect to CloudKit.
@MainActor
enum CloudKitDevelopmentDiagnostic {
    static let containerIdentifier = "iCloud.com.franksedivy.wateredapp-ios"
    static let initialization = CloudKitSchemaInitializationState()
    enum Failure: Error { case restartRequired, busy, modelUnavailable, storeUnavailable, verificationFailed }

    enum Fixture: String, CaseIterable {
        case first, offline

        var label: String { self == .first ? "First fixture" : "Offline fixture" }
    }

    /// Saves the selected fixed Watch fixture locally without creating Health work.
    /// - Parameters:
    ///   - container: The isolated diagnostic container; tests must supply cloud-disabled storage.
    ///   - fixture: First proof or independent offline/reconnect fixture; defaults to the first.
    ///   - beforeSave: Test-only failure hook immediately before committing the insertion.
    /// - Returns: True for a new durable save, false if the exact fixture already exists.
    /// - Throws: Fetch, verification, injected or save errors. Failed insertions roll back.
    /// - Important: Local success does not establish upload. Use one Watch for this fixed fixture;
    ///   concurrent offline writers are not deduplicated by this diagnostic.
    static func saveSyntheticDrink(in container: ModelContainer, fixture: Fixture = .first, beforeSave: () throws -> Void = {}) throws -> Bool {
        if try verifyReceivedDrink(in: container, fixture: fixture) { return false }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        context.insert(PersistentDrinkEntry(drinkEntry: syntheticDrink(for: fixture)))
        do {
            try beforeSave()
            try context.save()
            wateredLog("CloudKit synthetic drink saved locally; upload unverified.")
            return true
        } catch {
            context.rollback()
            wateredLog("CloudKit synthetic drink save failed; insertion rolled back.")
            throw error
        }
    }

    /// Reads a fresh context and compares the fixed fixture's identity and all captured facts.
    /// - Parameters:
    ///   - container: The isolated diagnostic container; never personal history.
    ///   - fixture: Which fixed identity and captured facts to verify.
    /// - Returns: False when absent, true only for one exact matching, visible record.
    /// - Throws: Fetch errors, duplicate identity, malformed facts or a changed/deleted fixture.
    /// - Important: A match may be from a previous run. It does not prove current upload latency
    ///   or direct Watch connectivity; those require a recorded device test sequence.
    static func verifyReceivedDrink(in container: ModelContainer, fixture: Fixture = .first) throws -> Bool {
        let expected = syntheticDrink(for: fixture)
        let id = expected.id
        let rows = try ModelContext(container).fetch(FetchDescriptor<PersistentDrinkEntry>(
            predicate: #Predicate { $0.id == id }))
        guard !rows.isEmpty else {
            wateredLog("CloudKit synthetic drink not present locally.")
            return false
        }
        guard rows.count == 1, let actual = rows[0].drinkEntry(),
              actual.id == expected.id, actual.amount.value == expected.amount.value,
              actual.amount.unit == expected.amount.unit, actual.date == expected.date,
              actual.createdAt == expected.createdAt, actual.updatedAt == expected.updatedAt,
              actual.source == expected.source, actual.catalogueSnapshot == expected.catalogueSnapshot else {
            wateredLog("CloudKit synthetic drink verification failed.")
            throw Failure.verificationFailed
        }
        wateredLog("CloudKit synthetic drink identity and captured facts verified locally.")
        return true
    }

    /// Stable synthetic facts allow comparison after relaunch without reading any real history.
    static var syntheticDrink: DrinkEntry { syntheticDrink(for: .first) }

    /// Returns fixed facts for the selected test, preserving the original fixture unchanged.
    /// - Parameter fixture: The independent proof to save or verify.
    /// - Returns: A synthetic entry with a distinct UUID and timestamps for each fixture.
    static func syntheticDrink(for fixture: Fixture) -> DrinkEntry {
        if fixture == .offline {
            return DrinkEntry(id: UUID(uuidString: "17600000-0000-0000-0000-000000000002")!,
                amount: .init(value: 375, unit: .milliliters),
                date: Date(timeIntervalSince1970: 1700000100),
                createdAt: Date(timeIntervalSince1970: 1700000101),
                updatedAt: Date(timeIntervalSince1970: 1700000102),
                catalogueSnapshot: .init(drinkID: "cloudkit-watch-offline-diagnostic-v1",
                    drinkName: "Synthetic offline Watch drink", caffeineVariant: .regular,
                    shotCount: nil, hydrationContribution: nil, caffeineAmount: 0,
                    catalogueVersion: "diagnostic-v1", calculationVersion: "diagnostic-v1",
                    catalogueSchemaVersion: 6, waterAmount: 300))
        }
        return DrinkEntry(id: UUID(uuidString: "17600000-0000-0000-0000-000000000001")!,
            amount: .init(value: 250, unit: .milliliters),
            date: Date(timeIntervalSince1970: 1700000000),
            createdAt: Date(timeIntervalSince1970: 1700000001),
            updatedAt: Date(timeIntervalSince1970: 1700000002),
            catalogueSnapshot: .init(drinkID: "cloudkit-watch-diagnostic-v1",
                drinkName: "Synthetic Watch drink", caffeineVariant: .regular,
                shotCount: nil, hydrationContribution: -25, caffeineAmount: nil,
                catalogueVersion: "diagnostic-v1", calculationVersion: "diagnostic-v1",
                catalogueSchemaVersion: 6, waterAmount: 0))
    }

    /// Initializes the development schema using only the three shared history models.
    /// - Throws: A required-restart, model, loading, initialization or unloading error.
    /// - Important: Requires a verified Development-signed build. Core Data may upload
    ///   temporary schema records. A serial background operation finishes and unloads before
    ///   SwiftData can open the store. Cancellation does not release that exclusion early.
    static func initializeDevelopmentSchema() async throws {
        let configuration = try makeConfiguration()
        let url = configuration.url
        let identifier = containerIdentifier
        try await initialization.initialize {
            try CloudKitSchemaInitializationWorker.initializeStore(at: url, containerIdentifier: identifier)
        }
    }

    /// Opens only the synthetic store after an explicit diagnostic action.
    /// - Returns: The container to retain while observing native cloud setup and imports.
    /// - Throws: Busy/restart-required, directory, schema or store-opening errors; never resets storage.
    /// - Important: Opening can start CloudKit activity. Success confirms local opening,
    ///   not server schema acceptance, upload completion or cross-device delivery.
    static func openStore() throws -> ModelContainer {
        try initialization.beginOpening()
        wateredLog("CloudKit synthetic store opening requested.")
        do {
            let configuration = try makeConfiguration()
            let container = try ModelContainer(for: Schema(SharedHistorySchema.models),
                configurations: configuration)
            wateredLog("CloudKit synthetic local store opened; cloud delivery unverified.")
            return container
        } catch {
            wateredLog("CloudKit synthetic store opening failed; no reset performed.")
            throw error
        }
    }

    /// Prepares a dedicated sandbox location containing only the shared history schema.
    /// - Returns: A writable configuration with explicit private CloudKit selection.
    /// - Throws: Application Support lookup or diagnostic directory creation errors.
    /// - Important: The signed app's CloudKit environment must be verified as Development
    ///   before opening this configuration. `DEBUG` alone does not select that environment.
    ///   Never use this configuration for personal history or Health storage.
    static func makeConfiguration() throws -> ModelConfiguration {
        let base = try FileManager.default.url(for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true)
        let directory = base.appendingPathComponent("CloudKitDevelopmentDiagnostic-v1", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return ModelConfiguration("CloudKitDevelopmentDiagnostic",
            schema: Schema(SharedHistorySchema.models),
            url: directory.appendingPathComponent("synthetic.store"),
            allowsSave: true, cloudKitDatabase: .private(containerIdentifier))
    }
}

/// Process-wide exclusion survives navigating away from the diagnostic screen.
@MainActor
@Observable
final class CloudKitSchemaInitializationState {
    private(set) var isInitializing = false
    private(set) var storeOpeningAttempted = false
    private(set) var requiresRestart = false

    /// Runs an initialization operation away from the main actor, holding exclusion until it ends.
    /// - Parameter operation: Synchronous initialization and complete store unloading; injectable for tests.
    /// - Throws: Busy/restart-required, cancellation before starting, or the operation's error.
    /// - Important: Once started, cancellation cannot interrupt Core Data or release the busy state.
    func initialize(operation: @escaping @Sendable () throws -> Void) async throws {
        guard !isInitializing else { throw CloudKitDevelopmentDiagnostic.Failure.busy }
        guard !storeOpeningAttempted, !requiresRestart else {
            throw CloudKitDevelopmentDiagnostic.Failure.restartRequired
        }
        try Task.checkCancellation()
        isInitializing = true
        defer { isInitializing = false }
        wateredLog("CloudKit development schema initialization requested.")
        do {
            try await CloudKitSchemaInitializationWorker.run(operation: operation)
            wateredLog("CloudKit development schema initialization returned; console verification required.")
        } catch {
            requiresRestart = true
            wateredLog("CloudKit development schema initialization failed; restart required, no reset performed.")
            throw error
        }
    }

    /// Reserves SwiftData opening only after background initialization and unloading have finished.
    /// - Throws: Busy or restart-required errors before any SwiftData store is opened.
    func beginOpening() throws {
        guard !isInitializing else { throw CloudKitDevelopmentDiagnostic.Failure.busy }
        guard !requiresRestart else { throw CloudKitDevelopmentDiagnostic.Failure.restartRequired }
        storeOpeningAttempted = true
    }
}

/// Owns Core Data objects entirely on a dedicated serial queue; none cross into SwiftUI.
nonisolated enum CloudKitSchemaInitializationWorker {
    private static let queue = DispatchQueue(label: "com.franksedivy.watered.cloudkit-schema")
    private enum Failure: Error { case modelUnavailable, storeUnavailable }

    static func run(operation: @escaping @Sendable () throws -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try operation()
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    /// Builds, loads, initializes and unloads Core Data in one background operation.
    /// - Parameters:
    ///   - url: Isolated synthetic store URL; never an app or Health store.
    ///   - containerIdentifier: Explicit development CloudKit container selection.
    /// - Throws: Model, load, initialization or unload errors, after attempting all store removals.
    static func initializeStore(at url: URL, containerIdentifier: String) throws {
        try autoreleasepool {
            guard let model = NSManagedObjectModel.makeManagedObjectModel(for: SharedHistorySchema.models) else {
                throw Failure.modelUnavailable
            }
            let description = NSPersistentStoreDescription(url: url)
            let options = NSPersistentCloudKitContainerOptions(containerIdentifier: containerIdentifier)
            options.databaseScope = .private
            description.cloudKitContainerOptions = options
            description.shouldAddStoreAsynchronously = false
            let container = NSPersistentCloudKitContainer(name: "CloudKitDevelopmentDiagnostic",
                managedObjectModel: model)
            container.persistentStoreDescriptions = [description]
            var operationError: Error?
            container.loadPersistentStores { _, error in operationError = error }
            let coordinator = container.persistentStoreCoordinator
            do {
                if let operationError { throw operationError }
                guard !coordinator.persistentStores.isEmpty else { throw Failure.storeUnavailable }
                try container.initializeCloudKitSchema()
            } catch { operationError = error }
            // Always try every removal, even when initialization or an earlier removal fails.
            for store in coordinator.persistentStores {
                do { try coordinator.remove(store) }
                catch { operationError = error }
            }
            if let operationError { throw operationError }
        }
    }
}
#endif
