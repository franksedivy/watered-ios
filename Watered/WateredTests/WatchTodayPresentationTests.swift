import Foundation
import Testing
@testable import Watered

struct WatchTodayPresentationTests {
    private func presentation(_ hydration: Double?, goal: Double = 2100) -> WatchTodayPresentation {
        WatchTodayPresentation(snapshot: HydrationSnapshot(
            drinkCount: 0,
            totalVolume: .init(value: 900, unit: .milliliters),
            totalHydrationVolume: hydration.map { .init(value: $0, unit: .milliliters) },
            goalVolume: .init(value: goal, unit: .milliliters),
            remainingHydrationVolume: nil,
            drinkBreakdown: []
        ), locale: Locale(identifier: "en_GB"))
    }

    @Test func hydrationDrivesLevelRatherThanConsumedLiquid() {
        let value = presentation(231)
        #expect(value.progressText == "11%")
        #expect(value.liquidFraction == 0.11)
        #expect(value.goalText == "Goal: 2.1 litres")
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
}
