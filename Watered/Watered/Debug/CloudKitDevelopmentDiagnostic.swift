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
    static let eventMonitor = CloudKitDiagnosticEventMonitor()
    enum Failure: Error { case restartRequired, busy, modelUnavailable, storeUnavailable, verificationFailed, restorationAlreadyExists, restorationMissing }

    enum Fixture: String, CaseIterable {
        case first, offline, restorationLocal, deletionConflict, reverseConflict

        var label: String {
            switch self {
            case .first: "First fixture"
            case .offline: "Offline fixture"
            case .restorationLocal: "Restoration local fixture"
            case .deletionConflict: "Deletion conflict fixture"
            case .reverseConflict: "Reverse conflict fixture"
            }
        }
    }

    /// Saves the selected fixed diagnostic fixture locally without creating Health work.
    /// - Parameters:
    ///   - container: The isolated diagnostic container; tests must supply cloud-disabled storage.
    ///   - fixture: Selected synthetic identity, including explicit conflict-test setup; defaults to the first.
    ///   - beforeSave: Test-only failure hook immediately before committing the insertion.
    /// - Returns: True for a new durable save, false if the exact fixture already exists.
    /// - Throws: Fetch, verification, injected or save errors. Failed insertions roll back.
    /// - Important: Local success does not establish upload. Use one designated writer for each fixed fixture;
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
        guard rows.count == 1, let actual = rows[0].drinkEntry(), matches(actual, expected) else {
            wateredLog("CloudKit synthetic drink verification failed.")
            throw Failure.verificationFailed
        }
        wateredLog("CloudKit synthetic drink identity and captured facts verified locally.")
        return true
    }

    private static func matches(_ actual: DrinkEntry, _ expected: DrinkEntry) -> Bool {
        actual.id == expected.id && actual.amount.value == expected.amount.value
            && actual.amount.unit == expected.amount.unit && actual.date == expected.date
            && actual.createdAt == expected.createdAt && actual.updatedAt == expected.updatedAt
            && actual.source == expected.source && actual.catalogueSnapshot == expected.catalogueSnapshot
    }

    enum ConflictScenario {
        case deletionFirst, updateFirst
        var fixture: Fixture { self == .deletionFirst ? .deletionConflict : .reverseConflict }
    }

    enum ConflictState: Equatable { case absent, original, updated }

    /// Reads only the selected conflict identity; absence alone never establishes cloud deletion.
    /// - Parameters:
    ///   - container: An explicitly opened synthetic diagnostic store.
    ///   - scenario: Selects only the fourth or fifth test identity.
    /// - Returns: Local absence, original facts or the exact stale-update facts.
    /// - Throws: Fetch errors or any duplicate, hidden, malformed or unexpected version.
    static func conflictState(in container: ModelContainer, scenario: ConflictScenario = .deletionFirst) throws -> ConflictState {
        let context = ModelContext(container)
        return try conflictState(rows: conflictRows(in: context, scenario: scenario), scenario: scenario)
    }

    private static func conflictRows(in context: ModelContext, scenario: ConflictScenario) throws -> [PersistentDrinkEntry] {
        let id = syntheticDrink(for: scenario.fixture).id
        return try context.fetch(FetchDescriptor<PersistentDrinkEntry>(predicate: #Predicate { $0.id == id }))
    }

    private static func conflictState(rows: [PersistentDrinkEntry], scenario: ConflictScenario) throws -> ConflictState {
        guard !rows.isEmpty else { return .absent }
        guard rows.count == 1, let actual = rows[0].drinkEntry() else { throw Failure.verificationFailed }
        let original = syntheticDrink(for: scenario.fixture)
        if matches(actual, original) { return .original }
        let updated = DrinkEntry(id: original.id, amount: original.amount, date: original.date,
            createdAt: original.createdAt, updatedAt: original.updatedAt.addingTimeInterval(60),
            source: original.source, catalogueSnapshot: original.catalogueSnapshot)
        guard matches(actual, updated) else { throw Failure.verificationFailed }
        return .updated
    }

    /// Physically deletes only the original selected conflict fixture, using native framework mirroring.
    /// - Parameters:
    ///   - container: Synthetic store with no Health work.
    ///   - scenario: Selects only the fourth or fifth test identity.
    ///   - beforeSave: Test-only failure injection before the durable save.
    /// - Returns: True for a committed deletion, false if already absent locally.
    /// - Throws: Unexpected/duplicate facts, fetch, injected or save errors; mutations roll back.
    static func deleteConflictFixture(in container: ModelContainer, scenario: ConflictScenario = .deletionFirst, beforeSave: () throws -> Void = {}) throws -> Bool {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let rows = try conflictRows(in: context, scenario: scenario)
        let state = try conflictState(rows: rows, scenario: scenario)
        if state == .absent { return false }
        guard state == .original else { throw Failure.verificationFailed }
        do {
            context.delete(rows[0])
            try beforeSave()
            try context.save()
            wateredLog("CloudKit conflict fixture deleted locally; cloud deletion unverified.")
            return true
        } catch {
            context.rollback()
            wateredLog("CloudKit conflict fixture deletion failed; rolled back.")
            throw error
        }
    }

    /// Updates the selected row already present on the update-writing device; never reinserts it.
    /// - Parameters:
    ///   - container: Synthetic store containing the original selected conflict fixture.
    ///   - scenario: Selects only the fourth or fifth test identity.
    ///   - beforeSave: Test-only failure injection before the durable save.
    /// - Returns: True for a committed timestamp edit, false if that edit already exists.
    /// - Throws: Missing/unexpected/duplicate facts, fetch, injected or save errors; mutations roll back.
    static func updateStaleConflictFixture(in container: ModelContainer, scenario: ConflictScenario = .deletionFirst, beforeSave: () throws -> Void = {}) throws -> Bool {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let rows = try conflictRows(in: context, scenario: scenario)
        let state = try conflictState(rows: rows, scenario: scenario)
        if state == .updated { return false }
        guard state == .original else { throw Failure.verificationFailed }
        do {
            rows[0].updatedAt = syntheticDrink(for: scenario.fixture).updatedAt.addingTimeInterval(60)
            try beforeSave()
            try context.save()
            wateredLog("CloudKit stale fixture updated locally; conflict outcome unverified.")
            return true
        } catch {
            context.rollback()
            wateredLog("CloudKit stale fixture update failed; rolled back.")
            throw error
        }
    }

    /// Stable synthetic facts allow comparison after relaunch without reading any real history.
    static var syntheticDrink: DrinkEntry { syntheticDrink(for: .first) }

    /// Returns fixed facts for the selected test, preserving the original fixture unchanged.
    /// - Parameter fixture: The independent proof to save or verify.
    /// - Returns: A synthetic entry with a distinct UUID; restoration-local deliberately shares the first entry’s facts.
    static func syntheticDrink(for fixture: Fixture) -> DrinkEntry {
        if fixture == .restorationLocal || fixture == .deletionConflict || fixture == .reverseConflict {
            let entry = syntheticDrink(for: .first)
            // Identical captured drink facts are intentional: independent logs must remain separate.
            return DrinkEntry(id: UUID(uuidString: fixture == .restorationLocal
                ? "17600000-0000-0000-0000-000000000003" : fixture == .deletionConflict
                    ? "17600000-0000-0000-0000-000000000004" : "17600000-0000-0000-0000-000000000005")!,
                amount: entry.amount, date: entry.date, createdAt: entry.createdAt,
                updatedAt: entry.updatedAt, source: entry.source, catalogueSnapshot: entry.catalogueSnapshot)
        }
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
        eventMonitor.start()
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
        eventMonitor.start()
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

    /// Opens the separate receiver without replacing any existing diagnostic database.
    /// - Parameter create: True reserves a new directory; false requires a previous receiver.
    /// - Returns: A retained cloud-enabled receiver. Local opening does not confirm restoration.
    /// - Throws: Existing/missing receiver, exclusion, filesystem or model-container errors.
    static func openRestorationStore(create: Bool) throws -> ModelContainer {
        eventMonitor.start()
        try initialization.beginOpening()
        let base = try FileManager.default.url(for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true)
        let url = try reserveRestorationURL(in: base, create: create)
        let configuration = ModelConfiguration("CloudKitRestorationDiagnostic",
            schema: Schema(SharedHistorySchema.models), url: url,
            allowsSave: true, cloudKitDatabase: .private(containerIdentifier))
        let container = try ModelContainer(for: Schema(SharedHistorySchema.models), configurations: configuration)
        wateredLog("CloudKit restoration receiver opened; import unverified.")
        return container
    }

    /// Reserves a fixed diagnostic directory; a failed opening is resumed, never silently reset.
    /// - Parameters:
    ///   - base: Application Support, or a test-owned temporary directory.
    ///   - create: Whether this must be a fresh receiver rather than a resume.
    /// - Returns: The receiver's synthetic database URL.
    /// - Throws: Existing/missing receiver or directory creation errors.
    static func reserveRestorationURL(in base: URL, create: Bool) throws -> URL {
        let directory = base.appendingPathComponent("CloudKitRestorationDiagnostic-v1", isDirectory: true)
        let exists = FileManager.default.fileExists(atPath: directory.path)
        if create {
            guard !exists else { throw Failure.restorationAlreadyExists }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        } else {
            guard exists else { throw Failure.restorationMissing }
        }
        return directory.appendingPathComponent("synthetic.store")
    }

    /// Saves an independent local log and checks whether restoration has yet to deliver either fixture.
    /// - Parameter container: The separate restoration receiver, never personal history.
    /// - Returns: True only when both original fixtures were absent before a new local insertion.
    /// - Throws: Verification or save errors; absence is not interpreted as deletion.
    static func saveRestorationLocalDrink(in container: ModelContainer) throws -> Bool {
        let firstPresent = try verifyReceivedDrink(in: container, fixture: .first)
        let offlinePresent = try verifyReceivedDrink(in: container, fixture: .offline)
        let inserted = try saveSyntheticDrink(in: container, fixture: .restorationLocal)
        wateredLog("CloudKit restoration local save checked; convergence unverified.")
        return !firstPresent && !offlinePresent && inserted
    }

    /// Verifies each expected identity exactly once with unchanged captured facts.
    /// - Parameter container: The synthetic receiver or original diagnostic store.
    /// - Returns: False until every expected fixture is present.
    /// - Throws: Duplicate, changed, deleted or unreadable fixture errors.
    static func verifyRestoration(in container: ModelContainer) throws -> Bool {
        var complete = true
        for fixture in [Fixture.first, .offline, .restorationLocal] {
            if try !verifyReceivedDrink(in: container, fixture: fixture) { complete = false }
        }
        return complete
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

/// Independent sixth/seventh fixtures; never changes the original five identities.
@MainActor
enum CloudKitHealthFixtures {
    enum Kind: String { case deletion, arrival }
    static let deletionDate = Date(timeIntervalSince1970: 1700000300)

    static func drink(_ kind: Kind) -> DrinkEntry {
        let source = CloudKitDevelopmentDiagnostic.syntheticDrink(for: .offline)
        return DrinkEntry(id: UUID(uuidString: kind == .deletion
            ? "17600000-0000-0000-0000-000000000006" : "17600000-0000-0000-0000-000000000007")!,
            amount: source.amount, date: source.date, createdAt: source.createdAt,
            updatedAt: source.updatedAt, source: source.source, catalogueSnapshot: source.catalogueSnapshot)
    }

    /// Opens a separate receiver/writer database, explicitly selecting the Development-signed container.
    /// - Throws: Opening/exclusion/filesystem errors. Existing databases are never reset.
    static func open() throws -> ModelContainer {
        try CloudKitDevelopmentDiagnostic.initialization.beginOpening()
        let directory = try directory()
        let schema = Schema(SharedHistorySchema.models)
        return try ModelContainer(for: schema, configurations: ModelConfiguration("CloudKitHealthDiagnostic",
            schema: schema, url: directory.appendingPathComponent("history.store"),
            cloudKitDatabase: .private(CloudKitDevelopmentDiagnostic.containerIdentifier)))
    }

    static func directory() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true)
        let folder = base.appendingPathComponent("CloudKitHealthDiagnostic-v1", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Reads one exact fixture including its optional fixed deletion marker.
    /// - Returns: Nil for absence; otherwise the validated marker state.
    /// - Throws: Fetch, duplicate or unexpected-fact errors. No state is changed.
    static func state(_ kind: Kind, in history: ModelContainer) throws -> Bool? {
        let expected = drink(kind)
        let id = expected.id
        let rows = try ModelContext(history).fetch(FetchDescriptor<PersistentDrinkEntry>(predicate: #Predicate { $0.id == id }))
        guard !rows.isEmpty else { return nil }
        guard rows.count == 1 else { throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed }
        let row = rows[0]
        // Mapping normally hides deleted rows, so compare the captured fields without mutating storage.
        let copy = PersistentDrinkEntry(copying: row)
        copy.deletedAt = nil
        guard let actual = copy.drinkEntry(), actual.id == expected.id, actual.amount.value == expected.amount.value,
              actual.amount.unit == expected.amount.unit, actual.date == expected.date,
              actual.createdAt == expected.createdAt, actual.updatedAt == expected.updatedAt,
              actual.source == expected.source, actual.catalogueSnapshot == expected.catalogueSnapshot,
              row.deletedAt == nil || (kind == .deletion && row.deletedAt == deletionDate) else {
            throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed
        }
        return row.deletedAt != nil
    }

    /// Saves only a new fixture; refuses to recreate a retained deletion marker.
    /// - Parameters:
    ///   - kind: Sixth deletion or seventh arrival identity.
    ///   - history: Isolated diagnostic history, never a personal store.
    /// - Throws: Fetch, fixture validation or save errors; no success is reported on failure.
    static func create(_ kind: Kind, in history: ModelContainer) throws {
        if let deleted = try state(kind, in: history) {
            guard !deleted else { throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed }
            return
        }
        let context = ModelContext(history)
        context.insert(PersistentDrinkEntry(drinkEntry: drink(kind)))
        try context.save()
        wateredLog("CloudKit Health fixture saved locally; delivery unverified.")
    }

    /// Persists the sixth fixture's marker without physically removing any row.
    /// - Parameter history: Isolated diagnostic history containing the exact original fixture.
    /// - Throws: Missing/invalid fixture, fetch or save errors.
    static func markDeleted(in history: ModelContainer) throws {
        guard let deleted = try state(.deletion, in: history) else {
            throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed
        }
        if deleted { return }
        let id = drink(.deletion).id
        let context = ModelContext(history)
        guard let row = try context.fetch(FetchDescriptor<PersistentDrinkEntry>(predicate: #Predicate { $0.id == id })).first else {
            throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed
        }
        row.deletedAt = deletionDate
        try context.save()
        wateredLog("CloudKit Health deletion marker saved locally; delivery unverified.")
    }
}

/// Explicit eighth/ninth/tenth identities only. Measures native field convergence; never resolves conflicts itself.
@MainActor
enum CloudKitRetainedMarkerDiagnostic {
    enum Scenario {
        case markerFirst, editFirst, editFirstRestart
        var id: UUID {
            let value: String
            switch self {
            case .markerFirst: value = "17600000-0000-0000-0000-000000000008"
            case .editFirst: value = "17600000-0000-0000-0000-000000000009"
            case .editFirstRestart: value = "17600000-0000-0000-0000-000000000010"
            }
            return UUID(uuidString: value)!
        }
    }

    static let id = Scenario.markerFirst.id
    static let markerDate = Date(timeIntervalSince1970: 1700000400)
    static let editDate = Date(timeIntervalSince1970: 1700000500)
    enum State: Equatable {
        case absent, original, edited, markedOriginal, markedEdited
        var message: String {
            switch self {
            case .absent: "Eighth fixture absent locally. No convergence confirmed."
            case .original: "Original eighth fixture matches exactly once; marker absent."
            case .edited: "Edited eighth fixture matches exactly once; marker absent. If deletion was confirmed, this may be delayed convergence or resurrection."
            case .markedOriginal: "Eighth marker retained; original timestamp; exactly one row. Stale edit not observed here."
            case .markedEdited: "Eighth marker retained with stale edited timestamp; exactly one row. Compare both devices and cloud."
            }
        }
    }
    enum Action { case create, mark, edit }

    static var drink: DrinkEntry { drink(for: .markerFirst) }

    static func drink(for scenario: Scenario) -> DrinkEntry {
        let entry = CloudKitHealthFixtures.drink(.arrival)
        return DrinkEntry(id: scenario.id, amount: entry.amount, date: entry.date,
            createdAt: entry.createdAt, updatedAt: entry.updatedAt, source: entry.source,
            catalogueSnapshot: entry.catalogueSnapshot)
    }

    /// Reads marker and edit independently; a marker-free edit never counts as successful deletion.
    /// - Parameters:
    ///   - history: Explicitly opened synthetic history.
    ///   - scenario: Explicit eighth, ninth or fresh tenth identity.
    /// - Returns: Validated local state, including absence.
    /// - Throws: Duplicate, unexpected facts/marker/timestamp or fetch errors.
    static func state(in history: ModelContainer, scenario: Scenario = .markerFirst) throws -> State {
        try state(rows: rows(in: ModelContext(history), scenario: scenario), scenario: scenario)
    }

    private static func rows(in context: ModelContext, scenario: Scenario) throws -> [PersistentDrinkEntry] {
        let identity = scenario.id
        return try context.fetch(FetchDescriptor<PersistentDrinkEntry>(predicate: #Predicate { $0.id == identity }))
    }

    private static func state(rows: [PersistentDrinkEntry], scenario: Scenario) throws -> State {
        guard !rows.isEmpty else { return .absent }
        guard rows.count == 1 else { throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed }
        let row = rows[0]
        let copy = PersistentDrinkEntry(copying: row)
        copy.deletedAt = nil
        let expected = drink(for: scenario)
        guard let actual = copy.drinkEntry(), actual.id == scenario.id,
              actual.amount.value == expected.amount.value, actual.amount.unit == expected.amount.unit,
              actual.date == expected.date, actual.createdAt == expected.createdAt,
              actual.source == expected.source, actual.catalogueSnapshot == expected.catalogueSnapshot,
              actual.updatedAt == expected.updatedAt || actual.updatedAt == editDate,
              row.deletedAt == nil || row.deletedAt == markerDate else {
            throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed
        }
        if row.deletedAt != nil { return actual.updatedAt == editDate ? .markedEdited : .markedOriginal }
        return actual.updatedAt == editDate ? .edited : .original
    }

    /// Mutates only the selected fixture, preserving the marker during all stale-edit actions.
    /// - Parameters:
    ///   - action: Setup, retained deletion or timestamp-only stale edit.
    ///   - history: Synthetic store; never personal history.
    ///   - scenario: Selects one identity; existing eighth-fixture callers retain their behavior.
    ///   - beforeSave: Test-only failure injection before the durable commit.
    /// - Throws: Invalid precondition, fetch or save errors; mutations roll back on failure.
    /// - Important: Edit requires an unmarked original on this device. It never clears a marker,
    ///   reinserts a missing row or repairs a conflict. Create refuses all post-original states.
    static func perform(_ action: Action, in history: ModelContainer,
                        scenario: Scenario = .markerFirst,
                        beforeSave: () throws -> Void = {}) throws {
        let context = ModelContext(history)
        context.autosaveEnabled = false
        let rows = try rows(in: context, scenario: scenario)
        let current = try state(rows: rows, scenario: scenario)
        switch action {
        case .create: wateredLog("CloudKit retained-marker create action requested.")
        case .mark: wateredLog("CloudKit retained-marker mark action requested.")
        case .edit: wateredLog("CloudKit retained-marker edit action requested.")
        }
        switch action {
        case .create:
            if current == .original { return }
            guard current == .absent else { throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed }
            context.insert(PersistentDrinkEntry(drinkEntry: drink(for: scenario)))
        case .mark:
            if current == .markedOriginal || current == .markedEdited { return }
            guard current == .original else { throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed }
            rows[0].deletedAt = markerDate
        case .edit:
            if current == .edited { return }
            guard current == .original else { throw CloudKitDevelopmentDiagnostic.Failure.verificationFailed }
            rows[0].updatedAt = editDate
        }
        do {
            try beforeSave()
            try context.save()
            wateredLog("CloudKit retained-marker fixture mutation saved locally; convergence unverified.")
        } catch {
            context.rollback()
            throw error
        }
    }
}

/// Observes process-wide native events after an explicit diagnostic action, before store opening.
/// SwiftData does not expose its backing CloudKit container here, so these events are not
/// attributed to a particular store or fixture. No payloads, identifiers or error text are logged.
@MainActor
final class CloudKitDiagnosticEventMonitor {
    private let center: NotificationCenter
    private let log: @Sendable (String) -> Void
    private var token: NSObjectProtocol?

    /// Creates an inert observer; tests inject a private notification center and log sink.
    init(center: NotificationCenter = .default, log: @escaping @Sendable (String) -> Void = { wateredLog($0) }) {
        self.center = center
        self.log = log
    }

    /// Registers once per monitor. Retained for the process lifetime by the diagnostic owner.
    /// Registration neither opens a store nor requests sync or historical events.
    func start() {
        guard token == nil else { return }
        let log = log
        token = center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil, queue: nil) { notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else {
                log("CloudKit diagnostic event notification missing event metadata.")
                return
            }
            log(CloudKitDiagnosticEventSummary.message(type: event.type,
                ended: event.endDate != nil, succeeded: event.succeeded))
            if let error = event.error { log(CloudKitDiagnosticEventSummary.errorMessage(error)) }
        }
        log("CloudKit diagnostic event observer active; process-wide events, not fixture delivery proof.")
    }

    /// Removes only this observer; does not stop CloudKit operations or change storage.
    func stop() {
        guard let token else { return }
        center.removeObserver(token)
        self.token = nil
    }
}

/// Fixed diagnostic vocabulary; never formats framework descriptions or userInfo payloads.
nonisolated enum CloudKitDiagnosticEventSummary {
    static func message(type: NSPersistentCloudKitContainer.EventType, ended: Bool, succeeded: Bool) -> String {
        switch (type, ended, succeeded) {
        case (.setup, false, _): "CloudKit diagnostic setup started."
        case (.setup, true, true): "CloudKit diagnostic setup completed successfully."
        case (.setup, true, false): "CloudKit diagnostic setup completed unsuccessfully."
        case (.import, false, _): "CloudKit diagnostic import started."
        case (.import, true, true): "CloudKit diagnostic import completed successfully."
        case (.import, true, false): "CloudKit diagnostic import completed unsuccessfully."
        case (.export, false, _): "CloudKit diagnostic export started."
        case (.export, true, true): "CloudKit diagnostic export completed successfully."
        case (.export, true, false): "CloudKit diagnostic export completed unsuccessfully."
        default: "CloudKit diagnostic event has an unknown type."
        }
    }

    /// Classifies the error or a bounded chain of underlying errors without logging their contents.
    /// - Parameter error: Framework event error, potentially wrapping a CloudKit error.
    /// - Returns: A fixed category; partial failures deliberately omit per-record details.
    static func errorMessage(_ error: Error) -> String {
        var current = error as NSError
        for _ in 0..<4 {
            if current.domain == CKErrorDomain {
                switch CKError.Code(rawValue: current.code) {
                case .networkUnavailable, .networkFailure: return "CloudKit diagnostic error: network."
                case .notAuthenticated: return "CloudKit diagnostic error: account unavailable."
                case .quotaExceeded: return "CloudKit diagnostic error: quota."
                case .requestRateLimited, .serviceUnavailable, .zoneBusy: return "CloudKit diagnostic error: service retry."
                case .partialFailure: return "CloudKit diagnostic error: partial failure; record details omitted."
                case .serverRecordChanged: return "CloudKit diagnostic error: server record changed."
                case .unknownItem: return "CloudKit diagnostic error: unknown item."
                case .permissionFailure: return "CloudKit diagnostic error: permission."
                case .operationCancelled: return "CloudKit diagnostic error: cancelled."
                default: return "CloudKit diagnostic error: other CloudKit error."
                }
            }
            guard let underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError else { break }
            current = underlying
        }
        return "CloudKit diagnostic error: unclassified framework error; details omitted."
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
