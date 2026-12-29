//
//  WateredTests.swift
//  WateredTests
//
//  Created by Frank Sedivy on 26/06/2026.
//

import Foundation
import SwiftData
import Testing
@testable import Watered

struct WateredTests {

    // MARK: - Hydration Goal History

    // GIVEN a committed goal change,
    // WHEN it is mapped into a persistent record and back,
    // THEN its identity, amount, unit, timestamp, and source are preserved.
    @MainActor
    @Test func persistentHydrationGoalChangePreservesRecordedValues() throws {
        let id = UUID()
        let changedAt = Date(timeIntervalSince1970: 1000)
        let change = HydrationGoalChange(
            id: id,
            goal: HydrationGoal(
                amount: DrinkAmount(value: 90, unit: .usFluidOunces)
            ),
            changedAt: changedAt,
            source: .manual
        )
        
        let storedChange = PersistentHydrationGoalChange(change: change)
        
        #expect(storedChange.id == id)
        #expect(storedChange.goalValue == 90)
        #expect(storedChange.goalUnitID == "usFluidOunces")
        #expect(storedChange.changedAt == changedAt)
        #expect(storedChange.source == "manual")
        
        let restoredChange = try #require(storedChange.hydrationGoalChange())
        
        #expect(restoredChange.id == id)
        #expect(restoredChange.goal.amount.value == 90)
        #expect(restoredChange.goal.amount.unit == .usFluidOunces)
        #expect(restoredChange.changedAt == changedAt)
        #expect(restoredChange.source == .manual)
    }
    
    // GIVEN a stored goal change with an unknown unit identifier,
    // WHEN the change is reconstructed,
    // THEN the mapper returns nil rather than interpreting the amount using a guessed unit.
    @MainActor
    @Test func persistentHydrationGoalChangesRejectsUnknownUnit() {
        let change = HydrationGoalChange(
            goal: HydrationGoal(
                amount: DrinkAmount(value: 2700, unit: .milliliters)
            ),
            changedAt: Date(timeIntervalSince1970: 1000),
            source: .manual
        )
        let storedChange = PersistentHydrationGoalChange(change: change)
        storedChange.goalUnitID = "uknown-unit"
        
        #expect(storedChange.hydrationGoalChange() == nil)
    }
    
    // GIVEN a stored goal change with an unknown source identifier,
    // WHEN the change is reconstructed,
    // THEN the mapper returns nil rather than incorrectly attributing the change.
    @MainActor
    @Test func persistentHydrationGoalChangeRejectsUnknownSource() {
        let change = HydrationGoalChange(
            goal: HydrationGoal(
                amount: DrinkAmount(value: 2700, unit: .milliliters)
            ),
            changedAt: Date(timeIntervalSince1970: 1000),
            source: .manual
        )
        let storedChange = PersistentHydrationGoalChange(change: change)
        storedChange.source = "unknown-source"
        
        #expect(storedChange.hydrationGoalChange() == nil)
    }
    
    // MARK: - App settings

    // GIVEN US, UK and metric locales,
    // WHEN first-run settings are created,
    // THEN only the US defaults to fluid ounces and all goals remain 2,700 ml.
    @Test(arguments: [("en_US", LiquidUnit.usFluidOunces), ("en_GB", .milliliters), ("es_ES", .milliliters)])
    func firstRunUnitsPreserveMetricGoal(localeID: String, expected: LiquidUnit) {
        let settings = AppSettings.defaults(for: Locale(identifier: localeID))
        #expect(settings.displayUnit == expected)
        #expect(settings.dailyHydrationGoal.amount.value == 2700)
        #expect(settings.dailyHydrationGoal.amount.unit == .milliliters)
    }

    // MARK: - Persistent settings

    // GIVEN a display unit and hydration goal in US fluid ounces,
    // WHEN a persistent settings row is created,
    // THEN it stores stable identifiers, the goal value and timestamps.
    @MainActor
    @Test func persistentAppSettingsStoresAppSettingsValues() {
        let appSettings = AppSettings(
            displayUnit: .usFluidOunces,
            dailyHydrationGoal: HydrationGoal(
                amount: DrinkAmount(value: 90, unit: .usFluidOunces)
            )
        )
        
        let persistentSettings = PersistentAppSettings(appSettings: appSettings)
        
        #expect(persistentSettings.id == "appSettings")
        #expect(persistentSettings.displayUnitID == "usFluidOunces")
        #expect(persistentSettings.dailyGoalValue == 90)
        #expect(persistentSettings.dailyGoalUnitID == "usFluidOunces")
        #expect(persistentSettings.createdAt <= Date())
        #expect(persistentSettings.updatedAt <= Date())
    }
    
    // GIVEN a saved goal and display unit in millilitres,
    // WHEN the row is restored,
    // THEN the app receives the original goal and display unit.
    @MainActor
    @Test func persistentAppSettingsCreatesAppSettingsFromStoredValues() throws {
        let persistentSettings = PersistentAppSettings(
            displayUnitID: "milliliters",
            dailyGoalValue: 2700,
            dailyGoalUnitID: "milliliters",
            createdAt: Date(timeIntervalSince1970: 1000),
            updatedAt: Date(timeIntervalSince1970: 2000)
        )
        
        let appSettings = try #require(persistentSettings.appSettings())
        
        #expect(appSettings.displayUnit == .milliliters)
        #expect(appSettings.dailyHydrationGoal.amount.value == 2700)
        #expect(appSettings.dailyHydrationGoal.amount.unit == .milliliters)
    }
    
    // GIVEN an unknown unit in either the display or goal field,
    // WHEN stored settings are read,
    // THEN restoration fails without substituting a default unit.
    @MainActor
    @Test(arguments: [("cups", "milliliters"), ("milliliters", "cups")])
    func unknownUnitPreventsRestoration(displayID: String, goalID: String) {
        let settings = PersistentAppSettings(
            displayUnitID: displayID, dailyGoalValue: 2700, dailyGoalUnitID: goalID
        )
        #expect(settings.appSettings() == nil)
    }
}
