import Foundation
import SwiftData
import Testing
@testable import Watered

/// Exercises duplicate arrival, restoration, coherent goals and transactional user intent.
@MainActor
struct AppSettingsResolverTests {

    // MARK: - Record Selection

    /// Two untouched first-run records resolve identically in either arrival order.
    @Test func firstRunDuplicatesHaveStableSelection() {
        let first = record(value: 2700, edited: false, time: 100)
        let second = record(value: 2700, edited: false, time: 100, display: "usFluidOunces")
        #expect(AppSettingsResolver.preferred(in: [first, second]) === second)
        #expect(AppSettingsResolver.preferred(in: [second, first]) === second)
    }

    /// Restored saved choices beat newer defaults; selecting one record preserves its goal pair.
    @Test func restoredPreferencesBeatDefaultsInEveryArrivalOrder() {
        let defaults = record(value: 2700, edited: false, time: 300)
        let restored = record(value: 80, edited: true, time: 100, goalUnit: "imperialFluidOunces")
        let older = record(value: 3000, edited: true, time: 50)
        for order in permutations([defaults, restored, older]) {
            let result = AppSettingsResolver.preferred(in: order)
            #expect(result === restored)
            #expect(result?.dailyGoalValue == 80)
            #expect(result?.dailyGoalUnitID == "imperialFluidOunces")
        }
    }

    /// Concurrent edits with equal timestamps have a stable winner independent of fetch order.
    @Test func concurrentEditsUseStableWholeRecordTieBreaker() {
        let first = record(value: 75, edited: true, time: 100, goalUnit: "usFluidOunces")
        let second = record(value: 90, edited: true, time: 100, goalUnit: "imperialFluidOunces")
        for order in [[first, second], [second, first]] {
            #expect(AppSettingsResolver.preferred(in: order) === second)
        }
        #expect(first.dailyGoalUnitID == "usFluidOunces")
    }

    /// Invalid newer records never displace a usable preference or poison numeric ordering.
    @Test func invalidRecordsAreIgnored() {
        let valid = record(value: 2500, edited: true, time: 100)
        let invalid = record(value: .nan, edited: true, time: 500)
        let unknownUnit = record(value: 3000, edited: true, time: 600, goalUnit: "unknown")
        #expect(AppSettingsResolver.preferred(in: [invalid, valid, unknownUnit]) === valid)
        #expect(AppSettingsResolver.preferred(in: [invalid, unknownUnit]) == nil)
        #expect(AppSettingsResolver.preferred(in: []) == nil)
    }

    // MARK: - Edits and Rollback

    /// An edit committed before older restored preferences arrive keeps its explicit priority.
    /// - Throws: A synthetic store, fetch or save error.
    @Test func editDuringRestorationSurvivesLaterArrival() throws {
        let container = try container()
        let context = ModelContext(container)
        let local = try AppSettingsPersistence.loadOrCreate(
            defaults: AppSettings.defaults(for: Locale(identifier: "en_GB")),
            in: context, at: Date(timeIntervalSince1970: 100))
        #expect(!local.hasUserEdits)
        _ = try AppSettingsPersistence.saveGoal(
            HydrationGoal(amount: DrinkAmount(value: 85, unit: .imperialFluidOunces)),
            source: .manual, settings: local, in: context, at: Date(timeIntervalSince1970: 300))
        context.insert(record(value: 3000, edited: true, time: 200))
        context.insert(record(value: 2700, edited: false, time: 400))
        try context.save()
        let reader = ModelContext(container)
        let resolved = try AppSettingsPersistence.loadOrCreate(defaults: AppSettings.defaults(), in: reader)
        #expect(resolved.hasUserEdits)
        #expect(resolved.dailyGoalValue == 85)
        #expect(resolved.dailyGoalUnitID == "imperialFluidOunces")
        #expect(try reader.fetchCount(FetchDescriptor<PersistentHydrationGoalChange>()) == 2)
        #expect(try reader.fetchCount(FetchDescriptor<PersistentAppSettings>()) == 3)
    }

    /// Failed unit saves cannot promote untouched defaults; successful edits do not add goal history.
    /// - Throws: A synthetic store, fetch or save error.
    @Test func userIntentRollsBackWithFailedSave() throws {
        enum Failure: Error { case injected }
        let container = try container()
        let context = ModelContext(container)
        let local = try AppSettingsPersistence.loadOrCreate(
            defaults: AppSettings.defaults(for: Locale(identifier: "en_GB")), in: context)
        do {
            _ = try AppSettingsPersistence.saveDisplayUnit(.usFluidOunces, settings: local,
                in: context, beforeSave: { throw Failure.injected })
            Issue.record("Expected the injected failure")
        } catch Failure.injected {}
        #expect(!local.hasUserEdits)
        #expect(local.displayUnitID == "milliliters")
        _ = try AppSettingsPersistence.saveDisplayUnit(.usFluidOunces, settings: local, in: context)
        let saved = try #require(ModelContext(container).fetch(FetchDescriptor<PersistentAppSettings>()).first)
        #expect(saved.hasUserEdits)
        #expect(saved.displayUnitID == "usFluidOunces")
        #expect(try context.fetchCount(FetchDescriptor<PersistentHydrationGoalChange>()) == 1)
    }

    // MARK: - Fixtures

    /// Creates an isolated settings/history container; throws if SwiftData cannot initialize it.
    private func container() throws -> ModelContainer {
        try ModelContainer(for: PersistentAppSettings.self, PersistentHydrationGoalChange.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    /// Makes a synthetic record.
    /// - Parameters:
    ///   - value: The recorded goal amount.
    ///   - edited: Whether the record represents saved user preferences.
    ///   - time: The creation/edit timestamp in seconds since 1970.
    ///   - goalUnit: The goal amount's stable unit identifier.
    ///   - display: The separate display unit's stable identifier.
    /// - Returns: An unsaved record with explicit, deterministic facts.
    private func record(value: Double, edited: Bool, time: TimeInterval,
                        goalUnit: String = "milliliters", display: String = "milliliters") -> PersistentAppSettings {
        let row = PersistentAppSettings(displayUnitID: display, dailyGoalValue: value,
            dailyGoalUnitID: goalUnit, createdAt: Date(timeIntervalSince1970: time),
            updatedAt: Date(timeIntervalSince1970: time))
        row.hasUserEdits = edited
        return row
    }

    /// Enumerates the six arrival orders for a three-record fixture.
    /// - Parameter rows: Exactly three fixture records.
    /// - Returns: All possible arrival orders without modifying the records.
    private func permutations(_ rows: [PersistentAppSettings]) -> [[PersistentAppSettings]] {
        [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]].map {
            $0.map { rows[$0] }
        }
    }
}
