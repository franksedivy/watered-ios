import Foundation
import SwiftData
import Testing
@testable import Watered

@MainActor
struct ReviewedVolumeEstimateTests {
    // MARK: - Reviewed definitions

    // Expected goal credit and caffeine are independent of the catalogue's water fractions.
    private let expected: [
        (category: String, id: String, name: String, servingML: Double, goalRatio: Double, caffeineMGPer250ML: Double)
    ] = [
        ("juices", "fruit-juice", "Fruit juice", 250, 0.9, 0),
        ("juices", "vegetable-juice", "Vegetable juice", 250, 0.95, 0),
        ("juices", "smoothie", "Smoothie", 250, 0.85, 0),
        ("juices", "aloe-vera-drink", "Aloe vera drink", 250, 0.9, 0),
        ("milk-alternatives", "milk", "Milk", 250, 0.9, 0),
        ("milk-alternatives", "oat-milk", "Oat milk", 250, 0.9, 0),
        ("milk-alternatives", "soy-milk", "Soy milk", 250, 0.9, 0),
        ("milk-alternatives", "almond-milk", "Almond milk", 250, 0.95, 0),
        ("milk-alternatives", "coconut-milk", "Coconut milk", 250, 0.95, 0),
        ("milk-alternatives", "rice-milk", "Rice milk", 250, 0.9, 0),
        ("milk-alternatives", "kefir", "Kefir", 250, 0.9, 0),
        ("milk-alternatives", "drinking-yoghurt", "Drinking yoghurt", 250, 0.85, 0),
        ("milk-alternatives", "milkshake", "Milkshake", 300, 0.85, 0),
        ("milk-alternatives", "chocolate-milk", "Chocolate milk", 250, 0.85, 5),
        ("milk-alternatives", "hot-chocolate", "Hot chocolate", 250, 0.85, 5),
        ("milk-alternatives", "ayran", "Ayran", 250, 0.95, 0),
        ("other", "broth", "Broth", 250, 0.95, 0),
        ("other", "miso", "Miso soup", 250, 0.95, 0),
        ("soft-drinks", "cola", "Cola", 330, 0.9, 25),
        ("soft-drinks", "lemonade", "Lemonade", 330, 0.9, 0),
        ("soft-drinks", "tonic-water", "Tonic water", 200, 0.9, 0),
        ("soft-drinks", "fruit-soda", "Fruit soda", 330, 0.9, 0),
        ("soft-drinks", "ginger-beer", "Ginger beer", 330, 0.9, 0),
        ("soft-drinks", "squash", "Squash", 250, 0.95, 0),
        ("wellness", "kombucha", "Kombucha", 250, 0.95, 10),
        ("wellness", "vitamin-drink", "Vitamin drink", 500, 0.95, 0),
        ("wellness", "cbd-drink", "CBD drink", 250, 0.95, 0),
        ("sports-energy", "energy-drink", "Energy drink", 250, 0.9, 80),
        ("sports-energy", "sports-drink", "Sports drink", 500, 0.95, 0),
        ("sports-energy", "electrolyte-drink", "Electrolytes", 500, 0.95, 0),
        ("sports-energy", "protein-shake", "Protein shake", 300, 0.9, 0)
    ]

    @Test func bundledDefinitionsAndEstimatesAt250ML() throws {
        let catalogue = try DrinkCatalogueLoader().load()
        let resolver = try DrinkCatalogueSnapshotResolver(catalogue: catalogue)
        let amount = DrinkAmount(value: 250, unit: .milliliters)

        for (category, items) in Dictionary(grouping: expected, by: { $0.category }) {
            let active = catalogue.activeDrinks(inCategoryID: category)
            #expect(Set(active.map(\.id)) == Set(items.map(\.id)), "\(category)")
        }

        for item in expected {
            let drink = try #require(catalogue.drink(withID: item.id))
            #expect(drink.name == item.name, "\(item.id)")
            #expect(drink.defaultVolume == item.servingML, "\(item.id)")
            #expect(drink.hydrationContributionRule == .ratio(item.goalRatio), "\(item.id)")
            #expect(drink.alcohol == (item.id == "kombucha" ? .unknown : .none), "\(item.id)")
            #expect(drink.shotConfiguration == nil, "\(item.id)")
            #expect(drink.defaultCaffeineVariant == .regular, "\(item.id)")
            let variants: [CaffeineVariant] = item.id == "cola" ? [.regular, .caffeineFree] : [.regular]
            #expect(drink.caffeineOptions.map(\.variant) == variants, "\(item.id)")
            if item.category == "juices" || item.category == "other" {
                #expect(drink.caffeine == .none, "\(item.id)")
            }

            let snapshot = try resolver.resolve(drinkID: item.id, amount: amount)
            let credit = try #require(snapshot.hydrationContribution)
            let caffeine = try #require(snapshot.caffeineAmount)
            #expect(abs(credit - 250 * item.goalRatio) < 0.000001, "\(item.id)")
            #expect(abs(caffeine - item.caffeineMGPer250ML) < 0.000001, "\(item.id)")
            #expect(snapshot.shotCount == nil, "\(item.id)")
            for variant in [CaffeineVariant.decaf, .caffeineFree] where !variants.contains(variant) {
                #expect(throws: DrinkCatalogueSnapshotResolver.ResolutionError.self, "\(item.id) \(variant)") {
                    _ = try resolver.resolve(drinkID: item.id, amount: amount, caffeineVariant: variant)
                }
            }
        }
    }

    // MARK: - History and repeat

    // The full bundle already round-trips on disk. Exercise the older unknown estimates
    // and a non-default preparation here, sharing one isolated store.
    @Test func legacyEstimatesStayUnknownWhileRepeatsUseCurrentRules() throws {
        let catalogue = try DrinkCatalogueLoader().load()
        let resolver = try DrinkCatalogueSnapshotResolver(catalogue: catalogue)
        let container = try ModelContainer(for: PersistentDrinkEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let examples: [(id: String, name: String, creditML: Double, caffeineMG: Double)] = [
            ("fruit-juice", "Fruit juice", 225, 0),
            ("milk", "Milk", 225, 0),
            ("broth", "Broth", 237.5, 0),
            ("cola", "Cola", 225, 25),
            ("kombucha", "Kombucha", 237.5, 10)
        ]
        let date = Date(timeIntervalSince1970: 1000)
        let originals = examples.map { item in
            let snapshot = DrinkCatalogueSnapshot(
                drinkID: item.id, drinkName: "Previously recorded \(item.name)",
                caffeineVariant: .regular, shotCount: nil, hydrationContribution: 200, caffeineAmount: nil,
                catalogueVersion: "older-catalogue", calculationVersion: "1", catalogueSchemaVersion: 1
            )
            return DrinkEntry(amount: DrinkAmount(value: 250, unit: .milliliters),
                              date: date, catalogueSnapshot: snapshot)
        }
        let cola = try AddDrinkDraft(drinkID: "cola", volumeValue: 330, unit: .milliliters,
                                     caffeineVariant: .caffeineFree).drinkEntry(using: resolver, date: date)
        #expect(cola.catalogueSnapshot.caffeineAmount == 0)
        #expect(cola.catalogueSnapshot.hydrationContribution == 297)
        for entry in originals + [cola] {
            try DrinkEntryPersistence.save(entry, in: context)
        }

        let reader = ModelContext(container)
        let restored = try reader.fetch(FetchDescriptor<PersistentDrinkEntry>()).compactMap { $0.drinkEntry() }
        #expect(restored.count == originals.count + 1)
        #expect(restored.first(where: { $0.id == cola.id })?.catalogueSnapshot == cola.catalogueSnapshot)
        for (old, item) in zip(originals, examples) {
            let saved = try #require(restored.first(where: { $0.id == old.id }))
            #expect(saved.catalogueSnapshot == old.catalogueSnapshot)
            let store = WateredStore(entries: [saved])
            let recent = try #require(store.recentDrinkOptions(in: catalogue).first)
            let repeated = try recent.drinkEntry(using: resolver)
            #expect(repeated.id != old.id)
            #expect(repeated.catalogueSnapshot.drinkName == item.name)
            #expect(repeated.catalogueSnapshot.hydrationContribution == item.creditML)
            #expect(repeated.catalogueSnapshot.caffeineAmount == item.caffeineMG)
            #expect(repeated.catalogueSnapshot.catalogueVersion == catalogue.version)
            #expect(store.entries.first?.catalogueSnapshot == old.catalogueSnapshot)
        }
    }
}
