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

    // MARK: - Drink Submission

    private enum Failure: Error { case interrupted }

    /// Checks each default drink against the catalogue and the reloaded Today totals.
    ///
    /// - Parameters:
    ///   - unit: Synced unit used to select the initial serving.
    ///   - drinkID: Enabled catalogue identifier selected before committing.
    @Test(arguments: LiquidUnit.allCases, ["still-water", "energy-drink", "sports-drink", "electrolyte-drink"])
    func savesSelectedDrinkAndUpdatesToday(unit: LiquidUnit, drinkID: String) throws {
        let store = try WatchLocalStore(inMemory: true)
        let context = ModelContext(store.container)
        context.insert(PersistentAppSettings(displayUnitID: unit.persistenceIdentifier,
            dailyGoalValue: 2000, dailyGoalUnitID: "milliliters"))
        try context.save()
        let draft = WatchQuickLog(unit: unit, enabledDrinkIDs: AppSettings.defaultWatchDrinkIDs)
        draft.selectedDrinkID = drinkID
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
        #expect(try context.fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 1)
    }

    @Test func selectedPillAndCrownAmountPersistOnce() throws {
        let store = try WatchLocalStore(inMemory: true)
        let catalogue = try DrinkCatalogueLoader().load()
        let draft = WatchQuickLog(unit: .milliliters, enabledDrinkIDs: ["energy-drink"])
        draft.selectedDrinkID = "energy-drink"
        draft.amountIndex = try #require(draft.amounts.firstIndex(of: 330))
        for expected in [true, false] {
            let saved = try draft.save(catalogue: { catalogue }, persist: { try store.save($0) })
            #expect(saved == expected)
        }
        let context = ModelContext(store.container)
        let rows = try context.fetch(FetchDescriptor<PersistentDrinkEntry>())
        #expect(rows.count == 1)
        let entry = try #require(rows.first?.drinkEntry())
        #expect(entry.drinkID == "energy-drink")
        #expect(entry.amount.value == 330)
        #expect(entry.amount.unit == .milliliters)
    }

    // MARK: - Save Failures and Retry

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
        #expect(draft.savedEntry?.id == attempted?.id)
        #expect(draft.savedEntry?.catalogueSnapshot == attempted?.catalogueSnapshot)
        #expect(try ModelContext(store.container).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 1)
    }

    @Test func changingFailedSelectionResolvesANewEntry() throws {
        let draft = WatchQuickLog(unit: .milliliters)
        var firstID: UUID?
        #expect(throws: Failure.self) {
            try draft.save(catalogue: { try DrinkCatalogueLoader().load() }, persist: {
                firstID = $0.id
                throw Failure.interrupted
            })
        }
        draft.selectedAmount = 150
        let store = try WatchLocalStore(inMemory: true)
        try draft.save(catalogue: { try DrinkCatalogueLoader().load() }, persist: { try store.save($0) })
        #expect(draft.savedEntry?.id != firstID)
        #expect(draft.savedEntry?.amount.value == 150)
        #expect(draft.savedEntry?.catalogueSnapshot.hydrationContribution == 150)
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

    @Test func selectedDrinkRetriesCapturedFactsAndChangingDrinkCreatesFreshEntry() throws {
        let catalogue = try DrinkCatalogueLoader().load()
        let draft = WatchQuickLog(unit: .milliliters, enabledDrinkIDs: AppSettings.defaultWatchDrinkIDs)
        draft.selectedDrinkID = "energy-drink"
        draft.selectedAmount = 500
        var attempted: DrinkEntry?
        #expect(throws: Failure.self) {
            try draft.save(catalogue: { catalogue }, persist: {
                attempted = $0
                throw Failure.interrupted
            })
        }
        #expect(draft.selectedDrinkID == "energy-drink")
        #expect(draft.selectedAmount == 500)
        #expect(throws: Failure.self) {
            try draft.save(catalogue: { throw Failure.interrupted }, persist: {
                #expect($0.id == attempted?.id)
                #expect($0.catalogueSnapshot == attempted?.catalogueSnapshot)
                throw Failure.interrupted
            })
        }
        draft.selectedDrinkID = "sports-drink"
        let store = try WatchLocalStore(inMemory: true)
        try draft.save(catalogue: { catalogue }, persist: { try store.save($0) })
        let saved = try #require(draft.savedEntry)
        #expect(saved.id != attempted?.id)
        #expect(saved.amount.value == 500)
        #expect(saved.catalogueSnapshot == (try DrinkCatalogueSnapshotResolver(catalogue: catalogue)
            .resolve(drinkID: "sports-drink", amount: saved.amount)))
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
