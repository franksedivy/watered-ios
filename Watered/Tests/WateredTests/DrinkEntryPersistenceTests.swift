//
//  DrinkEntryPersistenceTests.swift
//  Watered
//
//  Created by Frank Sedivy on 04/10/2026.
//
import Foundation
import SwiftData
import Testing
@testable import Watered

@MainActor
struct DrinkEntryPersistenceTests {
    // GIVEN Mineral water saved before its removal,
    // WHEN history is loaded with the new catalogue,
    // THEN its captured facts survive while it cannot appear in new-drink shortcuts.
    @Test func removedMineralWaterRemainsInSavedHistoryButNotRecents() throws {
        let container = try ModelContainer(
            for: PersistentDrinkEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let snapshot = DrinkCatalogueSnapshot(
            drinkID: "mineral-water",
            drinkName: "Mineral water",
            caffeineVariant: .regular,
            shotCount: nil,
            hydrationContribution: 330,
            caffeineAmount: 0,
            catalogueVersion: "development-2",
            calculationVersion: "1",
            catalogueSchemaVersion: 1
        )
        let entry = DrinkEntry(
            amount: DrinkAmount(value: 330, unit: .milliliters),
            date: Date(timeIntervalSince1970: 1000),
            catalogueSnapshot: snapshot
        )
        try DrinkEntryPersistence.save(entry, in: context)

        let records = try ModelContext(container).fetch(FetchDescriptor<PersistentDrinkEntry>())
        let restored = try #require(records.first?.drinkEntry())
        let catalogue = try DrinkCatalogueLoader().load()
        let store = WateredStore(entries: [restored])

        #expect(records.count == 1)
        #expect(restored.id == entry.id)
        #expect(restored.amount.value == 330)
        #expect(restored.amount.unit == .milliliters)
        #expect(restored.loggedAt == entry.loggedAt)
        #expect(restored.catalogueSnapshot == snapshot)
        #expect(catalogue.drink(withID: "mineral-water") == nil)
        #expect(store.entries.count == 1)
        #expect(store.recentDrinkOptions(in: catalogue).isEmpty)
    }
    
    // GIVEN an existing drink and a new decaf coffee with captured estimates,
    // WHEN the first coffee save rolls back and the same entry is retried,
    // THEN a fresh context reads the original drink and one intact coffee.
    @Test func failedSaveRollsBackAndRetryPreservesCapturedFacts() throws {
        let container = try ModelContainer(
            for: PersistentDrinkEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        context.autosaveEnabled = false

        let existingEntry = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 330, unit: .milliliters),
            date: Date(timeIntervalSince1970: 1000)
        )
        try DrinkEntryPersistence.save(existingEntry, in: context)

        let snapshot = DrinkCatalogueSnapshot(
            drinkID: "test-coffee",
            drinkName: "Test coffee",
            caffeineVariant: .decaf,
            shotCount: 2,
            hydrationContribution: 226.5,
            caffeineAmount: nil,
            catalogueVersion: "test-1",
            calculationVersion: "1",
            catalogueSchemaVersion: 1
        )
        let newEntry = DrinkEntry(
            amount: DrinkAmount(value: 250, unit: .milliliters),
            date: Date(timeIntervalSince1970: 2000),
            createdAt: Date(timeIntervalSince1970: 3000),
            updatedAt: Date(timeIntervalSince1970: 4000),
            catalogueSnapshot: snapshot
        )

        #expect(throws: CocoaError.self) {
            try DrinkEntryPersistence.save(
                newEntry,
                in: context,
                beforeSave: {
                    throw CocoaError(.fileWriteUnknown)
                }
            )
        }

        let currentRecords = try context.fetch(
            FetchDescriptor<PersistentDrinkEntry>()
        )
        #expect(currentRecords.count == 1)
        #expect(currentRecords.first?.id == existingEntry.id)
        #expect(context.hasChanges == false)

        let verificationContext = ModelContext(container)
        let savedRecords = try verificationContext.fetch(
            FetchDescriptor<PersistentDrinkEntry>()
        )
        #expect(savedRecords.count == 1)
        #expect(savedRecords.first?.id == existingEntry.id)

        try DrinkEntryPersistence.save(newEntry, in: context)
        #expect(!context.hasChanges)
        let reader = ModelContext(container)
        let rows = try reader.fetch(FetchDescriptor<PersistentDrinkEntry>())
        #expect(rows.count == 2)
        #expect(rows.contains { $0.id == existingEntry.id })
        let coffee = try #require(rows.first { $0.id == newEntry.id })
        #expect(coffee.catalogueDrinkID == "test-coffee")
        #expect(coffee.volumeValue == 250)
        #expect(coffee.unitID == "milliliters")
        #expect(coffee.loggedAt == newEntry.loggedAt)
        #expect(coffee.createdAt == newEntry.createdAt)
        #expect(coffee.updatedAt == newEntry.updatedAt)
        #expect(coffee.source == "manual")
        let restored = try #require(coffee.drinkEntry())
        #expect(restored.id == newEntry.id)
        #expect(restored.catalogueSnapshot == snapshot)
    }

    // MARK: - Deletion

    // GIVEN two saved drinks with identical values,
    // WHEN one is deleted,
    // THEN only its identifier is returned and the other drink remains saved.
    @Test func deletingOneDrinkPreservesIdenticalDrink() throws {
        let container = try ModelContainer(
            for: PersistentDrinkEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        context.autosaveEnabled = false

        let date = Date(timeIntervalSince1970: 1000)
        let firstEntry = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 330, unit: .milliliters),
            date: date
        )
        let secondEntry = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 330, unit: .milliliters),
            date: date
        )

        try DrinkEntryPersistence.save(firstEntry, in: context)
        try DrinkEntryPersistence.save(secondEntry, in: context)

        let records = try context.fetch(
            FetchDescriptor<PersistentDrinkEntry>()
        )
        let entryToDelete = try #require(records.first { record in
            record.id == firstEntry.id
        })

        let deletedIDs = try DrinkEntryPersistence.delete(
            [entryToDelete],
            in: context
        )

        #expect(deletedIDs == Set([firstEntry.id]))
        #expect(context.hasChanges == false)

        let verificationContext = ModelContext(container)
        let remainingRecords = try verificationContext.fetch(
            FetchDescriptor<PersistentDrinkEntry>()
        )

        #expect(remainingRecords.count == 1)
        #expect(remainingRecords.first?.id == secondEntry.id)
    }
    
    // GIVEN saved drinks and an unsaved unit preference,
    // WHEN all drinks are deleted,
    // THEN the drinks are removed and the settings change is saved.
    @Test func deletingAllDrinksPreservesPendingSettingsChange() throws {
        let container = try ModelContainer(
            for: PersistentDrinkEntry.self,
            PersistentAppSettings.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        context.autosaveEnabled = false

        let settings = PersistentAppSettings(
            appSettings: AppSettings.defaults(
                for: Locale(identifier: "en_GB")
            )
        )
        context.insert(settings)
        try context.save()

        let firstEntry = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 330, unit: .milliliters),
            date: Date(timeIntervalSince1970: 1000)
        )
        let secondEntry = DrinkEntryFixture.make(
            drinkID: "test-tea",
            drinkName: "Tea",
            hydrationRule: .ratio(0.99),
            amount: DrinkAmount(value: 250, unit: .milliliters),
            date: Date(timeIntervalSince1970: 2000)
        )
        try DrinkEntryPersistence.save(firstEntry, in: context)
        try DrinkEntryPersistence.save(secondEntry, in: context)

        settings.displayUnitID = LiquidUnit.usFluidOunces.persistenceIdentifier
        #expect(context.hasChanges)

        let records = try context.fetch(
            FetchDescriptor<PersistentDrinkEntry>()
        )
        let deletedIDs = try DrinkEntryPersistence.delete(records, in: context)

        #expect(deletedIDs == Set([firstEntry.id, secondEntry.id]))
        #expect(context.hasChanges == false)

        let verificationContext = ModelContext(container)
        let remainingDrinks = try verificationContext.fetch(
            FetchDescriptor<PersistentDrinkEntry>()
        )
        let savedSettings = try verificationContext.fetch(
            FetchDescriptor<PersistentAppSettings>()
        )

        #expect(remainingDrinks.isEmpty)
        #expect(savedSettings.count == 1)
        let savedPreference = try #require(savedSettings.first)
        #expect(
            savedPreference.displayUnitID ==
            LiquidUnit.usFluidOunces.persistenceIdentifier
        )
    }
    
    // GIVEN a saved drink and an unsaved unit preference,
    // WHEN deletion fails,
    // THEN the drink remains and the settings change is preserved.
    @Test func failedDeletionPreservesDrinkAndPendingSettingsChange() throws {
        let container = try ModelContainer(
            for: PersistentDrinkEntry.self,
            PersistentAppSettings.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        context.autosaveEnabled = false

        let settings = PersistentAppSettings(
            appSettings: AppSettings.defaults(
                for: Locale(identifier: "en_GB")
            )
        )
        context.insert(settings)
        try context.save()

        let entry = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 330, unit: .milliliters),
            date: Date(timeIntervalSince1970: 1000)
        )
        try DrinkEntryPersistence.save(entry, in: context)

        settings.displayUnitID = LiquidUnit.usFluidOunces.persistenceIdentifier
        #expect(context.hasChanges)

        let records = try context.fetch(
            FetchDescriptor<PersistentDrinkEntry>()
        )

        #expect(throws: CocoaError.self) {
            try DrinkEntryPersistence.delete(
                records,
                in: context,
                beforeSave: {
                    throw CocoaError(.fileWriteUnknown)
                }
            )
        }

        #expect(context.hasChanges == false)
        let currentRecords = try context.fetch(
            FetchDescriptor<PersistentDrinkEntry>()
        )
        #expect(currentRecords.count == 1)
        #expect(currentRecords.first?.id == entry.id)

        let verificationContext = ModelContext(container)
        let savedDrinks = try verificationContext.fetch(
            FetchDescriptor<PersistentDrinkEntry>()
        )
        let savedSettings = try verificationContext.fetch(
            FetchDescriptor<PersistentAppSettings>()
        )

        #expect(savedDrinks.count == 1)
        #expect(savedDrinks.first?.id == entry.id)
        #expect(savedSettings.count == 1)
        let savedPreference = try #require(savedSettings.first)
        #expect(
            savedPreference.displayUnitID ==
            LiquidUnit.usFluidOunces.persistenceIdentifier
        )
    }
    
    // GIVEN an unsaved unit preference and no drinks to delete,
    // WHEN deletion is requested,
    // THEN no IDs are returned and the pending edit remains unsaved.
    @Test func deletingNoDrinksLeavesPendingChangesUntouched() throws {
        let container = try ModelContainer(
            for: PersistentDrinkEntry.self,
            PersistentAppSettings.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        context.autosaveEnabled = false

        let settings = PersistentAppSettings(
            appSettings: AppSettings.defaults(
                for: Locale(identifier: "en_GB")
            )
        )
        context.insert(settings)
        try context.save()

        settings.displayUnitID = LiquidUnit.usFluidOunces.persistenceIdentifier
        #expect(context.hasChanges)

        var callbackWasCalled = false
        let deletedIDs = try DrinkEntryPersistence.delete(
            [],
            in: context,
            beforeSave: {
                callbackWasCalled = true
            }
        )

        #expect(deletedIDs.isEmpty)
        #expect(callbackWasCalled == false)
        #expect(context.hasChanges)
        #expect(
            settings.displayUnitID ==
            LiquidUnit.usFluidOunces.persistenceIdentifier
        )

        let verificationContext = ModelContext(container)
        let savedSettings = try verificationContext.fetch(
            FetchDescriptor<PersistentAppSettings>()
        )
        #expect(savedSettings.count == 1)

        let savedPreference = try #require(savedSettings.first)
        #expect(
            savedPreference.displayUnitID ==
            LiquidUnit.milliliters.persistenceIdentifier
        )
    }
}
