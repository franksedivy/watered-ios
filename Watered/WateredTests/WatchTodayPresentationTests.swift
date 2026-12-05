import Foundation
import Testing
@testable import Watered

/// Regression coverage for hydration display, compact scales and unit conversion.
struct WatchTodayPresentationTests {
    /// Creates a presentation from synthetic totals, independently of saved drink history.
    ///
    /// - Parameters:
    ///   - hydration: Estimated hydration in millilitres; nil represents unknown.
    ///   - goal: Daily goal in millilitres; defaults to 2100.
    ///   - unit: Display unit supplied to the Watch presentation.
    /// - Returns: Presentation formatted using a fixed British English locale.
    private func presentation(_ hydration: Double?, goal: Double = 2100, unit: LiquidUnit = .milliliters) -> WatchTodayPresentation {
        WatchTodayPresentation(snapshot: HydrationSnapshot(
            drinkCount: 0,
            totalVolume: .init(value: 900, unit: .milliliters),
            totalHydrationVolume: hydration.map { .init(value: $0, unit: .milliliters) },
            goalVolume: .init(value: goal, unit: .milliliters),
            remainingHydrationVolume: nil,
            drinkBreakdown: []
        ), displayUnit: unit, locale: Locale(identifier: "en_GB"))
    }

    @Test func hydrationDrivesLevelRatherThanConsumedLiquid() {
        let value = presentation(231)
        #expect(value.progressText == "11%")
        #expect(value.liquidFraction == 0.11)
        #expect(value.goalText == "Goal: 2100 ml")
    }

    @Test func emptyReachedAndOverflowRemainDistinct() {
        #expect(presentation(0).progressText == "0%")
        #expect(presentation(0).liquidFraction == 0)
        #expect(presentation(2100).progressText == "100%")
        #expect(presentation(2730).progressText == "130%")
        #expect(presentation(2730).liquidFraction == 1)
    }

    @Test func unknownIsNotZeroAndNegativeOnlyClampsPresentation() {
        #expect(presentation(nil).progressText == "Unknown")
        #expect(presentation(nil).liquidFraction == nil)
        #expect(presentation(-100).progressText == "0%")
        #expect(presentation(-100).liquidFraction == 0)
        #expect(presentation(.infinity).liquidFraction == nil)
    }

    @Test func scaleTracksGoal() {
        #expect(presentation(0).scaleTicks.compactMap(\.label) == ["0.5l", "1l", "1.5l", "2l"])
        #expect(presentation(0, goal: 2000).scaleTicks.compactMap(\.label) == ["0.5l", "1l", "1.5l"])
        #expect(presentation(0, goal: 4000).scaleTicks.compactMap(\.label) == ["1l", "2l", "3l"])
    }

    @Test func changingUnitsConvertsCompactScaleWithoutChangingHydration() {
        for unit in LiquidUnit.allCases {
            let value = presentation(231, unit: unit)
            #expect(value.progressText == "11%")
            #expect(value.liquidFraction == 0.11)
            let formatter = VolumeFormatter(locale: Locale(identifier: "en_GB"))
            #expect(value.goalText == "Goal: \(formatter.wholeNumberString(from: .init(value: 2100, unit: .milliliters), displayedAs: unit))")
            if unit == .milliliters {
                #expect(value.scaleTicks.compactMap(\.label) == ["0.5l", "1l", "1.5l", "2l"])
            } else {
                #expect(value.scaleTicks.compactMap(\.label) == ["10oz", "20oz", "30oz", "40oz", "50oz", "60oz", "70oz"])
                let firstMajor = value.scaleTicks.first { $0.label != nil }!
                let expectedFraction = Measurement(value: 10, unit: unit.foundationUnit)
                    .converted(to: .milliliters).value / 2100
                #expect(abs(firstMajor.fraction - expectedFraction) < 0.000001)
            }
        }
        #expect(presentation(231, unit: .usFluidOunces).goalText != presentation(231, unit: .imperialFluidOunces).goalText)
        #expect(presentation(nil, unit: .usFluidOunces).liquidFraction == nil)
        #expect(presentation(2730, unit: .imperialFluidOunces).progressText == "130%")
    }
}
