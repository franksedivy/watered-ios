import Foundation
import Testing
@testable import Watered

@MainActor
struct ReviewedCoffeeEstimateTests {
    // MARK: - Serving defaults

    // GIVEN fresh, manually edited and restored coffee volumes in each unit,
    // THEN serving defaults update only fresh selections and preserve exact manually chosen or restored amounts.
    @Test(arguments: LiquidUnit.allCases)
    func coffeeServingDefaultsRespectManualAndRestoredAmounts(unit: LiquidUnit) throws {
        let coffee = try DrinkCatalogueLoader().load().activeDrinks(inCategoryID: "coffee")
        #expect(coffee.count == 7)
        var fresh = AddDrinkVolumeSelection(value: AddDrinkVolumeSelection.defaultValue(for: unit), unit: unit)
        var manual = fresh
        manual.select(unit == .milliliters ? 500 : 16, displayedAs: unit)
        let originalManual = manual
        var restored = AddDrinkVolumeSelection(value: 12, unit: unit, canApplyServingDefault: false)
        let originalRestored = restored
        for drink in coffee {
            let serving = drink.id == "espresso" ? 30.0 : 250.0
            #expect(drink.defaultVolume == serving)
            fresh.applyServingDefault(drink.defaultVolume)
            #expect(abs(fresh.amount.volume.converted(to: .milliliters).value - serving) < 0.000001)
            #expect(fresh.options(in: unit).contains(fresh.displayValue(in: unit)))
            // The converted default is already selected; a display update is not a manual change.
            fresh.select(fresh.displayValue(in: unit), displayedAs: unit)
            #expect(fresh.canApplyServingDefault)
            manual.applyServingDefault(drink.defaultVolume)
            restored.applyServingDefault(drink.defaultVolume)
            #expect(manual == originalManual)
            #expect(restored == originalRestored)
        }
    }

    // GIVEN 375 ml coffee entries saved and repeated for each bundled coffee,
    // THEN serving defaults do not resize them or rewrite their captured estimates.
    @Test func coffeeServingDefaultsDoNotResizeSavedOrRepeatedDrinks() throws {
        let catalogue = try DrinkCatalogueLoader().load()
        let resolver = try DrinkCatalogueSnapshotResolver(catalogue: catalogue)
        for drink in catalogue.activeDrinks(inCategoryID: "coffee") {
            let entry = try AddDrinkDraft(drinkID: drink.id, volumeValue: 375, unit: .milliliters)
                .drinkEntry(using: resolver)
            let record = PersistentDrinkEntry(drinkEntry: entry)
            let restored = try #require(record.drinkEntry())
            #expect(restored.amount.value == 375)
            #expect(restored.catalogueSnapshot == entry.catalogueSnapshot)
            let recent = try #require(WateredStore(entries: [restored]).recentDrinkOptions(in: catalogue).first)
            let repeated = try recent.drinkEntry(using: resolver)
            #expect(repeated.id != restored.id)
            #expect(repeated.amount.value == 375)
            #expect(repeated.catalogueSnapshot.hydrationContribution == entry.catalogueSnapshot.hydrationContribution)
            #expect(repeated.catalogueSnapshot.caffeineAmount == entry.catalogueSnapshot.caffeineAmount)
            #expect(record.drinkEntry()?.catalogueSnapshot == entry.catalogueSnapshot)
        }
    }

    // MARK: - Coffee estimates

    // Resolve default shot counts and explicit preparations against independent reviewed values.
    @Test func bundledCoffeeDefaultsAndPreparations() throws {
        let catalogue = try DrinkCatalogueLoader().load()
        let resolver = try DrinkCatalogueSnapshotResolver(catalogue: catalogue)
        // Caffeine is mg per shot when shots are supported and mg per 100 ml otherwise.
        let expected: [(id: String, ratio: Double, shots: Int?, regular: Double, decaf: Double)] = [
            ("latte", 0.906, 2, 60, 5),
            ("cappuccino", 0.91, 1, 60, 5),
            ("iced-coffee", 0.99, 2, 60, 5),
            ("espresso", 0.95, 1, 60, 5),
            ("coffee-with-milk", 0.981, nil, 40, 2),
            ("cold-brew", 0.99, nil, 50, 5),
            ("americano", 0.994, 2, 60, 5)
        ]
        let active = catalogue.activeDrinks(inCategoryID: "coffee")
        #expect(active.map(\.id) == expected.map(\.id))
        for item in expected {
            let drink = try #require(catalogue.drink(withID: item.id))
            #expect(drink.hydrationContributionRule == .ratio(item.ratio))
            #expect(drink.defaultCaffeineVariant == .regular)
            let counts: [Int?]
            if let shots = item.shots {
                #expect(drink.shotConfiguration == ShotConfiguration(
                    supportedCounts: [0, 1, 2, 3, 4], defaultCount: shots
                ))
                counts = [0, 1, 2, 3, 4]
                let snapshot = try resolver.resolve(drinkID: item.id, amount: DrinkAmount(value: 250, unit: .milliliters))
                #expect(snapshot.shotCount == shots)
                #expect(snapshot.caffeineAmount == Double(shots) * item.regular)
            } else {
                #expect(drink.shotConfiguration == nil)
                counts = [nil]
            }
            #expect(drink.caffeineOptions == [
                CaffeineOption(variant: .regular, rule: item.shots == nil
                    ? .perVolume(concentration: item.regular) : .perShot(amount: item.regular)),
                CaffeineOption(variant: .decaf, rule: item.shots == nil
                    ? .perVolume(concentration: item.decaf) : .perShot(amount: item.decaf))
            ])
            for (variant, mg) in [(CaffeineVariant.regular, item.regular), (.decaf, item.decaf)] {
                for count in counts {
                    let entry = try AddDrinkDraft(
                        drinkID: item.id, volumeValue: 330, unit: .milliliters,
                        caffeineVariant: variant, shotCount: count
                    ).drinkEntry(using: resolver)
                    let snapshot = entry.catalogueSnapshot
                    #expect(entry.amount.value == 330)
                    #expect(snapshot.caffeineVariant == variant)
                    #expect(snapshot.shotCount == count)
                    let caffeine = try #require(snapshot.caffeineAmount)
                    let credit = try #require(snapshot.hydrationContribution)
                    let expectedMG = count.map { Double($0) * mg } ?? (3.3 * mg)
                    #expect(abs(caffeine - expectedMG) < 0.000001, "\(item.id)")
                    #expect(abs(credit - 330 * item.ratio) < 0.000001, "\(item.id)")
                }
            }
        }
    }

    // GIVEN regular and decaf coffees at several volumes and shot counts in each unit,
    // THEN volume-based caffeine scales with volume and shot-based caffeine follows shots independently of hydration.
    @Test(arguments: LiquidUnit.allCases)
    func estimatesUsePhysicalVolumeAndShots(unit: LiquidUnit) throws {
        let resolver = try DrinkCatalogueSnapshotResolver(catalogue: DrinkCatalogueLoader().load())
        for volume in [250.0, 400.0, 500.0] {
            let converted = Measurement(value: volume, unit: UnitVolume.milliliters).converted(to: unit.foundationUnit)
            let amount = DrinkAmount(value: converted.value, unit: unit)
            for variant in [CaffeineVariant.regular, .decaf] {
                let regular = variant == .regular
                for (id, concentration) in [("coffee-with-milk", regular ? 40.0 : 2.0), ("cold-brew", regular ? 50.0 : 5.0)] {
                    let snapshot = try resolver.resolve(drinkID: id, amount: amount, caffeineVariant: variant)
                    #expect(abs(try #require(snapshot.caffeineAmount) - volume / 100 * concentration) < 0.000001)
                }
                for shots in 0...4 {
                    let snapshot = try resolver.resolve(drinkID: "latte", amount: amount, caffeineVariant: variant, shotCount: shots)
                    #expect(snapshot.caffeineAmount == Double(shots) * (regular ? 60 : 5))
                    #expect(abs(try #require(snapshot.hydrationContribution) - volume * 0.906) < 0.000001)
                }
            }
        }
    }

    // MARK: - History and repeat

    // GIVEN an older decaf Latte snapshot with unknown caffeine,
    // THEN history retains that unknown while a new repeat captures the reviewed three-shot estimate.
    @Test func oldUnknownSnapshotSurvivesPersistenceAndRepeat() throws {
        let snapshot = DrinkCatalogueSnapshot(
            drinkID: "latte", drinkName: "Latte", caffeineVariant: .decaf, shotCount: 3,
            hydrationContribution: 226.5, caffeineAmount: nil,
            catalogueVersion: "development-3", calculationVersion: "2", catalogueSchemaVersion: 2
        )
        let entry = DrinkEntry(amount: DrinkAmount(value: 250, unit: .milliliters),
                               date: Date(timeIntervalSince1970: 1000), catalogueSnapshot: snapshot)
        let record = PersistentDrinkEntry(drinkEntry: entry)
        let restored = try #require(record.drinkEntry())
        let catalogue = try DrinkCatalogueLoader().load()
        let store = WateredStore(entries: [restored])
        let recent = try #require(store.recentDrinkOptions(in: catalogue).first)
        let repeated = try recent.drinkEntry(using: DrinkCatalogueSnapshotResolver(catalogue: catalogue))
        #expect(repeated.id != restored.id)
        #expect(repeated.catalogueSnapshot.caffeineAmount == 15)
        #expect(repeated.catalogueSnapshot.catalogueVersion == catalogue.version)
        #expect(repeated.catalogueSnapshot.hydrationContribution == 226.5)
        #expect(record.drinkEntry()?.catalogueSnapshot == snapshot)
        #expect(store.entries.first?.catalogueSnapshot == snapshot)
    }

    // GIVEN an older Iced coffee snapshot without a shot count,
    // THEN history stays readable but the unsupported preparation is excluded from current Recents.
    @Test func oldIcedCoffeeWithoutShotsRemainsReadableButUnavailableInRecents() throws {
        let snapshot = DrinkCatalogueSnapshot(
            drinkID: "iced-coffee", drinkName: "Iced coffee", caffeineVariant: .regular, shotCount: nil,
            hydrationContribution: 247.5, caffeineAmount: nil,
            catalogueVersion: "development-3", calculationVersion: "2", catalogueSchemaVersion: 2
        )
        let entry = DrinkEntry(amount: DrinkAmount(value: 250, unit: .milliliters),
                               date: Date(timeIntervalSince1970: 1000), catalogueSnapshot: snapshot)
        let restored = try #require(PersistentDrinkEntry(drinkEntry: entry).drinkEntry())
        let store = WateredStore(entries: [restored])
        #expect(store.recentDrinkOptions(in: try DrinkCatalogueLoader().load()).isEmpty)
        #expect(store.entries.first?.catalogueSnapshot == snapshot)
    }

    // GIVEN fractional and negative contribution ratios across locales,
    // THEN contribution labels round down to one decimal while progress keeps its separate percentage formatting.
    @Test func contributionDisplayRoundsDownWithoutChangingProgressFormatting() {
        let formatter = ProgressFormatter()
        let locale = Locale(identifier: "en_US")
        for (ratio, expected) in [(0.906, "90.6%"), (0.981, "98.1%"), (0.994, "99.4%"), (0.90699, "90.6%"), (1.0, "100%"), (0.0, "0%"), (-0.3019, "-30.2%")] {
            #expect(formatter.contributionPercentageString(from: ratio, locale: locale) == expected)
        }
        #expect(formatter.contributionPercentageString(from: 0.90699, locale: Locale(identifier: "de_DE")).contains("90,6"))
        #expect(formatter.percentageString(from: 0.906) == "91%")
    }
}
