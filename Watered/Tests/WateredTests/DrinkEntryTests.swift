import Foundation
import Testing
@testable import Watered

@MainActor
struct DrinkEntryTests {
    // Given captured identity, amount, and date values, when a drink entry is created,
    // then the entry stores those values unchanged.
    @Test func drinkEntryStoresIdentityAmountAndDate() {
        let date = Date()
        let amount = DrinkAmount(value: 250, unit: .milliliters)

        let entry = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: amount,
            date: date
        )

        #expect(entry.drinkID == "still-water")
        #expect(entry.amount.formatted == "250 ml")
        #expect(entry.date == date)
    }

    // Given a drink entry created without explicit persistence metadata,
    // when the entry is initialised, then it receives default metadata ready
    // for persistence.
    @Test func drinkEntryCreatesManualMetadataByDefault() {
        let loggedDate = Date()
        let entry = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 250, unit: .milliliters),
            date: loggedDate
        )

        #expect(entry.id != UUID(uuidString: "00000000-0000-0000-0000-000000000000"))
        #expect(entry.loggedAt == loggedDate)
        #expect(entry.source == .manual)
        #expect(entry.createdAt <= Date())
        #expect(entry.updatedAt <= Date())
    }

    // Given two drink entries created without explicit identifiers, when their
    // IDs are compared, then each entry has a distinct identifier for persistence.
    @Test func drinkEntryCreatesDifferentIdentifiersByDefault() {
        let firstEntry = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 250, unit: .milliliters),
            date: Date()
        )

        let secondEntry = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 250, unit: .milliliters),
            date: Date()
        )

        #expect(firstEntry.id != secondEntry.id)
    }

    // Given explicit metadata values from persistence, when a drink entry is
    // recreated, then the model preserves the metadata exactly.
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

    // Given a drink entry, when its description is read, then it includes the
    // captured drink name and formatted amount.
    @Test func drinkEntryDescriptionIncludesCapturedNameAndAmount() {
        let entry = DrinkEntryFixture.make(
            drinkID: "still-water",
            drinkName: "Water",
            hydrationRule: .ratio(1),
            amount: DrinkAmount(value: 250, unit: .milliliters),
            date: Date()
        )

        #expect(entry.description == "Water, 250 ml")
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
