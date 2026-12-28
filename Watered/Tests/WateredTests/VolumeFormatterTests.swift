import Foundation
import Testing
@testable import Watered

@MainActor
struct VolumeFormatterTests {
    // MARK: - Volume conversion

    @Test func fluidOuncesUseDistinctMillilitreConversions() {
        let us = DrinkAmount(value: 1, unit: .usFluidOunces)
        let imperial = DrinkAmount(value: 1, unit: .imperialFluidOunces)
        #expect(abs(VolumeCalculation.baseValue(from: us.volume) - 29.5735) < 0.0001)
        #expect(abs(VolumeCalculation.baseValue(from: imperial.volume) - 28.4131) < 0.0001)
        let litre = Measurement(value: 1, unit: UnitVolume.liters)
        #expect(VolumeCalculation.baseValue(from: litre) == 1000)
    }

    // MARK: - Display precision

    @Test func wholeVolumeUsesTheSelectedUnit() {
        let formatter = VolumeFormatter(locale: Locale(identifier: "en_GB"))
        let litre = Measurement(value: 1000, unit: UnitVolume.milliliters)
        #expect(formatter.wholeNumberString(from: litre, displayedAs: .milliliters) == "1000 ml")
        #expect(formatter.wholeNumberString(from: litre, displayedAs: .usFluidOunces) == "34 US fl oz")
        #expect(formatter.wholeNumberString(from: litre, displayedAs: .imperialFluidOunces) == "35 fl oz")
    }

    // GIVEN an amount logged in imperial ounces, when its display unit changes,
    // THEN the number and unit are converted together without changing the source measurement.
    @Test(arguments: LiquidUnit.allCases)
    func preciseFormattingConvertsOriginalImperialAmount(unit: LiquidUnit) {
        let formatter = VolumeFormatter(locale: Locale(identifier: "en_GB"))
        let original = Measurement(value: 8, unit: UnitVolume.imperialFluidOunces)
        let expected: String
        switch unit {
        case .milliliters: expected = "227.305 ml"
        case .usFluidOunces: expected = "7.686 US fl oz"
        case .imperialFluidOunces: expected = "8 fl oz"
        }

        #expect(formatter.string(from: original, displayedAs: unit) == expected)
        #expect(original.value == 8)
        #expect(original.unit == .imperialFluidOunces)

        let saved = VolumeCalculation.baseValue(from: original)
        #expect(abs(saved - 227.3048) < 0.0001)
        let restored = VolumeCalculation.measurement(fromBaseValue: saved)
        #expect(restored.unit == .milliliters)
        #expect(restored.value == saved)
        #expect(formatter.string(from: restored, displayedAs: unit) == expected)
    }

    // GIVEN small positive and negative contributions, when fluid ounces are displayed,
    // THEN fractional precision preserves their sign and avoids whole-number zero rounding.
    @Test func preciseFormattingPreservesSmallContributions() {
        let formatter = VolumeFormatter(locale: Locale(identifier: "en_GB"))
        let positive = Measurement(value: 1, unit: UnitVolume.milliliters)
        let negative = Measurement(value: -1, unit: UnitVolume.milliliters)

        #expect(formatter.string(from: positive, displayedAs: .usFluidOunces) == "0.034 US fl oz")
        #expect(formatter.string(from: negative, displayedAs: .usFluidOunces) == "-0.034 US fl oz")
    }

    // GIVEN a known zero contribution, when any supported display unit is selected,
    // THEN zero remains a known numeric value rather than becoming unknown.
    @Test(arguments: LiquidUnit.allCases)
    func preciseFormattingPreservesKnownZero(unit: LiquidUnit) {
        let formatter = VolumeFormatter(locale: Locale(identifier: "en_GB"))
        let zero = Measurement(value: 0, unit: UnitVolume.milliliters)

        #expect(
            formatter.string(from: zero, displayedAs: unit)
                == formatter.wholeNumberString(from: zero, displayedAs: unit)
        )
    }

    // MARK: - Percentages

    // GIVEN fractional and negative contribution ratios across locales,
    // THEN contribution labels round down to one decimal while progress keeps its separate percentage formatting.
    @Test func contributionDisplayRoundsDownWithoutChangingProgressFormatting() {
        let formatter = ProgressFormatter()
        let locale = Locale(identifier: "en_US")
        for (ratio, expected) in [(0.906, "90.6%"), (0.981, "98.1%"), (0.994, "99.4%"), (0.90699, "90.6%"), (1.0, "100%"), (0.0, "0%"), (-0.3019, "-30.2%")] {
            #expect(formatter.contributionPercentageString(from: ratio, locale: locale) == expected)
        }
        #expect(formatter.contributionPercentageString(from: 0.90699, locale: Locale(identifier: "de_DE")).contains("90,6"))
        #expect(formatter.percentageString(from: 0.25) == "25%")
        #expect(formatter.percentageString(from: 0.90499) == "90%")
        #expect(formatter.percentageString(from: 0.905) == "91%")
        #expect(formatter.percentageString(from: 0.90699) == "91%")
    }
}
