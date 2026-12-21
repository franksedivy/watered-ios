import Foundation
import SwiftData
import Testing
@testable import Watered

// MARK: - Legacy Schema

/// Retains the previous entity name and required fields with no declaration defaults.
private enum SettingsBeforeDefaults {
    @Model
    final class PersistentAppSettings {
        var id: String
        var displayUnitID: String
        var dailyGoalValue: Double
        var dailyGoalUnitID: String
        var createdAt: Date
        var updatedAt: Date

        /// Creates a synthetic non-default preference with distinct creation/edit timestamps.
        init() {
            id = "appSettings"
            displayUnitID = "usFluidOunces"
            dailyGoalValue = 80
            dailyGoalUnitID = "imperialFluidOunces"
            createdAt = Date(timeIntervalSince1970: 1000)
            updatedAt = Date(timeIntervalSince1970: 2000)
        }
    }
}

// MARK: - Settings Upgrade Tests

/// Checks schema fallbacks and a real disk upgrade without a custom migration or reset.
@MainActor
struct AppSettingsStoreUpgradeTests {
    /// Initializer defaults alone are insufficient: every required schema attribute needs a default.
    @Test func requiredSettingsAttributesHaveSchemaDefaults() throws {
        let entity = try #require(Schema([PersistentAppSettings.self]).entities.first)
        let attributes = entity.properties.compactMap { $0 as? Schema.Attribute }
        let requiredAttributes = attributes.filter { !$0.isOptional }
        #expect(requiredAttributes.count == 7)
        #expect(Set(attributes.filter(\.isOptional).map(\.name)) == ["watchDrinkSelection"])
        for attribute in requiredAttributes {
            #expect(attribute.defaultValue != nil, "Missing schema default: \(attribute.name)")
        }
    }

    /// Schema fallbacks must not override the application's locale-aware first-run preferences.
    ///
    /// - Parameter localeID: Locale used to exercise the first-run measurement system.
    @Test(arguments: ["en_US", "en_GB"])
    func explicitFirstRunPreferencesOverrideSchemaFallbacks(localeID: String) {
        let defaults = AppSettings.defaults(for: Locale(identifier: localeID))
        let record = PersistentAppSettings(appSettings: defaults)
        #expect(record.displayUnitID == defaults.displayUnit.persistenceIdentifier)
        #expect(record.dailyGoalValue == defaults.dailyHydrationGoal.amount.value)
        #expect(record.dailyGoalUnitID == defaults.dailyHydrationGoal.amount.unit.persistenceIdentifier)
    }

    /// Existing values/history survive automatic reopening, and subsequent edits remain durable.
    /// - Throws: A fixture I/O, store-opening, fetch or save error if the upgrade cannot complete.
    @Test func addingDefaultsPreservesSavedSettingsAndGoalHistory() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("settings.store")
        let historyID = UUID()
        try writeLegacyStore(at: url, historyID: historyID)
        try verifyUpgradeAndSaveEdit(at: url, historyID: historyID)

        let container = try currentContainer(at: url)
        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<PersistentAppSettings>())
        let row = try #require(rows.first)
        #expect(rows.count == 1)
        #expect(row.displayUnitID == "milliliters")
        #expect(row.dailyGoalValue == 80)
        #expect(row.dailyGoalUnitID == "imperialFluidOunces")
        #expect(row.createdAt == Date(timeIntervalSince1970: 1000))
        #expect(row.updatedAt == Date(timeIntervalSince1970: 3000))
        #expect(try context.fetchCount(FetchDescriptor<PersistentHydrationGoalChange>()) == 1)
    }

    // MARK: - Store Helpers

    /// Writes the previous schema to an isolated file and releases its container before upgrading.
    /// - Parameters:
    ///   - url: The synthetic store destination.
    ///   - historyID: The goal-history identity to preserve.
    /// - Throws: A SwiftData container or save error.
    private func writeLegacyStore(at url: URL, historyID: UUID) throws {
        let schema = Schema([SettingsBeforeDefaults.PersistentAppSettings.self, PersistentHydrationGoalChange.self])
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        let context = ModelContext(container)
        context.insert(SettingsBeforeDefaults.PersistentAppSettings())
        context.insert(PersistentHydrationGoalChange(change: HydrationGoalChange(
            id: historyID,
            goal: HydrationGoal(amount: DrinkAmount(value: 80, unit: .imperialFluidOunces)),
            changedAt: Date(timeIntervalSince1970: 2000), source: .manual)))
        try context.save()
    }

    /// Opens the new schema, checks original facts, then saves one display-unit edit.
    /// - Parameters:
    ///   - url: The previously written synthetic store.
    ///   - historyID: The original goal-history identity.
    /// - Throws: A SwiftData error or a failed required fixture lookup.
    private func verifyUpgradeAndSaveEdit(at url: URL, historyID: UUID) throws {
        let container = try currentContainer(at: url)
        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<PersistentAppSettings>())
        let row = try #require(rows.first)
        #expect(rows.count == 1)
        #expect(row.id == "appSettings")
        #expect(row.hasUserEdits)
        #expect(row.watchDrinkSelection == nil)
        #expect(row.watchDrinkIDs == AppSettings.defaultWatchDrinkIDs)
        #expect(row.displayUnitID == "usFluidOunces")
        #expect(row.dailyGoalValue == 80)
        #expect(row.dailyGoalUnitID == "imperialFluidOunces")
        #expect(row.createdAt == Date(timeIntervalSince1970: 1000))
        #expect(row.updatedAt == Date(timeIntervalSince1970: 2000))
        let history = try context.fetch(FetchDescriptor<PersistentHydrationGoalChange>())
        let goal = try #require(history.first)
        #expect(history.count == 1)
        #expect(goal.id == historyID)
        #expect(goal.goalValue == 80)
        #expect(goal.goalUnitID == "imperialFluidOunces")
        #expect(goal.changedAt == Date(timeIntervalSince1970: 2000))
        #expect(goal.source == "manual")
        row.displayUnitID = "milliliters"
        row.updatedAt = Date(timeIntervalSince1970: 3000)
        try context.save()
    }

    /// Opens the current settings/history schema at the same file without custom migration.
    /// - Parameter url: The isolated fixture's store URL.
    /// - Returns: A local-only container for the current model definitions.
    /// - Throws: A SwiftData error if automatic opening/upgrade fails.
    private func currentContainer(at url: URL) throws -> ModelContainer {
        let schema = Schema([PersistentAppSettings.self, PersistentHydrationGoalChange.self])
        return try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
    }
}
