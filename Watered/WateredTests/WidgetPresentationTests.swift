import Foundation
import Testing
@testable import Watered

@MainActor
struct WidgetPresentationTests {
    private let now = Date(timeIntervalSince1970: 1_795_867_200)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendar
    }
    private func result(_ hydration: Double?, unit: LiquidUnit = .milliliters) -> WidgetSummaryReadResult {
        let entry = DrinkEntryFixture.make(drinkID: "synthetic", drinkName: "Synthetic",
            hydrationRule: .unknown, capturedHydrationContribution: hydration,
            amount: DrinkAmount(value: 500, unit: .milliliters), date: now)
        return WidgetSummaryDerivation.derive(committedEntries: [entry], appliedSettings:
            AppSettings(displayUnit: unit, dailyHydrationGoal: HydrationGoal(amount: DrinkAmount(value: 2000, unit: .milliliters))),
            at: now, calendar: calendar)
    }
    private func presentation(_ hydration: Double?) -> WidgetPresentation {
        WidgetPresentation(result(hydration), locale: Locale(identifier: "en_GB"))
    }

    @Test func reviewedKnownStates() {
        let progress = presentation(520)
        #expect(progress.percentage == "26%")
        #expect(progress.ringFraction == 0.26)
        #expect(progress.goal == "Goal 2,000 ml")
        #expect(progress.remaining == "1,480 ml remaining")
        #expect(progress.progressAccessibilityLabel == "Hydration progress 26%")
        let exceeded = presentation(2300)
        #expect(exceeded.percentage == "115%")
        #expect(exceeded.ringFraction == 1)
        #expect(exceeded.remaining == "Goal reached")
        #expect(presentation(2000).remaining == "Goal reached")
        #expect(presentation(0).percentage == "0%")
        #expect(presentation(0).ringFraction == 0)
        #expect(presentation(0).remaining == "2,000 ml remaining")
        #expect(presentation(-200).percentage == "0%")
        #expect(presentation(-200).ringFraction == 0)
        #expect(presentation(-200).remaining == "2,200 ml remaining")
    }

    @Test func unknownIsDistinctFromZeroAndUnavailable() {
        let unknown = presentation(nil)
        #expect(unknown.isAvailable)
        #expect(unknown.isUnknown)
        #expect(unknown.percentage == "—")
        #expect(unknown.ringFraction == nil)
        #expect(unknown.goal == "Goal 2,000 ml")
        #expect(unknown.remaining == "Remaining hydration unknown")
        #expect(unknown.progressAccessibilityLabel == "Hydration progress unknown")
        let unavailable = WidgetPresentation(.unavailable)
        #expect(!unavailable.isAvailable)
        #expect(!unavailable.isUnknown)
        #expect(unavailable.goal == nil)
        #expect(unavailable.remaining == nil)
        #expect(unavailable.homeAccessibilityLabel == "Open Watered to update")
    }

    @Test func savedUnitsAndLocaleAreUsed() {
        let us = WidgetPresentation(result(520, unit: .usFluidOunces), locale: Locale(identifier: "en_US"))
        let imperial = WidgetPresentation(result(520, unit: .imperialFluidOunces), locale: Locale(identifier: "en_GB"))
        #expect(us.goal == "Goal 68 US fl oz")
        #expect(us.remaining == "50 US fl oz remaining")
        #expect(imperial.goal == "Goal 70 imp fl oz")
        #expect(imperial.remaining == "52 imp fl oz remaining")
        let german = WidgetPresentation(result(520), locale: Locale(identifier: "de_DE"))
        #expect(german.goal == "Goal 2.000 ml")
    }

    @Test func nextDayStartsAtZeroAndTimezoneMismatchRendersFallback() throws {
        let entry = WidgetTimelinePolicy.Entry(date: now, summary: result(520))
        let nextDay = try #require(calendar.date(byAdding: .day, value: 1, to: now))
        let next = WidgetPresentation(entry.currentSummary(at: nextDay, calendar: calendar),
                                      locale: Locale(identifier: "en_GB"))
        #expect(next.isAvailable && next.percentage == "0%")
        #expect(next.goal == "Goal 2,000 ml" && next.remaining == "2,000 ml remaining")
        var changedZone = calendar
        changedZone.timeZone = TimeZone(identifier: "America/New_York")!
        #expect(!WidgetPresentation(entry.currentSummary(at: now, calendar: changedZone)).isAvailable)
        let later = now.addingTimeInterval(60)
        #expect(WidgetPresentation(entry.currentSummary(at: later, calendar: calendar)).isAvailable)
    }
}
