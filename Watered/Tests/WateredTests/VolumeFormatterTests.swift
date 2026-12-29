import Foundation
import Testing
@testable import Watered

@MainActor
struct VolumeFormatterTests {
    // MARK: - Volume conversion

    // GIVEN one US fluid ounce, one imperial fluid ounce and one litre,
    // WHEN each volume is converted to millilitres,
    // THEN the results are 29.5735, 28.4131 and 1,000 respectively.
    @Test func fluidOuncesUseDistinctMillilitreConversions() {
        let us = DrinkAmount(value: 1, unit: .usFluidOunces)
        let imperial = DrinkAmount(value: 1, unit: .imperialFluidOunces)
        #expect(abs(VolumeCalculation.baseValue(from: us.volume) - 29.5735) < 0.0001)
        #expect(abs(VolumeCalculation.baseValue(from: imperial.volume) - 28.4131) < 0.0001)
        let litre = Measurement(value: 1, unit: UnitVolume.liters)
        #expect(VolumeCalculation.baseValue(from: litre) == 1000)
    }

    // MARK: - Display precision

    // GIVEN one litre of liquid,
    // WHEN the formatter displays whole numbers in each supported unit,
    // THEN it shows 1000 ml, 34 US fl oz or 35 fl oz.
    @Test func wholeVolumeUsesTheSelectedUnit() {
        let formatter = VolumeFormatter(locale: Locale(identifier: "en_GB"))
        let litre = Measurement(value: 1000, unit: UnitVolume.milliliters)
        #expect(formatter.wholeNumberString(from: litre, displayedAs: .milliliters) == "1000 ml")
        #expect(formatter.wholeNumberString(from: litre, displayedAs: .usFluidOunces) == "34 US fl oz")
        #expect(formatter.wholeNumberString(from: litre, displayedAs: .imperialFluidOunces) == "35 fl oz")
    }

    // GIVEN eight imperial fluid ounces and their saved millilitre equivalent,
    // WHEN both are formatted in each supported unit,
    // THEN the labels match and the original amount retains its precision.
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

    // GIVEN contributions of 1 ml and −1 ml,
    // WHEN the formatter displays them in US fluid ounces,
    // THEN both retain their sign and remain distinguishable from zero.
    @Test func preciseFormattingPreservesSmallContributions() {
        let formatter = VolumeFormatter(locale: Locale(identifier: "en_GB"))
        let positive = Measurement(value: 1, unit: UnitVolume.milliliters)
        let negative = Measurement(value: -1, unit: UnitVolume.milliliters)

        #expect(formatter.string(from: positive, displayedAs: .usFluidOunces) == "0.034 US fl oz")
        #expect(formatter.string(from: negative, displayedAs: .usFluidOunces) == "-0.034 US fl oz")
    }

    // GIVEN a known zero contribution,
    // WHEN the formatter displays it in each supported unit,
    // THEN precise and whole-number labels agree.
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

    // GIVEN fractional and negative ratios near rounding boundaries,
    // WHEN the formatter displays contribution and goal progress,
    // THEN contribution rounds down to one decimal place and progress rounds to the nearest percent.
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
