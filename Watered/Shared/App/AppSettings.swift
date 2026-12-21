//
//  AppSettings.swift
//  Watered
//
//  Created by Frank Sedivy on 07/09/2026.
//

import Foundation

// MARK: - App Settings
/// Carries display units, the hydration goal and Watch availability independently of SwiftData.
nonisolated struct AppSettings {
    let displayUnit: LiquidUnit
    let dailyHydrationGoal: HydrationGoal
    
    /// Stable catalogue IDs; availability changes never alter captured drink facts.
    var watchDrinkIDs: Set<String> = Self.defaultWatchDrinkIDs

    static let defaultWatchDrinkIDs: Set<String> = [
        "still-water", "energy-drink", "sports-drink", "electrolyte-drink"
    ]

    // MARK: - Defaults
    /// Creates a 2700 ml goal with US fluid ounces for US measurement systems,
    /// otherwise milliliters. The supplied locale controls only the display unit.
    static func defaults(for locale: Locale = .current) -> AppSettings {
        let displayUnit: LiquidUnit
        
        switch locale.measurementSystem {
        case .us:
            displayUnit = .usFluidOunces
        default:
            displayUnit = .milliliters
        }
        
        return AppSettings(
            displayUnit: displayUnit,
            dailyHydrationGoal: HydrationGoal(
                amount: DrinkAmount(value: 2700, unit: .milliliters)
            )
        )
    }
}
