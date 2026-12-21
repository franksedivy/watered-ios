//
//  PersistentAppSettings.swift
//  Watered
//
//  Created by Frank Sedivy on 07/09/2026.
//

import Foundation
import SwiftData

// MARK: - Persistent App Settings
/// Stores settings as primitive values and stable unit identifiers.
/// Mapping restores the goal’s recorded value and unit without display-unit conversion;
/// unrecognised unit identifiers return nil. Saving belongs to AppSettingsPersistence.
@Model
final class PersistentAppSettings {
    // Schema fallbacks for native synchronization, not locale-dependent first-run choices.
    // Explicit initializer values and already stored preferences take precedence.
    var id: String = "appSettings"
    var displayUnitID: String = "milliliters"
    var dailyGoalValue: Double = 2700
    var dailyGoalUnitID: String = "milliliters"
    /// Nil preserves the agreed defaults for existing stores until the first selection edit.
    var watchDrinkSelection: String? = nil

    var watchDrinkIDs: Set<String> {
        guard let watchDrinkSelection else { return AppSettings.defaultWatchDrinkIDs }
        return Set(watchDrinkSelection.split(separator: "\n").map(String.init)).union(["still-water"])
    }

    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    /// Existing records are conservatively treated as saved preferences during upgrade.
    /// Only newly created first-run defaults set this to false; a committed edit sets it true.
    var hasUserEdits: Bool = true
    
    // MARK: - Initialisation

    /// Copies every stored field for the one-time store split, without remapping or saving.
    /// - Parameter record: The original persisted row, including incomplete or hidden facts.
    init(copying record: PersistentAppSettings) {
        self.watchDrinkSelection = record.watchDrinkSelection
        self.id = record.id
        self.displayUnitID = record.displayUnitID
        self.dailyGoalValue = record.dailyGoalValue
        self.dailyGoalUnitID = record.dailyGoalUnitID
        self.createdAt = record.createdAt
        self.updatedAt = record.updatedAt
        self.hasUserEdits = record.hasUserEdits
    }

    /// Constructs a settings record without inserting or saving it.
    ///
    /// - Parameters:
    ///   - id: The logical settings identifier; this is not a uniqueness constraint.
    ///   - displayUnitID: The explicitly selected display unit's stable identifier.
    ///   - dailyGoalValue: The recorded goal amount, independent of display units.
    ///   - dailyGoalUnitID: The recorded goal amount's stable unit identifier.
    ///   - createdAt: The original creation time.
    ///   - updatedAt: The most recent settings-edit time.
    init(
        id: String = "appSettings",
        displayUnitID: String,
        dailyGoalValue: Double,
        dailyGoalUnitID: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.displayUnitID = displayUnitID
        self.dailyGoalValue = dailyGoalValue
        self.dailyGoalUnitID = dailyGoalUnitID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    /// Constructs a record using the supplied settings, including locale-aware first-run choices.
    /// - Parameter appSettings: The resolved preferences to capture instead of schema fallbacks.
    convenience init(appSettings: AppSettings) {
        self.init(
            displayUnitID: appSettings.displayUnit.persistenceIdentifier,
            dailyGoalValue: appSettings.dailyHydrationGoal.amount.value,
            dailyGoalUnitID: appSettings.dailyHydrationGoal.amount.unit.persistenceIdentifier
        )
        watchDrinkSelection = appSettings.watchDrinkIDs.union(["still-water"]).sorted().joined(separator: "\n")
    }
    
    // MARK: - Settings Restoration

    /// Restores preferences without rewriting their recorded amounts or timestamps.
    /// - Returns: The recorded preferences, or nil if either unit identifier is unrecognised.
    func appSettings() -> AppSettings? {
        guard let displayUnit = LiquidUnit(persistenceIdentifier: displayUnitID),
              let dailyGoalUnit = LiquidUnit(persistenceIdentifier: dailyGoalUnitID)
        else {
            return nil
        }
        
        var settings = AppSettings(
            displayUnit: displayUnit,
            dailyHydrationGoal: HydrationGoal(
                amount: DrinkAmount(
                    value: dailyGoalValue,
                    unit: dailyGoalUnit
                )
            )
        )
        settings.watchDrinkIDs = watchDrinkIDs
        return settings
    }
}
