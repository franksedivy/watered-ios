import Foundation
import SwiftData

/// The latest committed iPhone history and preferences available on this Watch.
struct WatchTodayHistory {
    let settings: AppSettings
    let entries: [DrinkEntry]

    /// Reads the replica without seeding preferences or changing drink records.
    /// Returns nil until valid iPhone preferences are available. Fetch failures propagate.
    @MainActor
    static func load(from container: ModelContainer) throws -> WatchTodayHistory? {
        let context = ModelContext(container)
        let preferences = try context.fetch(FetchDescriptor<PersistentAppSettings>())
        guard let settings = AppSettingsResolver.preferred(in: preferences)?.appSettings() else { return nil }
        let rows = try context.fetch(FetchDescriptor<PersistentDrinkEntry>())
        return WatchTodayHistory(settings: settings, entries: PersistentDrinkEntry.visibleEntries(in: rows))
    }

    /// Summarizes saved entries for the supplied local calendar day.
    func snapshot(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> HydrationSnapshot {
        let today = entries.filter { calendar.isDate($0.loggedAt, inSameDayAs: date) }
        return HydrationTracker(entries: today, dailyGoal: settings.dailyHydrationGoal).snapshot
    }
}
