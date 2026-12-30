import Foundation
import SwiftData
import Testing
@testable import Watered

@MainActor
struct WatchQuickLogTests {

    // MARK: - Crown and Ruler

    @Test(arguments: LiquidUnit.allCases)
    func crownUsesPhonePresetsAndStopsAtBothEnds(unit: LiquidUnit) {
        let draft = WatchQuickLog(unit: unit)
        let phone = AddDrinkVolumeSelection(value: draft.selectedAmount, unit: unit)
        let stops = phone.options(in: unit)
        #expect(stops[draft.amountIndex] == draft.selectedAmount)
        for (index, amount) in stops.enumerated() {
            draft.amountIndex = index
            #expect(draft.selectedAmount == amount)
            #expect(draft.fillFraction == amount / (unit == .milliliters ? 1000 : 32))
        }
        draft.amountIndex += 1
        #expect(draft.selectedAmount == stops.last)
        draft.amountIndex = -1
        #expect(draft.amountIndex == 0)
    }

    @Test(arguments: LiquidUnit.allCases)
    func addRulerMarksMatchCrownAmounts(unit: LiquidUnit) {
        let draft = WatchQuickLog(unit: unit)
        let major = draft.scaleTicks.filter { $0.label != nil }
        let labels = unit == .milliliters ? ["250ml", "500ml", "750ml"] : ["8oz", "16oz", "24oz"]
        #expect(major.compactMap(\.label) == labels)
        #expect(major.map(\.fraction) == [0.25, 0.5, 0.75])
        #expect(draft.fillFraction == 0.25)
        draft.amountIndex = draft.amounts.count - 1
        #expect(draft.fillFraction == 1)
    }

    // GIVEN an untouched Watch draft,
    // WHEN switching drinks before and after a deliberate Crown change,
    // THEN defaults follow the drink until the chosen amount takes precedence.
    @Test(arguments: LiquidUnit.allCases)
    func espressoAndWaterKeepCrownAligned(unit: LiquidUnit) throws {
        let catalogue = try DrinkCatalogueLoader().load()
        let draft = WatchQuickLog(unit: unit, enabledDrinkIDs: ["espresso", "latte"], catalogue: catalogue)
        let presets = AddDrinkVolumeSelection.presets(for: unit)
        let espresso = Measurement(value: 30, unit: UnitVolume.milliliters).converted(to: unit.foundationUnit)
        let latte = Measurement(value: 250, unit: UnitVolume.milliliters).converted(to: unit.foundationUnit)
        draft.selectedDrinkID = "espresso"
        #expect(draft.amounts == [espresso.value] + presets)
        #expect(draft.selectedAmount == espresso.value)
        #expect(draft.amountIndex == 0)
        draft.amountIndex = 0
        draft.selectedDrinkID = "still-water"
        #expect(draft.selectedAmount == espresso.value)
        #expect(draft.amounts[draft.amountIndex] == espresso.value)
        draft.selectedDrinkID = "latte"
        #expect(draft.selectedAmount == latte.value)
        #expect(draft.amounts[draft.amountIndex] == latte.value)

        draft.amountIndex = draft.amounts.count - 1
        draft.selectedDrinkID = "espresso"
        #expect(draft.selectedAmount == presets.last)
        #expect(draft.amountIndex == presets.count)
        draft.amountIndex = 0
        draft.selectedDrinkID = "latte"
        #expect(draft.selectedAmount == espresso.value)
        #expect(draft.amounts[draft.amountIndex] == espresso.value)
    }

    // GIVEN an enabled drink whose serving is missing from the ml presets,
    // WHEN its serving is selected on the Crown and saved in any display unit,
    // THEN history retains the exact catalogue millilitres.
    @Test(arguments: LiquidUnit.allCases)
    func catalogueServingsSurviveSave(unit: LiquidUnit) throws {
        let catalogue = try DrinkCatalogueLoader().load()
        let store = try WatchLocalStore(inMemory: true)
        let servings: [String: Double] = [
            "espresso": 30, "wine": 175, "sparkling-wine": 125,
            "fortified-wine": 50, "spirits": 25, "liqueur": 25
        ]
        for (id, ml) in servings {
            let draft = WatchQuickLog(unit: unit, enabledDrinkIDs: [id], catalogue: catalogue)
            draft.selectedDrinkID = id
            let stop = Measurement(value: ml, unit: UnitVolume.milliliters).converted(to: unit.foundationUnit)
            #expect(draft.selectedAmount == stop.value)
            #expect(draft.amounts[draft.amountIndex] == stop.value)
            if id == "espresso" {
                draft.amountIndex += 1
                draft.amountIndex -= 1
            }
            #expect(try draft.save(catalogue: { catalogue }, persist: { try store.save($0) }))
        }
        let rows = try ModelContext(store.container).fetch(FetchDescriptor<PersistentDrinkEntry>())
        #expect(rows.count == servings.count)
        for row in rows {
            let entry = try #require(row.drinkEntry())
            #expect(entry.amount.unit == .milliliters)
            #expect(entry.amount.value == servings[entry.drinkID])
        }
    }

    // MARK: - Drink Submission

    private enum Failure: Error { case interrupted }

    /// Checks each default drink against the catalogue and the reloaded Today totals.
    ///
    /// - Parameters:
    ///   - unit: Synced unit used to select the initial serving.
    ///   - drinkID: Enabled catalogue identifier selected before committing.
    ///   - crownAmount: Optional serving selected on the Crown instead of the initial amount.
    // GIVEN a synced unit and an enabled drink,
    // WHEN the default serving or a Crown selection is submitted twice,
    // THEN one entry with the selected amount and captured facts contributes to Today.
    @Test(arguments: LiquidUnit.allCases.flatMap { unit in
        ["still-water", "energy-drink", "sports-drink", "electrolyte-drink"].map { (unit, $0, Double?.none) }
    } + [(.milliliters, "energy-drink", 330)])
    func savesSelectedDrinkAndUpdatesToday(unit: LiquidUnit, drinkID: String, crownAmount: Double?) throws {
        let store = try WatchLocalStore(inMemory: true)
        let context = ModelContext(store.container)
        context.insert(PersistentAppSettings(displayUnitID: unit.persistenceIdentifier,
            dailyGoalValue: 2000, dailyGoalUnitID: "milliliters"))
        try context.save()
        let enabled = crownAmount == nil ? AppSettings.defaultWatchDrinkIDs : [drinkID]
        let draft = WatchQuickLog(unit: unit, enabledDrinkIDs: enabled)
        draft.selectedDrinkID = drinkID
        if let crownAmount {
            draft.amountIndex = try #require(draft.amounts.firstIndex(of: crownAmount))
        }
        let expectedAmount = crownAmount ?? draft.selectedAmount
        let catalogue = try DrinkCatalogueLoader().load()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(try draft.save(catalogue: { catalogue }, persist: { try store.save($0) }, now: { date }))
        let saved = try #require(draft.savedEntry)
        let expected = try DrinkCatalogueSnapshotResolver(catalogue: catalogue)
            .resolve(drinkID: drinkID, amount: saved.amount)
        #expect(saved.catalogueSnapshot == expected)
        #expect(saved.amount.unit == unit)
        #expect(saved.loggedAt == date && saved.createdAt == date && saved.updatedAt == date)
        let history = try #require(try WatchTodayHistory.load(from: store.container))
        #expect(history.snapshot(at: date).drinkCount == 1)
        #expect(history.snapshot(at: date).totalHydrationVolume?.value == expected.hydrationContribution)
        #expect(history.drinks(on: date).first?.id == saved.id)
        #expect(try !draft.save(catalogue: { catalogue }, persist: { try store.save($0) }))
        let rows = try ModelContext(store.container).fetch(FetchDescriptor<PersistentDrinkEntry>())
        #expect(rows.count == 1)
        let restored = try #require(rows.first?.drinkEntry())
        #expect(restored.drinkID == drinkID)
        #expect(restored.amount.value == expectedAmount)
        #expect(restored.amount.unit == unit)
    }

    // MARK: - Save Failures and Retry

    // GIVEN a selected serving whose first commit fails,
    // WHEN the unchanged draft is retried without catalogue access,
    // THEN one saved entry retains the original identity, timestamp and facts.
    @Test func failedCommitRetainsSelectionAndIdentityThenRetriesOnce() throws {
        let store = try WatchLocalStore(inMemory: true)
        let draft = WatchQuickLog(unit: .milliliters)
        draft.selectedAmount = 500
        var attempted: DrinkEntry?
        #expect(throws: Failure.self) {
            try draft.save(catalogue: { try DrinkCatalogueLoader().load() }, persist: { entry in
                attempted = entry
                #expect(draft.savedEntry == nil)
                try store.save(entry) { throw Failure.interrupted }
            })
        }
        #expect(draft.selectedAmount == 500)
        #expect(draft.savedEntry == nil)
        #expect(try ModelContext(store.container).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0)
        // Retry uses captured facts even if the catalogue cannot be loaded again.
        #expect(try draft.save(catalogue: { throw Failure.interrupted }, persist: { try store.save($0) }))
        let original = try #require(attempted)
        let saved = try #require(draft.savedEntry)
        #expect(saved.id == original.id)
        #expect(saved.loggedAt == original.loggedAt)
        #expect(saved.createdAt == original.createdAt)
        #expect(saved.catalogueSnapshot == original.catalogueSnapshot)
        #expect(try ModelContext(store.container).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 1)
    }

    @Test func catalogueFailureDoesNotWriteOrReportSuccess() throws {
        let draft = WatchQuickLog(unit: .milliliters)
        #expect(throws: Failure.self) {
            try draft.save(catalogue: { throw Failure.interrupted }, persist: { _ in
                Issue.record("Catalogue failure must not reach persistence")
            })
        }
        #expect(draft.savedEntry == nil)
        #expect(draft.selectedAmount == 250)
    }

    #if DEBUG
    @Test func diagnosticsFollowCommitAndIgnoreRepeatSubmission() throws {
        let store = try WatchLocalStore(inMemory: true)
        let draft = WatchQuickLog(unit: .milliliters)
        var events: [WatchQuickLog.SaveEvent] = []
        func record(_ event: WatchQuickLog.SaveEvent) {
            if event == .committed { #expect(draft.savedEntry != nil) }
            events.append(event)
        }

        #expect(throws: Failure.self) {
            try draft.save(catalogue: { throw Failure.interrupted },
                           persist: { _ in Issue.record("Unexpected write") }, log: record)
        }
        #expect(events == [.submitted, .preparationFailed])
        #expect(throws: Failure.self) {
            try draft.save(catalogue: { try DrinkCatalogueLoader().load() },
                           persist: { try store.save($0) { throw Failure.interrupted } }, log: record)
        }
        #expect(events.suffix(2) == [.retry, .persistenceFailed])
        #expect(!events.contains(.committed))
        #expect(try ModelContext(store.container).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0)

        for _ in 0..<2 {
            try draft.save(catalogue: { throw Failure.interrupted }, persist: {
                try store.save($0)
                #expect(!events.contains(.committed))
            }, log: record)
        }
        #expect(events == [.submitted, .preparationFailed, .retry, .persistenceFailed, .retry, .committed])
        #expect(try ModelContext(store.container).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 1)
    }
    #endif

    // MARK: - Offline Storage

    // GIVEN a drink logged on Apple Watch
    // WHEN the local history is reopened
    // THEN the device label and captured facts survive
    @Test func actualQuickLogSurvivesDiskReopen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("history.store")
        let saved = try saveAndRelease(at: url)
        let reopened = try WatchLocalStore(url: url)
        let rows = try ModelContext(reopened.container).fetch(FetchDescriptor<PersistentDrinkEntry>())
        let restored = try #require(PersistentDrinkEntry.visibleEntries(in: rows).first)
        #expect(rows.count == 1)
        #expect(restored.id == saved.id)
        #expect(restored.catalogueSnapshot == saved.catalogueSnapshot)
        #expect(restored.amount.value == saved.amount.value && restored.amount.unit == saved.amount.unit)
        #expect(restored.loggedAt == saved.loggedAt && restored.createdAt == saved.createdAt)
        #expect(restored.updatedAt == saved.updatedAt && restored.source == saved.source)
        #expect(restored.source == .appleWatch)
        #expect(restored.source.displayName == "Apple Watch")
    }

    // MARK: - Drink Availability and Selection

    @Test func enabledDrinksUseCatalogueOrderAndIgnoreUnknownIDs() throws {
        let catalogue = try DrinkCatalogueLoader().load()
        let draft = WatchQuickLog(unit: .milliliters,
            enabledDrinkIDs: ["sports-drink", "energy-drink", "unknown"])
        #expect(draft.availableDrinks(in: catalogue).map(\.id) ==
                ["still-water", "energy-drink", "sports-drink"])
        draft.selectedDrinkID = "cola"
        #expect(throws: DrinkCatalogueSnapshotResolver.ResolutionError.self) {
            try draft.save(catalogue: { catalogue }, persist: { _ in
                Issue.record("Disabled drink must not be persisted")
            })
        }
    }

    // GIVEN a failed save and an unchanged retry using the same captured facts,
    // WHEN the user changes just the drink or just the amount,
    // THEN the next save uses a fresh identity and recalculates the selected serving.
    @Test(arguments: [("still-water", "still-water", 150.0), ("energy-drink", "sports-drink", 500.0)])
    func changingFailedSelectionResolvesANewEntry(initialDrink: String, drinkID: String, amount: Double) throws {
        let catalogue = try DrinkCatalogueLoader().load()
        let draft = WatchQuickLog(unit: .milliliters, enabledDrinkIDs: AppSettings.defaultWatchDrinkIDs)
        draft.selectedDrinkID = initialDrink
        draft.selectedAmount = 500
        var attempted: DrinkEntry?
        #expect(throws: Failure.self) {
            try draft.save(catalogue: { catalogue }, persist: {
                attempted = $0
                throw Failure.interrupted
            })
        }
        let original = try #require(attempted)
        #expect(draft.selectedDrinkID == initialDrink)
        #expect(draft.selectedAmount == 500)
        #expect(throws: Failure.self) {
            try draft.save(catalogue: {
                Issue.record("An unchanged retry must reuse the captured entry")
                throw Failure.interrupted
            }, persist: {
                #expect($0.id == original.id)
                #expect($0.catalogueSnapshot == original.catalogueSnapshot)
                throw Failure.interrupted
            })
        }
        if drinkID == initialDrink {
            draft.selectedAmount = amount
        } else {
            draft.selectedDrinkID = drinkID
        }
        let store = try WatchLocalStore(inMemory: true)
        try draft.save(catalogue: { catalogue }, persist: { try store.save($0) })
        let saved = try #require(draft.savedEntry)
        #expect(saved.id != original.id)
        #expect(saved.amount.value == amount)
        #expect(saved.catalogueSnapshot == (try DrinkCatalogueSnapshotResolver(catalogue: catalogue)
            .resolve(drinkID: drinkID, amount: saved.amount)))
        if drinkID == "still-water" { #expect(saved.catalogueSnapshot.hydrationContribution == 150) }
        #expect(try !draft.save(catalogue: { catalogue }, persist: { try store.save($0) }))
    }

    // MARK: - Store Helpers

    /// Commits a draft and releases the writer before the caller reopens the store.
    ///
    /// - Parameter url: Temporary Watch history store.
    /// - Returns: The original saved entry for comparison after relaunch.
    /// - Throws: A storage, catalogue or fixture assertion failure.
    private func saveAndRelease(at url: URL) throws -> DrinkEntry {
        let container = try WatchLocalStore(url: url).container
        let writer = WatchLocalStore(container: container)
        let draft = WatchQuickLog(unit: .milliliters, enabledDrinkIDs: AppSettings.defaultWatchDrinkIDs)
        draft.selectedDrinkID = "electrolyte-drink"
        try draft.save(catalogue: { try DrinkCatalogueLoader().load() }, persist: { try writer.save($0) })
        return try #require(draft.savedEntry)
    }
}
