import Foundation
import Testing
@testable import Watered

@MainActor
struct WateredStoreTests {
    // MARK: - Loading history

    // Given a new WateredStore, when its entries are read, then it starts with
    // an empty drink log.
    @MainActor
    @Test func wateredStoresStartsWithoutNoDrinkEntries() {
        let store = WateredStore()

        #expect(store.entries.isEmpty)
    }
    
    // Given persisted drink entries recreated from storage, when they are loaded
    // into WateredStore, then the store exposes them as its current drink log.
    @MainActor
    @Test func wateredStoreLoadsPersistedDrinkEntries() {
        let entry = DrinkEntryFixture.make(
            drinkID: "test-tea",
            drinkName: "Tea",
            hydrationRule: .ratio(0.99),
            amount: DrinkAmount(value: 300, unit: .milliliters),
            date: Date()
        )
        
        let store = WateredStore()
        
        store.loadDrinkEntries([entry])
        
        #expect(store.entries.count == 1)
        #expect(store.entries.first?.drinkID == "test-tea")
        #expect(store.entries.first?.amount.value == 300)
        #expect(store.entries.first?.amount.unit == .milliliters)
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

    // MARK: - Logging and recents

    // Given a drink entry and an empty WateredStore, when the entry is added,
    // then the store exposes the new entry through its app-level state.
    @MainActor
    @Test func wateredStoredAddsDrinkEntry() {
        let entry = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 330, unit: .milliliters),
            date: Date()
        )

        let store = WateredStore()

        store.addDrinkEntry(entry)

        #expect(store.entries.count == 1)
        #expect(store.entries.first?.drinkID == "still-water")
        #expect(store.entries.first?.amount.value == 330)
        #expect(store.entries.first?.amount.unit == .milliliters)
    }

    // Given an empty drink log, when recent drinks are requested,
    // then no shotcuts are returned
    @MainActor
    @Test func wateredStoreReturnsNoRecentDrinksForEmptyHistory() throws {
        let store = WateredStore()
        
        #expect(store.recentDrinkOptions(in: try DrinkCatalogueLoader().load()).isEmpty)
    }
    
    // Given unsorted history containing repeated water entries and newer coffee,
    // when recent drinks are requested, then coffee appears first and water
    // appears only once, with its original amount and unit preserved.
    @MainActor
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
