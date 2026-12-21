import Foundation

/// Retains the exact selected amount while preparing wheel values in the applied display unit.
nonisolated struct AddDrinkVolumeSelection: Equatable {
    private(set) var value: Double
    private(set) var unit: LiquidUnit
    /// Restored drafts and deliberately selected amounts must not be replaced by serving defaults.
    var canApplyServingDefault = true

    /// Uses a catalogue serving only while the amount is still an untouched default.
    ///
    /// - Parameter millilitres: Suggested serving size. Nil, nonfinite and nonpositive values leave the selection unchanged.
    mutating func applyServingDefault(_ millilitres: Double?) {
        guard canApplyServingDefault, let millilitres, millilitres.isFinite, millilitres > 0 else { return }
        value = millilitres
        unit = .milliliters
    }

    var amount: DrinkAmount { DrinkAmount(value: value, unit: unit) }

    /// Converts for display without changing the captured value/unit or rounding to label precision.
    ///
    /// - Parameter displayUnit: Unit requested by the picker.
    /// - Returns: The unrounded value in the requested unit.
    func displayValue(in displayUnit: LiquidUnit) -> Double {
        if unit == displayUnit { return value }
        return amount.volume.converted(to: displayUnit.foundationUnit).value
    }

    /// Includes a converted, non-preset selection without snapping or rounding its value.
    ///
    /// - Parameter displayUnit: Unit shared by the presets and the converted selection.
    /// - Returns: Sorted, distinct picker values including the current amount.
    func options(in displayUnit: LiquidUnit) -> [Double] {
        Array(Set(Self.presets(for: displayUnit) + [displayValue(in: displayUnit)])).sorted()
    }

    /// Ordered stops shared by the iPhone wheel and Watch Digital Crown.
    ///
    /// - Parameter displayUnit: Determines the serving sizes, including distinct US and imperial ounce choices.
    /// - Returns: Ascending serving amounts in the selected unit.
    static func presets(for displayUnit: LiquidUnit) -> [Double] {
        switch displayUnit {
        case .milliliters: [150, 200, 250, 300, 330, 400, 500, 600, 750, 1000]
        case .usFluidOunces: [6, 8, 10, 12, 16, 20, 24, 32]
        case .imperialFluidOunces: [5, 8, 10, 12, 16, 20, 24, 32]
        }
    }

    /// Rounds presentation only: whole millilitres or up to three decimal places for ounces.
    /// Picker tags and saved amounts use the numeric selection, never this label text.
    ///
    /// - Parameters:
    ///   - displayedValue: Unrounded picker value already expressed in the display unit.
    ///   - displayUnit: Unit used for the suffix and decimal precision.
    ///   - locale: Locale used for numeric formatting.
    /// - Returns: A display label for the selected amount.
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
    ///
    /// - Parameters:
    ///   - displayedValue: Numeric picker selection before label rounding.
    ///   - displayUnit: Unit in which the user chose the value.
    mutating func select(_ displayedValue: Double, displayedAs displayUnit: LiquidUnit) {
        guard displayedValue != displayValue(in: displayUnit) else { return }
        value = displayedValue
        unit = displayUnit
        canApplyServingDefault = false
    }

    /// Supplies the initial iPhone picker value before a catalogue serving is applied.
    ///
    /// - Parameter unit: The picker’s display unit, including the specific ounce system.
    /// - Returns: The initial numeric amount in that unit.
    static func defaultValue(for unit: LiquidUnit) -> Double {
        switch unit {
        case .milliliters: return 330
        case .usFluidOunces: return 12
        case .imperialFluidOunces: return 8
        }
    }
}
