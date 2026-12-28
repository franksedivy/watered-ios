import Foundation
import Testing
@testable import Watered

@MainActor
struct DrinkEntryTests {
    // GIVEN two manual drinks with the same amount, time and captured facts,
    // WHEN they are logged without explicit metadata,
    // THEN each receives a distinct identity and retains its original name, amount and date.
    @Test func identicalDrinksReceiveDistinctManualIdentities() {
        let date = Date(timeIntervalSince1970: 1000)
        let amount = DrinkAmount(value: 250, unit: .milliliters)
        let snapshot = DrinkEntryFixture.make(
            drinkID: "still-water", drinkName: "Water", hydrationRule: .ratio(1),
            amount: amount, date: date
        ).catalogueSnapshot
        let first = DrinkEntry(amount: amount, date: date, catalogueSnapshot: snapshot)
        let second = DrinkEntry(amount: amount, date: date, catalogueSnapshot: snapshot)

        #expect(first.id != second.id)
        #expect(first.id != UUID(uuidString: "00000000-0000-0000-0000-000000000000"))
        #expect(first.drinkID == "still-water")
        #expect(first.loggedAt == date)
        #expect(first.source == .manual)
        #expect(first.createdAt <= Date())
        #expect(first.updatedAt <= Date())
        #expect(first.description == "Water, 250 ml")
    }

    // GIVEN explicit identity and timestamps from storage,
    // WHEN an entry is recreated,
    // THEN it preserves the logged date, metadata and source.
    @Test func drinkEntryAcceptsExplicitPersistenceMetadata() {
        let id = UUID()
        let loggedDate = Date(timeIntervalSince1970: 1000)
        let createdAt = Date(timeIntervalSince1970: 2000)
        let updatedAt = Date(timeIntervalSince1970: 3000)

        let entry = DrinkEntryFixture.make(
            id: id,
            drinkID: "latte",
            drinkName: "Coffee",
            hydrationRule: .ratio(0.99),
            amount: DrinkAmount(value: 250, unit: .milliliters),
            date: loggedDate,
            createdAt: createdAt,
            updatedAt: updatedAt,
            source: .manual,
        )

        #expect(entry.id == id)
        #expect(entry.date == loggedDate)
        #expect(entry.loggedAt == loggedDate)
        #expect(entry.createdAt == createdAt)
        #expect(entry.updatedAt == updatedAt)
        #expect(entry.source == .manual)
    }

    // GIVEN saved drinks with full, reduced, unknown, zero or negative hydration credit,
    // WHEN the entry exposes its hydration contribution,
    // THEN it preserves the captured millilitres or leaves the estimate unknown.
    @Test func contributionUsesCapturedMillilitres() {
        let cases: [(id: String, volume: Double, credit: Double?)] = [
            ("water", 250, 250), ("juice", 100, 89), ("other", 250, nil),
            ("beer", 330, 165), ("spirits", 25, -75), ("wine", 150, -45), ("zero", 150, 0)
        ]
        for item in cases {
            let entry = DrinkEntryFixture.make(
                drinkID: item.id, drinkName: item.id, hydrationRule: .unknown,
                capturedHydrationContribution: item.credit,
                amount: DrinkAmount(value: item.volume, unit: .milliliters),
                date: Date(timeIntervalSince1970: 1000)
            )
            #expect(entry.hydrationContributionVolume?.converted(to: .milliliters).value == item.credit, "\(item.id)")
        }
    }
}
