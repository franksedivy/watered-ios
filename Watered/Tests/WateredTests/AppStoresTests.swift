import Foundation
import SwiftData
import Testing
@testable import Watered

/// Verifies one-time publication of separate stores using isolated on-disk legacy fixtures.
@MainActor
struct AppStoresTests {
    private enum Failure: Error { case interrupted }

    // MARK: - Store Migration

    /// Raw facts, duplicate preferences, goal history and local retry/consent survive the copy.
    @Test func copiesAllRecordKindsWithoutReinterpretingHistory() throws {
        try fixture { legacy, destination, id in
            let stores = try AppStores.open(legacyURL: legacy, directory: destination)
            let history = ModelContext(stores.history)
            let health = ModelContext(stores.health)
            let drink = try #require(history.fetch(FetchDescriptor<PersistentDrinkEntry>()).first)
            #expect(drink.id == id)
            #expect(drink.catalogueDrinkID == nil) // Deliberately incomplete historical snapshot.
            #expect(drink.catalogueDrinkName == "Original")
            #expect(drink.hydrationContribution == -52.5)
            #expect(drink.caffeineAmount == nil)
            #expect(drink.waterAmount == 100)
            #expect(drink.deletedAt == Date(timeIntervalSince1970: 3000))
            #expect(drink.createdAt == Date(timeIntervalSince1970: 1500))
            #expect(drink.updatedAt == Date(timeIntervalSince1970: 2000))
            #expect(drink.volumeValue == 175 && drink.unitID == "milliliters")
            #expect(drink.catalogueVersion == "original" && drink.calculationVersion == "original")
            #expect(drink.alcoholABV == 0.12 && drink.alcoholABVUpperBound == 0.14)
            let settings = try history.fetch(FetchDescriptor<PersistentAppSettings>())
            #expect(settings.count == 2)
            #expect(settings.allSatisfy { $0.dailyGoalValue == 80 && $0.dailyGoalUnitID == "imperialFluidOunces" })
            #expect(settings.filter(\.hasUserEdits).count == 1)
            let goal = try #require(history.fetch(FetchDescriptor<PersistentHydrationGoalChange>()).first)
            #expect(goal.id == id && goal.source == "legacy-unknown")
            #expect(goal.changedAt == Date(timeIntervalSince1970: 1000))
            let jobs = try health.fetch(FetchDescriptor<PersistentHealthExport>())
            #expect(jobs.count == 3)
            #expect(Set(jobs.map(\.status)) == ["pending", "inFlight", "succeeded"])
            #expect(jobs.allSatisfy { $0.payload == Data([1, 2, 3]) && $0.attemptCount == 4 && $0.mayHaveWritten })
            #expect(jobs.allSatisfy { $0.nextAttemptAt == Date(timeIntervalSince1970: 4000) && $0.failureCategory == "temporary" })
            #expect(jobs.allSatisfy { $0.policyVersion == "captured-policy" && $0.syncVersion == 7 })
            let consent = try #require(health.fetch(FetchDescriptor<PersistentHealthSyncPreference>()).first)
            #expect(consent.isEnabled && consent.enabledAt == Date(timeIntervalSince1970: 1000))
            #expect(Set(stores.history.schema.entities.map(\.name)) == ["PersistentDrinkEntry", "PersistentAppSettings", "PersistentHydrationGoalChange"])
            #expect(Set(stores.health.schema.entities.map(\.name)) == ["PersistentHealthExport", "PersistentHealthSyncPreference"])
            #expect(FileManager.default.fileExists(atPath: legacy.path))
        }
    }

    /// Interruptions never publish half a copy or mutate source data; another attempt succeeds.
    /// - Parameter stop: The durable checkpoint to interrupt.
    @Test(arguments: [AppStores.CopyCheckpoint.historySaved, .healthSaved, .beforePublish])
    func interruptedCopyRetriesFromOriginal(stop: AppStores.CopyCheckpoint) throws {
        try fixture { legacy, destination, _ in
            #expect(throws: Failure.self) {
                try AppStores.open(legacyURL: legacy, directory: destination) { checkpoint in
                    switch (stop, checkpoint) {
                    case (.historySaved, .historySaved), (.healthSaved, .healthSaved), (.beforePublish, .beforePublish):
                        throw Failure.interrupted
                    default: break
                    }
                }
            }
            #expect(!FileManager.default.fileExists(atPath: destination.path))
            let original = try legacyContainer(at: legacy)
            #expect(try ModelContext(original).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 1)
            #expect(try ModelContext(original).fetchCount(FetchDescriptor<PersistentHealthExport>()) == 3)
            let stores = try AppStores.open(legacyURL: legacy, directory: destination)
            #expect(try ModelContext(stores.history).fetchCount(FetchDescriptor<PersistentAppSettings>()) == 2)
        }
    }

    /// Subsequent opening uses the published stores even after the old fixture is removed.
    @Test func publishedStoresAreNeverRecopied() throws {
        try fixture { legacy, destination, _ in
            try removeCopiedSettings(legacy: legacy, destination: destination)
            try FileManager.default.removeItem(at: legacy)
            let stores = try AppStores.open(legacyURL: legacy, directory: destination)
            #expect(try ModelContext(stores.history).fetchCount(FetchDescriptor<PersistentAppSettings>()) == 0)
            #expect(!FileManager.default.fileExists(atPath: legacy.path))
        }
    }

    /// Missing published files fail visibly rather than recreate an empty database.
    @Test func incompletePublishedDirectoryFails() throws {
        try fixture { legacy, destination, _ in
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            #expect(throws: AppStores.OpenError.self) {
                try AppStores.open(legacyURL: legacy, directory: destination)
            }
            #expect(FileManager.default.fileExists(atPath: legacy.path))
        }
    }

    /// A first installation creates two local empty stores without manufacturing legacy data.
    @Test func firstInstallationHasNoLegacyStore() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacy = directory.appendingPathComponent("absent.store")
        let stores = try AppStores.open(legacyURL: legacy, directory: directory.appendingPathComponent("published"))
        #expect(try ModelContext(stores.history).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0)
        #expect(try ModelContext(stores.health).fetchCount(FetchDescriptor<PersistentHealthExport>()) == 0)
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
    }

    #if DEBUG
    @Test func isolatedLaunchKeepsHistoryInMemory() throws {
        #expect(AppStores.LaunchMode(isolated: true, cloud: true) == .isolated)
        #expect(AppStores.LaunchMode(isolated: false, cloud: false) == .local)
        #expect(AppStores.LaunchMode(isolated: false, cloud: true) == .development)
        let stores = try AppStores.inMemory()
        #expect(stores.history.configurations.allSatisfy { $0.isStoredInMemoryOnly })
        #expect(stores.health.configurations.allSatisfy { $0.isStoredInMemoryOnly })
    }
    #endif

    // MARK: - Debug Recovery

    #if DEBUG
    /// The explicit recovery preview joins local acknowledgements to separate history without writes.
    @Test func debugRecoveryReadsBothStores() throws {
        let stores = try AppStores.inMemory()
        let client = FakeHealthKitClient(statuses: [.water: .authorized])
        try HealthExportPersistence.setEnabled(true, in: ModelContext(stores.health))
        let entry = DrinkEntry(amount: .init(value: 200, unit: .milliliters), date: date,
            catalogueSnapshot: .init(drinkID: "fixture", drinkName: "Fixture", caffeineVariant: .regular,
                shotCount: nil, hydrationContribution: 170, caffeineAmount: nil,
                catalogueVersion: "original", calculationVersion: "original", catalogueSchemaVersion: 6,
                waterAmount: 170))
        _ = try SeparatedDrinkSave.save(entry, history: stores.history, health: stores.health, client: client)
        let local = ModelContext(stores.health)
        let job = try #require(local.fetch(FetchDescriptor<PersistentHealthExport>()).first)
        job.status = "succeeded"
        job.mayHaveWritten = true
        try local.save()
        let selection = try HealthRecoverySelectionReader.read(in: stores.health,
            interval: DateInterval(start: date, duration: 1), history: stores.history)
        #expect(selection.specifications.count == 1)
        #expect(selection.specifications.first?.entryID == entry.id)
        #expect(selection.excluded.isEmpty)
    }

    /// Existing isolated UI-test fixtures are copied into the same separate-store shape as the app.
    @Test func isolatedHealthFixtureKeepsLocalWork() throws {
        let legacy = try ModelContainer(for: PrimaryStoreConfiguration.schema,
            configurations: PrimaryStoreConfiguration.configuration(inMemory: true))
        try DebugHealthUITestClient(scenario: "cleanup").seed(in: ModelContext(legacy))
        let stores = try AppStores.inMemory(copying: legacy)
        #expect(try ModelContext(stores.history).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 1)
        let job = try #require(ModelContext(stores.health).fetch(FetchDescriptor<PersistentHealthExport>()).first)
        #expect(job.operation == "delete" && job.status == "authorizationBlocked")
    }
    #endif

    // MARK: - Store Fixtures

    /// Commits an edit to published storage and releases its container before the next opening.
    ///
    /// - Parameters:
    ///   - legacy: Original combined database that must remain untouched.
    ///   - destination: Published split-store directory whose settings are removed.
    /// - Throws: A store opening, fetch or save error.
    private func removeCopiedSettings(legacy: URL, destination: URL) throws {
        let stores = try AppStores.open(legacyURL: legacy, directory: destination)
        let context = ModelContext(stores.history)
        for row in try context.fetch(FetchDescriptor<PersistentAppSettings>()) { context.delete(row) }
        try context.save()
    }

    /// Opens the synthetic combined schema at an explicit URL; throws on store failure.
    ///
    /// - Parameter url: Location of the temporary pre-migration store.
    private func legacyContainer(at url: URL) throws -> ModelContainer {
        try ModelContainer(for: PrimaryStoreConfiguration.schema, configurations: ModelConfiguration(
            schema: PrimaryStoreConfiguration.schema, url: url, cloudKitDatabase: .none))
    }

    /// Runs a fixture against an original database and an unpublished destination.
    /// - Parameter operation: Assertions receiving source URL, destination directory and stable identity.
    /// - Throws: Setup or assertion errors; only the synthetic directory is removed afterward.
    private func fixture(_ operation: (URL, URL, UUID) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let legacy = folder.appendingPathComponent("original.store")
        let id = UUID()
        try seed(at: legacy, id: id)
        try operation(legacy, folder.appendingPathComponent("published"), id)
    }

    /// Seeds all entity kinds, including deliberately unreadable history and frozen retry state.
    /// - Parameters:
    ///   - url: Original synthetic database URL.
    ///   - id: Stable drink and goal-history identity.
    /// - Throws: Store initialization or saving errors.
    private func seed(at url: URL, id: UUID) throws {
        let container = try legacyContainer(at: url)
        let context = ModelContext(container)
        let entry = DrinkEntry(id: id, amount: .init(value: 175, unit: .milliliters),
            date: Date(timeIntervalSince1970: 1000), createdAt: Date(timeIntervalSince1970: 1500),
            updatedAt: Date(timeIntervalSince1970: 2000),
            catalogueSnapshot: .init(drinkID: "synthetic", drinkName: "Original", caffeineVariant: .regular,
                shotCount: 2, hydrationContribution: -52.5, caffeineAmount: nil,
                catalogueVersion: "original", calculationVersion: "original", catalogueSchemaVersion: 6,
                waterAmount: 100, alcoholABV: 0.12, alcoholABVUpperBound: 0.14))
        let drink = PersistentDrinkEntry(drinkEntry: entry)
        drink.catalogueDrinkID = nil
        drink.deletedAt = Date(timeIntervalSince1970: 3000)
        context.insert(drink)
        for edited in [false, true] {
            let settings = PersistentAppSettings(displayUnitID: "usFluidOunces", dailyGoalValue: 80,
                dailyGoalUnitID: "imperialFluidOunces", createdAt: date, updatedAt: date)
            settings.hasUserEdits = edited
            context.insert(settings)
        }
        let goal = PersistentHydrationGoalChange(change: HydrationGoalChange(id: id,
            goal: HydrationGoal(amount: DrinkAmount(value: 80, unit: .imperialFluidOunces)),
            changedAt: date, source: .manual))
        goal.source = "legacy-unknown"
        context.insert(goal)
        for (type, status) in zip(HealthWriteType.allCases, ["pending", "inFlight", "succeeded"]) {
            let job = PersistentHealthExport(entryID: id, type: type, payload: Data([1, 2, 3]))
            job.status = status
            job.operation = type == .water ? "delete" : "upload"
            job.attemptCount = 4
            job.mayHaveWritten = true
            job.nextAttemptAt = Date(timeIntervalSince1970: 4000)
            job.failureCategory = "temporary"
            job.policyVersion = "captured-policy"
            job.syncVersion = 7
            context.insert(job)
        }
        let consent = PersistentHealthSyncPreference()
        consent.isEnabled = true
        consent.enabledAt = date
        context.insert(consent)
        try context.save()
    }

    private var date: Date { Date(timeIntervalSince1970: 1000) }
}
