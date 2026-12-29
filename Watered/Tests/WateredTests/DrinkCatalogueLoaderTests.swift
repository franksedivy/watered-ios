//
//  DrinkCatalogueLoaderTests.swift
//  Watered
//
//  Created by Frank Sedivy on 10/10/2026.
//

import Foundation
import Testing
@testable import Watered

@MainActor
struct DrinkCatalogueLoaderTests {
    // GIVEN the catalogue resource bundled with the app,
    // WHEN the loader reads and validates it,
    // THEN the catalogue contains the expected categories and active water definitions.
    @Test func loadsBundledCatalogue() throws {
        let loader = DrinkCatalogueLoader()
        let catalogue = try loader.load()

        #expect(catalogue.schemaVersion == 6)
        #expect(!catalogue.version.isEmpty)
        #expect(catalogue.drinks.count == 60)
        #expect(catalogue.categories == [
            DrinkCategory(id: "water", name: "Water", sortOrder: 10),
            DrinkCategory(id: "coffee", name: "Coffee", sortOrder: 20),
            DrinkCategory(id: "tea", name: "Tea", sortOrder: 30),
            DrinkCategory(id: "juices", name: "Juices", sortOrder: 40),
            DrinkCategory(id: "soft-drinks", name: "Soft Drinks", sortOrder: 50),
            DrinkCategory(id: "wellness", name: "Wellness", sortOrder: 60),
            DrinkCategory(id: "sports-energy", name: "Sports & Energy", sortOrder: 70),
            DrinkCategory(id: "milk-alternatives", name: "Milk & Alternatives", sortOrder: 80),
            DrinkCategory(id: "alcohol", name: "Alcohol", sortOrder: 90),
            DrinkCategory(id: "other", name: "Other", sortOrder: 100)
        ])
        #expect(catalogue.drink(withID: "mineral-water") == nil)

        let expectedDrinks: [(id: String, ratio: Double)] = [
            ("still-water", 1.0),
            ("sparkling-water", 1.0),
            ("infused-water", 1.0),
            ("coconut-water", 0.95)
        ]

        let activeWaterDrinks = catalogue.activeDrinks(
            inCategoryID: "water"
        )

        let actualIDs = activeWaterDrinks.map({ drink in
            return drink.id
        })

        let expectedIDs = expectedDrinks.map({ expectedDrink in
            return expectedDrink.id
        })

        #expect(actualIDs == expectedIDs)

        for expectedDrink in expectedDrinks {
            let drink = try #require(
                catalogue.drink(withID: expectedDrink.id)
            )

            #expect(
                drink.hydrationContributionRule ==
                    .ratio(expectedDrink.ratio)
            )
        }
    }
    
    // GIVEN malformed JSON or an object missing required manifest fields,
    // WHEN the loader processes the data,
    // THEN it reports a decoding error instead of returning a catalogue.
    @Test(arguments: ["not valid JSON", "{}"])
    func rejectsUndecodableManifest(json: String) {
        let loader = DrinkCatalogueLoader()

        #expect(throws: DecodingError.self) {
            _ = try loader.load(
                from: Data(json.utf8),
                categoryData: { filename in
                    throw DrinkCatalogueLoader.LoadError.categoryResourceNotFound(filename)
                }
            )
        }
    }

    // GIVEN decodable catalogue JSON with an unsupported schema version,
    // WHEN the loader processes the data,
    // THEN it reports the validation error rather than exposing the catalogue.
    @Test func rejectsUnsupportedCatalogueSchema() {
        let json = """
        {
            "manifestVersion": 1,
            "schemaVersion": 7,
            "version": "test-1",
            "categories": []
        }
        """
        let loader = DrinkCatalogueLoader()
        let expectedError =
            DrinkCatalogue.ValidationError.unsupportedSchemaVersion(7)

        #expect(throws: expectedError) {
            _ = try loader.load(
                from: Data(json.utf8),
                categoryData: { filename in
                    throw DrinkCatalogueLoader.LoadError.categoryResourceNotFound(filename)
                }
            )
        }
    }
    
    // GIVEN the test bundle, which does not contain the app's catalogue resource,
    // WHEN the loader attempts to load its catalogue,
    // THEN it reports the explicit resource-not-found error.
    @Test func reportsMissingCatalogueResource() {
        let testBundle = Bundle(for: CatalogueTestBundleMarker.self)
        let loader = DrinkCatalogueLoader()

        #expect(throws: DrinkCatalogueLoader.LoadError.resourceNotFound) {
            _ = try loader.load(from: testBundle)
        }
    }
}
// MARK: - Helpers

/// Identified the unit-test bundle separately from the application bundle
private final class CatalogueTestBundleMarker: NSObject {}
