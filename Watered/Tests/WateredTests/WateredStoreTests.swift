import Foundation
import Testing
@testable import Watered

@MainActor
struct WateredStoreTests {
    // MARK: - Loading history

    // GIVEN an empty log with no recent drinks,
    // WHEN persisted history is loaded and a new drink is added,
    // THEN the store retains both entries with their original amounts.
    @Test func loadingThenAddingPreservesHistory() {
        let store = WateredStore()
        #expect(store.entries.isEmpty)

        let tea = DrinkEntryFixture.make(
            drinkID: "test-tea", drinkName: "Tea", hydrationRule: .ratio(0.99),
            amount: DrinkAmount(value: 300, unit: .milliliters), date: Date(timeIntervalSince1970: 1000)
        )
        let water = DrinkEntryFixture.make(
            drinkID: "still-water", drinkName: "Water", hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 330, unit: .milliliters), date: Date(timeIntervalSince1970: 2000)
        )
        store.loadDrinkEntries([tea])
        #expect(store.entries.map(\.id) == [tea.id])
        store.addDrinkEntry(water)
        #expect(store.entries.map(\.id) == [tea.id, water.id])
        #expect(store.entries.map(\.drinkID) == ["test-tea", "still-water"])
        #expect(store.entries.map { $0.amount.value } == [300, 330])
        #expect(store.entries.allSatisfy { $0.amount.unit == .milliliters })
    }

    // MARK: - Daily totals

    // GIVEN drinks spanning a 23-, 24- or 25-hour London day with fixed UTC boundaries,
    // WHEN Today refreshes at local midnight and a new drink is logged at that instant,
    // THEN totals reset, history survives and the new drink belongs only to the new day.
    @Test(arguments: [
        ("2026-02-01T00:00:00Z", "2026-02-02T00:00:00Z", 24),
        ("2026-03-29T00:00:00Z", "2026-03-29T23:00:00Z", 23),
        ("2026-10-24T23:00:00Z", "2026-10-26T00:00:00Z", 25)
    ])
    func dailyTotalsFollowLondonMidnight(startUTC: String, endUTC: String, hours: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let start = try Date(startUTC, strategy: .iso8601)
        let end = try Date(endUTC, strategy: .iso8601)
        #expect(end.timeIntervalSince(start) == TimeInterval(hours * 3600))
        var day = TodayCalendarDay(date: start, calendar: calendar)
        let goal = HydrationGoal(amount: DrinkAmount(value: 2000, unit: .milliliters))

        func water(at date: Date) -> DrinkEntry {
            DrinkEntryFixture.make(
                drinkID: "water", drinkName: "Water", hydrationRule: .ratio(1),
                amount: DrinkAmount(value: 250, unit: .milliliters), date: date
            )
        }

        let first = water(at: start)
        let last = water(at: end.addingTimeInterval(-1))
        var history = [water(at: start.addingTimeInterval(-1)), first, last]
        if hours != 24 {
            // 00:30 and 01:30 UTC straddle the change. In autumn both read 01:30 locally.
            let midnightUTC = try Date(hours == 23 ? "2026-03-29T00:00:00Z" : "2026-10-25T00:00:00Z", strategy: .iso8601)
            for minutes in [30, 90] {
                let date = midnightUTC.addingTimeInterval(TimeInterval(minutes * 60))
                history.append(DrinkEntryFixture.make(
                    drinkID: "juice", drinkName: "Juice", hydrationRule: .ratio(0.89),
                    amount: DrinkAmount(value: 100, unit: .milliliters), date: date
                ))
            }
        }
        let store = WateredStore(entries: history)
        let entries = store.drinkEntries(for: day.date, calendar: day.calendar)
        let today = HydrationTracker(entries: entries, dailyGoal: goal).snapshot
        #expect(today.drinkCount == (hours == 24 ? 2 : 4))
        #expect(today.totalVolume.value == (hours == 24 ? 500 : 700))
        #expect(today.totalHydrationVolume?.value == (hours == 24 ? 500 : 678))
        #expect(today.hydrationProgress == (hours == 24 ? 0.25 : 0.339))
        let boundary = water(at: end)
        #expect(!day.contains(boundary))
        #expect(day.contains(first))
        #expect(day.contains(last))

        day.refresh(now: end)
        #expect(day.date == end)
        #expect(day.contains(boundary))
        #expect(!day.contains(last))
        let next = store.drinkEntries(for: day.date, calendar: day.calendar)
        let tomorrow = HydrationTracker(entries: next, dailyGoal: goal).snapshot
        #expect(tomorrow.drinkCount == 0)
        #expect(tomorrow.totalVolume.value == 0)
        #expect(tomorrow.totalHydrationVolume?.value == 0)
        #expect(tomorrow.hydrationProgress == 0)
        #expect(tomorrow.remainingHydrationVolume?.value == 2000)
        #expect(store.entries.count == history.count)

        // A log at the exact boundary belongs only to the new day.
        store.addDrinkEntry(boundary)
        let previous = store.drinkEntries(for: start, calendar: calendar)
        let current = store.drinkEntries(for: end, calendar: calendar)
        #expect(Set(previous.map(\.id)) == Set(entries.map(\.id)))
        #expect(current.map(\.id) == [boundary.id])
    }

    // MARK: - Recents

    // GIVEN a drink available in Recents,
    // WHEN the store replaces its history with an empty log,
    // THEN no shortcut to the removed entry remains.
    @Test func clearingHistoryRemovesRecentShortcuts() throws {
        let catalogue = try DrinkCatalogueLoader().load()
        let water = DrinkEntryFixture.make(
            drinkID: "still-water", drinkName: "Water", hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 330, unit: .milliliters), date: Date(timeIntervalSince1970: 1000)
        )
        let store = WateredStore(entries: [water])
        #expect(store.recentDrinkOptions(in: catalogue).count == 1)
        store.loadDrinkEntries([])
        #expect(store.recentDrinkOptions(in: catalogue).isEmpty)
    }

    // GIVEN unsorted history with repeated water entries and a newer coffee,
    // WHEN the store builds recent shortcuts,
    // THEN coffee comes first and water appears once with its original amount and unit.
    @Test func wateredStoreOrdersAndDeduplicatesRecentDrinks() throws {
        let olderWater = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 300, unit: .milliliters),
            date: Date(timeIntervalSince1970: 100_000)
        )
        let newerWater = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 300, unit: .milliliters),
            date: Date(timeIntervalSince1970: 200_000)
        )
        let catalogue = try DrinkCatalogueLoader().load()
        let coffee = try AddDrinkDraft(
            drinkID: "latte",
            volumeValue: 250,
            unit: .milliliters
        ).drinkEntry(
            using: DrinkCatalogueSnapshotResolver(catalogue: catalogue),
            date: Date(timeIntervalSince1970: 300_000)
        )
        let store = WateredStore(
            entries: [newerWater, coffee, olderWater]
        )
        
        let options = store.recentDrinkOptions(in: try DrinkCatalogueLoader().load())
        
        #expect(options.count == 2)
        #expect(options.first?.drinkID == "latte")
        #expect(options.first?.amount.value == 250)
        #expect(options.first?.amount.unit == .milliliters)
        #expect(options.last?.drinkID == "still-water")
        #expect(options.last?.amount.value == 300)
        #expect(options.last?.amount.unit == .milliliters)
    }
    
}
