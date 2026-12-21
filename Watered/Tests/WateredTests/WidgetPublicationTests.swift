import Foundation
import SwiftData
import Testing
@testable import Watered

@MainActor
struct WidgetPublicationTests {
    private let now = Date(timeIntervalSince1970: 1_795_867_200)
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return value
    }
    private var settings: AppSettings {
        AppSettings(displayUnit: .milliliters,
                    dailyHydrationGoal: HydrationGoal(amount: DrinkAmount(value: 2000, unit: .milliliters)))
    }
    private enum Failure: Error { case injected }

    // MARK: - Store and Cache Fixtures

    private func container() throws -> ModelContainer {
        try ModelContainer(for: PrimaryStoreConfiguration.schema,
                           configurations: [PrimaryStoreConfiguration.configuration(inMemory: true)])
    }

    private func entry() -> DrinkEntry {
        DrinkEntryFixture.make(drinkID: "still-water", drinkName: "Water", hydrationRule: .ratio(1),
                               amount: DrinkAmount(value: 250, unit: .milliliters), date: now)
    }

    @MainActor
    private final class Cache {
        var summary: WidgetSummaryReadResult = .unavailable
        var writes = 0
        var reloads = 0
        var fails = false
        var scheduled: [@MainActor () -> Void] = []

        /// Builds a publisher whose reload requests stay queued until the test flushes them.
        ///
        /// - Parameters:
        ///   - now: Fixed clock for derivation and cache validation.
        ///   - calendar: Calendar defining the fixture’s local day.
        func coordinator(now: Date, calendar: Calendar) -> WidgetPublicationCoordinator {
            WidgetPublicationCoordinator(read: { date, calendar in
                guard case .available(let summary) = self.summary,
                      summary.isValid(at: date, calendar: calendar) else { return .unavailable }
                return self.summary
            }, write: { summary, _, _ in
                if self.fails { throw Failure.injected }
                self.writes += 1
                self.summary = .available(summary)
            }, reload: {
                #expect(self.writes > 0)
                self.reloads += 1
            }, schedule: { self.scheduled.append($0) }, clock: { now }, calendar: { calendar })
        }

        var value: WidgetSummary? {
            if case .available(let summary) = summary { return summary }
            return nil
        }

        func flush() {
            let actions = scheduled
            scheduled = []
            actions.forEach { $0() }
        }
    }

    // MARK: - Shared History and Settings

    /// Widget publication reads the app's history store without needing local Health model membership.
    /// - Throws: Container, settings or drink save errors.
    @Test func publishesFromSeparateAppStores() throws {
        let stores = try AppStores.inMemory()
        let context = ModelContext(stores.history)
        _ = try AppSettingsPersistence.loadOrCreate(defaults: settings, in: context, at: now)
        let client = FakeHealthKitClient(statuses: [.water: .authorized])
        try HealthExportPersistence.setEnabled(true, in: ModelContext(stores.health))
        _ = try SeparatedDrinkSave.save(entry(), history: stores.history, health: stores.health, client: client)
        let cache = Cache()
        let publisher = cache.coordinator(now: now, calendar: calendar)
        publisher.reconcile(in: stores.history)
        #expect(cache.value?.hydrationMillilitres == 250)
        #expect(cache.value?.goalMillilitres == 2000)
        #expect(try ModelContext(stores.health).fetchCount(FetchDescriptor<PersistentHealthSyncPreference>()) == 1)
    }

    @Test func importedCopiesCountOnceAndAnyDeletionMarkerHidesThem() throws {
        let stores = try AppStores.inMemory()
        let context = ModelContext(stores.history)
        _ = try AppSettingsPersistence.loadOrCreate(defaults: settings, in: context, at: now)
        let drink = entry()
        let copy = PersistentDrinkEntry(drinkEntry: drink)
        context.insert(PersistentDrinkEntry(drinkEntry: drink))
        context.insert(copy)
        try context.save()

        let cache = Cache()
        let publisher = cache.coordinator(now: now, calendar: calendar)
        publisher.reconcile(in: stores.history)
        #expect(cache.value?.hydrationMillilitres == 250)

        copy.deletedAt = now
        try context.save()
        publisher.reconcile(in: stores.history)
        #expect(cache.value?.hydrationMillilitres == 0)
    }

    /// App loading and widget publication must select the same restored preference over defaults.
    /// - Throws: A synthetic container, fetch or save error.
    @Test func duplicateSettingsMatchAppSelection() throws {
        let container = try container()
        let context = ModelContext(container)
        _ = try AppSettingsPersistence.loadOrCreate(defaults: settings, in: context, at: now)
        let restored = PersistentAppSettings(displayUnitID: "imperialFluidOunces",
            dailyGoalValue: 3100, dailyGoalUnitID: "milliliters",
            createdAt: now.addingTimeInterval(-100), updatedAt: now.addingTimeInterval(-50))
        context.insert(restored)
        try context.save()
        let applied = try AppSettingsPersistence.loadOrCreate(defaults: settings, in: context)
        #expect(applied === restored)
        let cache = Cache()
        cache.coordinator(now: now, calendar: calendar).reconcile(in: container)
        #expect(cache.value?.goalMillilitres == 3100)
        #expect(cache.value?.displayUnit == applied.displayUnitID)
        #expect(try context.fetchCount(FetchDescriptor<PersistentHydrationGoalChange>()) == 1)
    }

    // MARK: - Save and Publication Failures

    /// Checks that only the primary save determines submission success.
    ///
    /// - Parameter method: Form or recent shortcut used to submit the same fixture.
    @Test(arguments: [AddDrinkSubmissionMethod.form, .recent])
    func saveFailureAndPublicationFailureHaveIndependentOutcomes(method: AddDrinkSubmissionMethod) throws {
        let container = try container()
        let context = ModelContext(container)
        _ = try AppSettingsPersistence.loadOrCreate(defaults: self.settings, in: context, at: now)
        let cache = Cache()
        let coordinator = cache.coordinator(now: now, calendar: calendar)
        coordinator.reconcile(in: container)
        cache.flush()
        let initial = cache.summary
        let store = WateredStore()
        let analytics = Events()
        let handler = DrinkSubmissionHandler(store: store, analytics: analytics)
        let drink = entry()
        #expect(throws: Failure.self) {
            try handler.submit(drink, method: method) { entry in
                try coordinator.committing(in: container) {
                    try DrinkEntryPersistence.save(entry, in: context, beforeSave: { throw Failure.injected })
                }
            }
        }
        #expect(cache.summary == initial)
        #expect(cache.writes == 1)
        #expect(store.entries.isEmpty && analytics.events.isEmpty)

        cache.fails = true
        try handler.submit(drink, method: method) { entry in
            try coordinator.committing(in: container) { try DrinkEntryPersistence.save(entry, in: context) }
        }
        #expect(store.entries.count == 1)
        #expect(analytics.events == [.drinkAdded(method: method == .form ? .form : .recent)])
        #expect(cache.summary == initial)
        #expect(cache.reloads == 1 && cache.scheduled.isEmpty)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 1)
        cache.fails = false
        coordinator.reconcile(in: container) // foreground retry, not another submission
        #expect(cache.value?.hydrationMillilitres == 250)
        cache.flush()
        #expect(cache.reloads == 2)
        #expect(store.entries.count == 1 && analytics.events.count == 1)
    }

    @Test func failedFinalProtectionCheckRetriesEvenWhenPublishedBytesMatch() throws {
        let container = try container()
        let context = ModelContext(container)
        _ = try AppSettingsPersistence.loadOrCreate(defaults: settings, in: context, at: now)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let reader = WidgetSummaryReader(directory: { directory })
        let destination = directory.appendingPathComponent(WidgetSummaryContainer.fileName)
        var finalChecks = 0
        let writer = WidgetSummaryWriter(directory: { directory }, verifyProtection: { url in
            guard url == destination else { return }
            finalChecks += 1
            if finalChecks == 1 { throw WidgetSummaryWriter.Failure.protectionMismatch }
        })
        var reloads = 0
        let coordinator = WidgetPublicationCoordinator(
            read: { reader.read(at: $0, calendar: $1) },
            write: { try writer.write($0, at: $1, calendar: $2) },
            reload: { reloads += 1 },
            schedule: { _ in },
            clock: { now },
            calendar: { calendar }
        )

        try coordinator.committing(in: container) { try DrinkEntryPersistence.save(entry(), in: context) }

        // The rename succeeded before the injected error. The next read sees matching bytes.
        guard case .available(let cached) = reader.read(at: now, calendar: calendar) else {
            Issue.record("Expected the final file to be readable after the failed check")
            return
        }
        #expect(cached.hydrationMillilitres == 250)
        #expect(finalChecks == 1)
        coordinator.flushReload()
        #expect(reloads == 0)

        coordinator.reconcile(in: container)
        coordinator.flushReload()
        #expect(finalChecks == 2)
        #expect(reloads == 1)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 1)

        coordinator.reconcile(in: container)
        coordinator.flushReload()
        #expect(finalChecks == 2)
        #expect(reloads == 1)
    }

    // MARK: - Committed Changes

    @Test func reconciliationIgnoresUnsavedDrinksAndGoalChanges() throws {
        let container = try container()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let settings = try AppSettingsPersistence.loadOrCreate(defaults: self.settings, in: context, at: now)
        let cache = Cache()
        let coordinator = cache.coordinator(now: now, calendar: calendar)
        coordinator.reconcile(in: container)
        let original = cache.summary
        settings.dailyGoalValue = 9999
        context.insert(PersistentDrinkEntry(drinkEntry: entry()))
        coordinator.reconcile(in: container)
        #expect(cache.summary == original)
    }

    @Test func goalAndUnitsPublishOnlyAfterSuccessfulSaves() throws {
        let container = try container()
        let context = ModelContext(container)
        let savedSettings = try AppSettingsPersistence.loadOrCreate(defaults: settings, in: context, at: now)
        let cache = Cache()
        let coordinator = cache.coordinator(now: now, calendar: calendar)
        let goal = HydrationGoal(amount: DrinkAmount(value: 3000, unit: .milliliters))
        try coordinator.committing(in: container) {
            try AppSettingsPersistence.saveGoal(goal, source: .manual, settings: savedSettings, in: context, at: now)
        }
        #expect(cache.value?.goalMillilitres == 3000)
        #expect(throws: Failure.self) {
            try coordinator.committing(in: container) {
                try AppSettingsPersistence.saveDisplayUnit(.usFluidOunces, settings: savedSettings, in: context,
                                                           beforeSave: { throw Failure.injected })
            }
        }
        #expect(cache.value?.displayUnit == LiquidUnit.milliliters.persistenceIdentifier)
        try coordinator.committing(in: container) {
            try AppSettingsPersistence.saveDisplayUnit(.imperialFluidOunces, settings: savedSettings, in: context)
        }
        #expect(cache.value?.displayUnit == LiquidUnit.imperialFluidOunces.persistenceIdentifier)
        #expect(try context.fetchCount(FetchDescriptor<PersistentHydrationGoalChange>()) == 2)
    }

    @Test func deletionPublishesOnlyAfterSaveAndBulkDeletionKeepsSettings() throws {
        let container = try container()
        let context = ModelContext(container)
        let defaults = AppSettings(displayUnit: .imperialFluidOunces,
            dailyHydrationGoal: HydrationGoal(amount: DrinkAmount(value: 3000, unit: .milliliters)))
        _ = try AppSettingsPersistence.loadOrCreate(defaults: defaults, in: context, at: now)
        let cache = Cache()
        let coordinator = cache.coordinator(now: now, calendar: calendar)
        for _ in 0..<3 {
            try coordinator.committing(in: container) { try DrinkEntryPersistence.save(entry(), in: context) }
        }
        #expect(cache.value?.hydrationMillilitres == 750)
        let rows = try context.fetch(FetchDescriptor<PersistentDrinkEntry>())
        #expect(throws: Failure.self) {
            try coordinator.committing(in: container) {
                try DrinkEntryPersistence.delete(rows, in: context, beforeSave: { throw Failure.injected })
            }
        }
        #expect(cache.value?.hydrationMillilitres == 750)
        let freshRows = try context.fetch(FetchDescriptor<PersistentDrinkEntry>())
        let first = try #require(freshRows.first)
        try coordinator.committing(in: container) { try DrinkEntryPersistence.delete([first], in: context) }
        #expect(cache.value?.hydrationMillilitres == 500)
        // The existing explicit Debug reset uses this same deletion boundary; synthetic data only.
        try coordinator.committing(in: container) {
            try DrinkEntryPersistence.delete(context.fetch(FetchDescriptor<PersistentDrinkEntry>()), in: context)
        }
        #expect(cache.value?.hydrationMillilitres == 0)
        #expect(cache.value?.remainingMillilitres == 3000)
        #expect(cache.value?.displayUnit == LiquidUnit.imperialFluidOunces.persistenceIdentifier)
        #expect(try context.fetchCount(FetchDescriptor<PersistentHydrationGoalChange>()) == 1)
        #expect(cache.scheduled.count == 1)
        cache.flush()
        #expect(cache.reloads == 1)
    }

    // MARK: - Reconciliation and Retry

    @Test func launchCrashGapMissingCacheAndLateReconciliationUseLatestCommit() throws {
        let container = try container()
        let context = ModelContext(container)
        _ = try AppSettingsPersistence.loadOrCreate(defaults: self.settings, in: context, at: now)
        try DrinkEntryPersistence.save(entry(), in: context) // simulated termination before publication
        let cache = Cache()
        let coordinator = cache.coordinator(now: now, calendar: calendar)
        coordinator.reconcile(in: container)
        #expect(cache.value?.hydrationMillilitres == 250)
        for _ in 0..<10 {
            try coordinator.committing(in: container) { try DrinkEntryPersistence.save(entry(), in: context) }
        }
        coordinator.reconcile(in: container) // delayed trigger reads latest state, never an old capture
        #expect(cache.value?.hydrationMillilitres == 2750)
        #expect(cache.writes == 11 && cache.scheduled.count == 1)
        coordinator.flushReload() // app leaving foreground before the coalescing delay
        #expect(cache.reloads == 1)
        cache.flush() // delayed callback must not duplicate that request
        #expect(cache.reloads == 1)
        cache.summary = .unavailable // missing/unreadable cache even though last write succeeded
        coordinator.reconcile(in: container)
        #expect(cache.value?.hydrationMillilitres == 2750 && cache.writes == 12)
        cache.flush()
        #expect(cache.reloads == 2)
    }

    @Test func nextCommitRetriesAndRetainedDeletedRowsNeverContribute() throws {
        let container = try container()
        let context = ModelContext(container)
        _ = try AppSettingsPersistence.loadOrCreate(defaults: self.settings, in: context, at: now)
        let cache = Cache()
        let coordinator = cache.coordinator(now: now, calendar: calendar)
        cache.fails = true
        try coordinator.committing(in: container) { try DrinkEntryPersistence.save(entry(), in: context) }
        #expect(cache.summary == .unavailable && cache.scheduled.isEmpty)
        cache.fails = false
        try coordinator.committing(in: container) { try DrinkEntryPersistence.save(entry(), in: context) }
        #expect(cache.value?.hydrationMillilitres == 500)
        // A Health cleanup tombstone remains persisted but must not contribute to the widget.
        let retained = try #require(context.fetch(FetchDescriptor<PersistentDrinkEntry>()).first)
        try coordinator.committing(in: container) {
            retained.deletedAt = now
            try context.save()
        }
        #expect(cache.value?.hydrationMillilitres == 250)
        #expect(try context.fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 2)
        cache.flush()
        #expect(cache.reloads == 1)
    }

    @Test func unrestorableRowsDoNotBlockVisibleTodayEntries() throws {
        let container = try container()
        let context = ModelContext(container)
        _ = try AppSettingsPersistence.loadOrCreate(defaults: settings, in: context, at: now)
        let validDrink = entry()
        try DrinkEntryPersistence.save(validDrink, in: context)

        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: now))
        for date in [yesterday, now] {
            let legacy = PersistentDrinkEntry(drinkEntry: entry())
            legacy.loggedAt = date
            legacy.catalogueVersion = nil
            context.insert(legacy)
        }
        try context.save()

        let cache = Cache()
        let coordinator = cache.coordinator(now: now, calendar: calendar)
        coordinator.reconcile(in: container)

        #expect(cache.value?.hydrationMillilitres == 250)
        #expect(cache.scheduled.count == 1)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 3)
    }

    // MARK: - Calendar Changes

    @Test func rolloverAndTimeZoneReconciliationRecalculateWithoutChangingTimestamps() throws {
        let container = try container()
        let context = ModelContext(container)
        _ = try AppSettingsPersistence.loadOrCreate(defaults: self.settings, in: context, at: now)
        let drink = entry()
        try DrinkEntryPersistence.save(drink, in: context)
        let cache = Cache()
        let first = cache.coordinator(now: now, calendar: calendar)
        first.reconcile(in: container)
        let nextDay = try #require(calendar.dateInterval(of: .day, for: now)).end
        let next = cache.coordinator(now: nextDay, calendar: calendar)
        next.reconcile(in: container)
        #expect(cache.value?.hydrationMillilitres == 0)
        #expect(cache.value?.dayStart == nextDay.timeIntervalSince1970)
        var changed = calendar
        changed.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let moved = cache.coordinator(now: now, calendar: changed)
        moved.reconcile(in: container)
        #expect(cache.value?.timeZoneIdentifier == changed.timeZone.identifier)
        #expect(cache.value?.hydrationMillilitres == 250)
        #expect(try context.fetch(FetchDescriptor<PersistentDrinkEntry>()).first?.loggedAt == drink.loggedAt)
    }
}

// MARK: - Analytics Spy

@MainActor
private final class Events: AnalyticsClient {
    var events: [AnalyticsEvent] = []
    func track(_ event: AnalyticsEvent) { events.append(event) }
}
