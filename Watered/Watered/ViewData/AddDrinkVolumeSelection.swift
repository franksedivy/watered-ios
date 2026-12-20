import Foundation

/// Retains the exact selected amount while preparing wheel values in the applied display unit.
nonisolated struct AddDrinkVolumeSelection: Equatable {
    private(set) var value: Double
    private(set) var unit: LiquidUnit
    /// Restored drafts and deliberately selected amounts must not be replaced by serving defaults.
    var canApplyServingDefault = true

    /// Uses a catalogue serving only while the amount is still an untouched default.
    mutating func applyServingDefault(_ millilitres: Double?) {
        guard canApplyServingDefault, let millilitres, millilitres.isFinite, millilitres > 0 else { return }
        value = millilitres
        unit = .milliliters
    }

    var amount: DrinkAmount { DrinkAmount(value: value, unit: unit) }

    /// Converts for display without changing the captured value/unit or rounding to label precision.
    func displayValue(in displayUnit: LiquidUnit) -> Double {
        if unit == displayUnit { return value }
        return amount.volume.converted(to: displayUnit.foundationUnit).value
    }

    /// Includes a converted, non-preset selection without snapping or rounding its value.
    func options(in displayUnit: LiquidUnit) -> [Double] {
        Array(Set(Self.presets(for: displayUnit) + [displayValue(in: displayUnit)])).sorted()
    }

    /// Ordered stops shared by the iPhone wheel and Watch Digital Crown.
    static func presets(for displayUnit: LiquidUnit) -> [Double] {
        switch displayUnit {
        case .milliliters: [150, 200, 250, 300, 330, 400, 500, 600, 750, 1000]
        case .usFluidOunces: [6, 8, 10, 12, 16, 20, 24, 32]
        case .imperialFluidOunces: [5, 8, 10, 12, 16, 20, 24, 32]
        }
    }

    /// Rounds presentation only: whole millilitres or up to three decimal places for ounces.
    /// Picker tags and saved amounts use the numeric selection, never this label text.
    func label(for displayedValue: Double, in displayUnit: LiquidUnit, locale: Locale = .current) -> String {
        VolumeFormatter(locale: locale).string(
            from: Measurement(value: displayedValue, unit: displayUnit.foundationUnit),
            displayedAs: displayUnit,
            fractionLength: displayUnit == .milliliters ? 0...0 : 0...3
        )
    }

    /// Only a deliberate change replaces the captured amount; display round-trips never do.
    /// Equality with the current converted value is a no-op, including serving-default eligibility.
    /// A different value is retained in the display unit and disables serving defaults.
    /// The caller supplies a valid picker value; this method does not validate numeric ranges.
    mutating func select(_ displayedValue: Double, displayedAs displayUnit: LiquidUnit) {
        guard displayedValue != displayValue(in: displayUnit) else { return }
        value = displayedValue
        unit = displayUnit
        canApplyServingDefault = false
    }

    static func defaultValue(for unit: LiquidUnit) -> Double {
        switch unit {
        case .milliliters: return 330
        case .usFluidOunces: return 12
        case .imperialFluidOunces: return 8
        }
    }
}
