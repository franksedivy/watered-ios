import Foundation
import Testing
@testable import Watered

@MainActor
struct HydrationTrackerTests {
    // MARK: - Totals and progress

    @Test func mixedTotalsUseCapturedCreditForProgress() {
        let entries = [
            makeEntry(drinkID: "water", name: "Water", volume: 500, contribution: 500),
            makeEntry(drinkID: "beer", name: "Beer", volume: 330, contribution: 165),
            makeEntry(drinkID: "wine", name: "Wine", volume: 150, contribution: -45)
        ]
        let snapshot = HydrationTracker(entries: entries, dailyGoal: goal).snapshot
        #expect(snapshot.drinkCount == 3)
        #expect(snapshot.totalVolume.value == 980)
        #expect(snapshot.totalHydrationVolume?.value == 620)
        #expect(snapshot.goalVolume.value == 2000)
        #expect(snapshot.remainingHydrationVolume?.value == 1380)
        #expect(snapshot.hydrationProgress == 0.31)
        #expect(snapshot.clampedHydrationProgress == 0.31)
    }

    @Test func unknownCreditPropagatesWithoutLosingRawTotals() throws {
        let entries = [
            makeEntry(drinkID: "tea", name: "Tea", volume: 250, contribution: 200),
            makeEntry(drinkID: "tea", name: "Tea", volume: 100, contribution: nil)
        ]
        let snapshot = HydrationTracker(entries: entries, dailyGoal: goal).snapshot
        #expect(snapshot.totalVolume.value == 350)
        #expect(snapshot.totalHydrationVolume == nil)
        #expect(snapshot.remainingHydrationVolume == nil)
        #expect(snapshot.hydrationProgress == nil)
        #expect(snapshot.clampedHydrationProgress == nil)
        #expect(snapshot.drinkBreakdown.count == 1)
        let tea = try #require(snapshot.drinkBreakdown.first)
        #expect(tea.totalVolume.value == 350)
        #expect(tea.totalHydrationVolume == nil)
    }

    @Test func zeroAndNegativeCreditsRemainKnown() {
        let zero = makeEntry(drinkID: "beer", name: "Beer", volume: 330, contribution: 0)
        let baseline = HydrationTracker(entries: [zero], dailyGoal: goal).snapshot
        #expect(baseline.totalHydrationVolume?.value == 0)
        #expect(baseline.remainingHydrationVolume?.value == 2000)
        #expect(baseline.hydrationProgress == 0)

        let spirits = makeEntry(drinkID: "spirits", name: "Spirits", volume: 25, contribution: -75)
        let snapshot = HydrationTracker(entries: [zero, spirits], dailyGoal: goal).snapshot
        #expect(snapshot.totalHydrationVolume?.value == -75)
        #expect(snapshot.remainingHydrationVolume?.value == 2075)
        #expect(snapshot.hydrationProgress == -0.0375)
        #expect(snapshot.clampedHydrationProgress == 0)
    }

    @Test func exceedingGoalClampsOnlyVisualProgressAndRemainingVolume() {
        let water = makeEntry(drinkID: "water", name: "Water", volume: 2500, contribution: 2500)
        let snapshot = HydrationTracker(entries: [water], dailyGoal: goal).snapshot
        #expect(snapshot.hydrationProgress == 1.25)
        #expect(snapshot.clampedHydrationProgress == 1)
        #expect(snapshot.remainingHydrationVolume?.value == 0)
    }

    @Test func mixedUnitsKeepFullPrecisionUntilDisplay() throws {
        let entries = [LiquidUnit.usFluidOunces, .usFluidOunces, .usFluidOunces, .imperialFluidOunces].map { unit in
            DrinkEntryFixture.make(
                drinkID: "water", drinkName: "Water", hydrationRule: .ratio(1),
                amount: DrinkAmount(value: 1, unit: unit), date: Date(timeIntervalSince1970: 1000)
            )
        }
        let snapshot = HydrationTracker(entries: entries, dailyGoal: goal).snapshot
        let credit = try #require(snapshot.totalHydrationVolume)
        let remaining = try #require(snapshot.remainingHydrationVolume)
        let progress = try #require(snapshot.hydrationProgress)
        // 3 × 29.5735 + 28.4131 = 117.1336 ml. Rounding each entry first would give 118 ml.
        #expect(snapshot.totalVolume.unit == .milliliters)
        #expect(abs(snapshot.totalVolume.value - 117.1336) < 0.0001)
        #expect(abs(credit.value - 117.1336) < 0.0001)
        #expect(abs(remaining.value - 1882.8664) < 0.0001)
        #expect(abs(progress - 0.0585668) < 0.00000005)
        let formatter = VolumeFormatter(locale: Locale(identifier: "en_GB"))
        #expect(formatter.wholeNumberString(from: credit) == "117 ml")
    }

    // MARK: - Catalogue Snapshots

    // GIVEN coffees with distinct catalogue IDs and captured contributions, when
    // a breakdown is created, then IDs stay separate and stored estimates are summed.
    @Test func breakdownGroupsCatalogueIdentitiesAndPreservesEstimates() throws {
        let entries = [
            makeEntry(drinkID: "latte", name: "Latte", volume: 250, contribution: 200),
            makeEntry(drinkID: "latte", name: "Latte", volume: 100, contribution: -20),
            makeEntry(drinkID: "espresso", name: "Espresso", volume: 30, contribution: nil)
        ]
        let tracker = HydrationTracker(entries: entries, dailyGoal: goal)
        let breakdown = tracker.drinkBreakdown

        #expect(breakdown.map(\.drinkID) == ["espresso", "latte"])

        let espresso = try #require(breakdown.first)
        #expect(VolumeCalculation.baseValue(from: espresso.totalVolume) == 30)
        #expect(espresso.totalHydrationVolume == nil)

        let latte = try #require(breakdown.last)
        let hydration = try #require(latte.totalHydrationVolume)
        #expect(VolumeCalculation.baseValue(from: latte.totalVolume) == 350)
        #expect(VolumeCalculation.baseValue(from: hydration) == 180)
    }

    // GIVEN renamed entries with a tied latest timestamp, when their order changes,
    // then the breakdown keeps the latest name using UUID to resolve the tie.
    @Test func breakdownUsesLatestNameRegardlessOfEntryOrder() throws {
        let olderEntry = makeEntry(
            drinkID: "latte", name: "Old name", volume: 250, contribution: 200,
            loggedAt: 1000, id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        )
        let latestEntry = makeEntry(
            drinkID: "latte", name: "Latest name", volume: 250, contribution: 200,
            loggedAt: 2000, id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
        )
        let tiedEntry = makeEntry(
            drinkID: "latte", name: "Other name", volume: 250, contribution: 200,
            loggedAt: 2000, id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        )

        for entries in [[olderEntry, latestEntry, tiedEntry], [tiedEntry, latestEntry, olderEntry]] {
            let tracker = HydrationTracker(entries: entries, dailyGoal: goal)
            let breakdown = try #require(tracker.drinkBreakdown.first)

            #expect(breakdown.drinkID == "latte")
            #expect(breakdown.displayName == "Latest name")
        }
    }

    // MARK: - Fixtures

    private var goal: HydrationGoal {
        HydrationGoal(amount: DrinkAmount(value: 2000, unit: .milliliters))
    }

    private func makeEntry(
        drinkID: String,
        name: String,
        volume: Double,
        contribution: Double?,
        loggedAt: TimeInterval = 1000,
        id: UUID = UUID()
    ) -> DrinkEntry {
        let snapshot = DrinkCatalogueSnapshot(
            drinkID: drinkID,
            drinkName: name,
            caffeineVariant: .regular,
            shotCount: nil,
            hydrationContribution: contribution,
            caffeineAmount: nil,
            catalogueVersion: "test-1",
            calculationVersion: "1",
            catalogueSchemaVersion: 1
        )

        return DrinkEntry(
            id: id,
            amount: DrinkAmount(value: volume, unit: .milliliters),
            date: Date(timeIntervalSince1970: loggedAt),
            catalogueSnapshot: snapshot
        )
    }
}
