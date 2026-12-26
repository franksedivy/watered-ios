import Foundation
import SwiftData
import Testing
@testable import Watered

@MainActor
struct WatchDrinkAvailabilityTests {
    @Test func legacySettingsUseDefaultsAndCopiesPreserveSelection() throws {
        let row = PersistentAppSettings(displayUnitID: "milliliters", dailyGoalValue: 2000, dailyGoalUnitID: "milliliters")
        #expect(row.watchDrinkIDs == ["still-water", "energy-drink", "sports-drink", "electrolyte-drink"])
        row.watchDrinkSelection = "fruit-juice\nfuture-drink"
        let copy = PersistentAppSettings(copying: row)
        #expect(copy.appSettings()?.watchDrinkIDs == ["still-water", "fruit-juice", "future-drink"])
    }

    @Test func savedSelectionSurvivesReopeningAndIsAvailableToWatchOffline() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let schema = Schema(SharedHistorySchema.models)
        let configuration = ModelConfiguration(schema: schema, url: url.appendingPathComponent("history.store"), cloudKitDatabase: .none)
        func save() throws {
            let container = try ModelContainer(for: schema, configurations: configuration)
            let row = try AppSettingsPersistence.loadOrCreate(defaults: .defaults(), in: container.mainContext)
            let drink = DrinkEntry(amount: .init(value: 250, unit: .milliliters), date: Date(timeIntervalSince1970: 1000),
                catalogueSnapshot: .init(drinkID: "energy-drink", drinkName: "Captured energy drink", caffeineVariant: .regular,
                    shotCount: nil, hydrationContribution: 200, caffeineAmount: nil,
                    catalogueVersion: "captured", calculationVersion: "captured", catalogueSchemaVersion: 6))
            container.mainContext.insert(PersistentDrinkEntry(drinkEntry: drink))
            try container.mainContext.save()
            try AppSettingsPersistence.saveWatchDrinkIDs(["fruit-juice"], settings: row, in: container.mainContext)
            #expect(try container.mainContext.fetchCount(FetchDescriptor<PersistentHydrationGoalChange>()) == 1)
        }
        try save()
        let reopened = try ModelContainer(for: schema, configurations: configuration)
        let history = try WatchTodayHistory.load(from: reopened)
        #expect(history?.settings.watchDrinkIDs == ["still-water", "fruit-juice"])
        let saved = try #require(history?.entries.first)
        #expect(saved.catalogueSnapshot.drinkName == "Captured energy drink")
        #expect(saved.catalogueSnapshot.drinkID == "energy-drink")
        #expect(saved.catalogueSnapshot.hydrationContribution == 200)
        #expect(saved.catalogueSnapshot.caffeineAmount == nil)
    }

    @Test func tiedReplicaPreferencesResolveIndependentOfArrivalOrder() throws {
        let date = Date(timeIntervalSince1970: 1000)
        let first = PersistentAppSettings(displayUnitID: "milliliters", dailyGoalValue: 2000,
            dailyGoalUnitID: "milliliters", createdAt: date, updatedAt: date)
        let second = PersistentAppSettings(copying: first)
        first.watchDrinkSelection = "fruit-juice\nstill-water"
        second.watchDrinkSelection = "sports-drink\nstill-water"
        #expect(AppSettingsResolver.preferred(in: [first, second])?.watchDrinkIDs ==
                AppSettingsResolver.preferred(in: [second, first])?.watchDrinkIDs)
    }

    @Test func unchangedSelectionIsSilentAndOnlyCommittedChangesReportSuccess() throws {
        let container = try ModelContainer(for: Schema(SharedHistorySchema.models),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = container.mainContext
        let row = try AppSettingsPersistence.loadOrCreate(defaults: .defaults(), in: context)
        var events: [AppSettingsPersistence.WatchSelectionEvent] = []
        let choice = "synthetic-private-choice"
        func record(_ event: AppSettingsPersistence.WatchSelectionEvent) {
            #expect(!context.hasChanges)
            #expect(!event.rawValue.contains(choice))
            events.append(event)
        }

        try AppSettingsPersistence.saveWatchDrinkIDs(row.watchDrinkIDs.subtracting(["still-water"]),
            settings: row, in: context, log: record, beforeSave: { Issue.record("Unexpected no-op save") })
        #expect(events.isEmpty)
        try AppSettingsPersistence.saveWatchDrinkIDs([choice], settings: row, in: context,
            log: record, beforeSave: { #expect(events.isEmpty) })
        #expect(events == [.committed])
        let saved = try WatchTodayHistory.load(from: container)
        #expect(saved?.settings.watchDrinkIDs == ["still-water", choice])

        enum Failure: Error { case injected }
        #expect(throws: Failure.self) {
            try AppSettingsPersistence.saveWatchDrinkIDs([], settings: row, in: context,
                log: record, beforeSave: { throw Failure.injected })
        }
        #expect(events == [.committed, .rolledBack])
        #expect(row.watchDrinkIDs == ["still-water", choice])
    }

    @Test func failedSaveRestoresSelectionAndGoal() throws {
        enum Failure: Error { case injected }
        let container = try ModelContainer(for: Schema(SharedHistorySchema.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = container.mainContext
        let row = try AppSettingsPersistence.loadOrCreate(defaults: .defaults(), in: context)
        let originalGoal = row.dailyGoalValue
        #expect(throws: Failure.self) {
            try AppSettingsPersistence.saveWatchDrinkIDs(["cola"], settings: row, in: context, beforeSave: { throw Failure.injected })
        }
        #expect(row.watchDrinkIDs == AppSettings.defaultWatchDrinkIDs)
        #expect(row.dailyGoalValue == originalGoal)
        #expect(try context.fetchCount(FetchDescriptor<PersistentHydrationGoalChange>()) == 1)
    }
}
