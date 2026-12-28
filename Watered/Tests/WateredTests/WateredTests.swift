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
    //
    // GIVEN a committed goal change, when it is mapped into a persistent record and back,
    // THEN its identitiy, amount, unit, timestamp, and source are preserved.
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
    
    // GIVEN a stored goal change with an unknown unit identifier, when it is reconstructed,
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
    
    // GIVEN a stored goal change with an unknown source identifier, when it is reconstrcuted,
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
    
    // MARK: - AppSettings
    //
    // Given a US locale, when Watered creates first-run app settings, then the
    // display unit defaults to US fluid ounces.
    @Test func appSettingsDefaultsToUSFluidOuncesForUSLocale() {
        let settings = AppSettings.defaults(for: Locale(identifier: "en_US"))
        
        #expect(settings.displayUnit == .usFluidOunces)
        #expect(settings.dailyHydrationGoal.amount.value == 2700)
        #expect(settings.dailyHydrationGoal.amount.unit == .milliliters)
    }
    
    // Given a UK locale, when Watered creates first-run app settings, then the
    // display unit still defaults to milliliters rather than imperial fluid ounces.
    @Test func appSettingsDefaultsToMillilitersForUKLocale() {
        let settings = AppSettings.defaults(for: Locale(identifier: "en_GB"))
        
        #expect(settings.displayUnit == .milliliters)
        #expect(settings.dailyHydrationGoal.amount.value == 2700)
        #expect(settings.dailyHydrationGoal.amount.unit == .milliliters)
    }
    
    // Given a metric locale, when Watered creates first-run app settings, then the
    // display unit defaults to milliliters.
    @Test func appSettingsDefaultsToMillilitersForMetricLocale() {
        let settings = AppSettings.defaults(for: Locale(identifier: "es_ES"))
        
        #expect(settings.displayUnit == .milliliters)
        #expect(settings.dailyHydrationGoal.amount.value == 2700)
        #expect(settings.dailyHydrationGoal.amount.unit == .milliliters)
    }
    
    // MARK: - PersistentAppSettings
    //
    // Given app settings with a display unit and hydration goal, when persistent
    // settings are created, then SwiftData stores stable identifiers and values.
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
    
    // Given persistent settings with known stored identifiers, when they are
    // converted back to the app model, then Watered recreates matching settings.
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
    
    // Given persistent settings with an unknown display unit identifier, when they
    // are converted back to the app model, then Watered refuses to guess settings.
    @MainActor
    @Test func persistentAppSettingsReturnsNilForUnknownDisplayUnitID() {
        let persistentSettings = PersistentAppSettings(
            displayUnitID: "cups",
            dailyGoalValue: 2700,
            dailyGoalUnitID: "milliliters"
        )
        
        #expect(persistentSettings.appSettings() == nil)
    }
    
    // Given persistent settings with an unknown daily goal unit identifier, when
    // they are converted back to the app model, then Watered refuses to guess
    // settings.
    @MainActor
    @Test func persistentAppSettingsReturnsNilForUnknownDailyGoalUnitID() {
        let persistentSettings = PersistentAppSettings(
            displayUnitID: "milliliters",
            dailyGoalValue: 2700,
            dailyGoalUnitID: "cups"
        )
        
        #expect(persistentSettings.appSettings() == nil)
    }
}
