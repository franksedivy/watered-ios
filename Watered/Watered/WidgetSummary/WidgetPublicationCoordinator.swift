import Foundation
import Observation
import SwiftData
import WidgetKit

/// Reads committed records synchronously on the main actor; no captured draft or queued
/// snapshot can overtake a newer save. Cache failures never escape into primary actions.
@MainActor
@Observable
final class WidgetPublicationCoordinator {
    private let read: (Date, Calendar) -> WidgetSummaryReadResult
    private let write: (WidgetSummary, Date, Calendar) throws -> Void
    private let reload: () -> Void
    private let schedule: (@escaping @MainActor () -> Void) -> Void
    private let clock: () -> Date
    private let calendar: () -> Calendar
    private var reloadPending = false
    private var publicationNeedsRetry = false

    init(read: @escaping (Date, Calendar) -> WidgetSummaryReadResult,
         write: @escaping (WidgetSummary, Date, Calendar) throws -> Void,
         reload: @escaping () -> Void,
         schedule: @escaping (@escaping @MainActor () -> Void) -> Void = { action in
             Task { @MainActor in
                 try? await Task.sleep(for: .milliseconds(250))
                 action()
             }
         },
         clock: @escaping () -> Date = { .now }, calendar: @escaping () -> Calendar = { .current }) {
        self.read = read
        self.write = write
        self.reload = reload
        self.schedule = schedule
        self.clock = clock
        self.calendar = calendar
    }

    static func production() -> WidgetPublicationCoordinator {
        let writer = WidgetSummaryWriter.production()
        let reader = WidgetSummaryReader.production()
        return WidgetPublicationCoordinator(read: { reader.read(at: $0, calendar: $1) },
                                            write: { try writer.write($0, at: $1, calendar: $2) },
                                            reload: { WidgetCenter.shared.reloadTimelines(ofKind: WidgetTimelinePolicy.kind) })
    }

    /// The mutation must return only after its primary save. A failed action never publishes.
    @discardableResult
    func committing<Value>(in container: ModelContainer, _ action: () throws -> Value) rethrows -> Value {
        let value = try action()
        reconcile(in: container)
        return value
    }

    /// Repairs launch/crash gaps and retries on foreground or the next committed action.
    /// A fresh context excludes unsaved UI records and never creates settings or goal history.
    func reconcile(in container: ModelContainer) {
        do {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            let settingsRows = try context.fetch(FetchDescriptor<PersistentAppSettings>())
            guard let settings = AppSettingsResolver.preferred(in: settingsRows)?.appSettings() else {
                wateredLog("Widget publication skipped: committed settings unavailable.")
                return
            }
            let now = clock()
            let calendar = calendar()
            guard let day = calendar.dateInterval(of: .day, for: now) else {
                wateredLog("Widget publication skipped: current day unavailable.")
                return
            }
            let start = day.start
            let end = day.end
            let todayRows = try context.fetch(FetchDescriptor<PersistentDrinkEntry>(
                predicate: #Predicate { $0.deletedAt == nil && $0.loggedAt >= start && $0.loggedAt < end },
                sortBy: [SortDescriptor(\.loggedAt)]
            ))
            // Match Today: rows that cannot be restored are outside its visible history.
            let entries = todayRows.compactMap { $0.drinkEntry() }
            if entries.count != todayRows.count {
                wateredLog("Widget summary skipped unreadable entries, matching Today.")
            }
            guard case .available(let summary) = WidgetSummaryDerivation.derive(
                committedEntries: entries, appliedSettings: settings, at: now, calendar: calendar
            ) else {
                wateredLog("Widget publication skipped: derived summary invalid.")
                return
            }
            if !publicationNeedsRetry, case .available(let previous) = read(now, calendar),
               previous.isValid(at: now, calendar: calendar), previous.hasSameContent(as: summary) {
                wateredLog("Widget publication skipped: current summary unchanged.")
                return
            }
            // A write can replace the cache before its final protection check throws.
            // Matching bytes cannot substitute for a completed publication.
            publicationNeedsRetry = true
            try write(summary, now, calendar)
            publicationNeedsRetry = false
            wateredLog("Widget summary published.")
            guard !reloadPending else { return }
            reloadPending = true
            schedule { [weak self] in
                self?.flushReload()
            }
        } catch WidgetSummaryWriter.Failure.containerUnavailable {
            wateredLog("Widget publication failed: shared container unavailable.")
        } catch WidgetSummaryWriter.Failure.protectionMismatch {
            wateredLog("Widget publication failed: file protection verification failed.")
        } catch WidgetSummaryWriter.Failure.replacementFailed {
            wateredLog("Widget publication failed: atomic replacement failed.")
        } catch {
            wateredLog("Widget publication failed: read or write unsuccessful.")
        }
    }

    /// Deliver a pending request before the app becomes inactive; a delayed callback becomes a no-op.
    func flushReload() {
        guard reloadPending else { return }
        reloadPending = false
        reload()
        wateredLog("Widget timeline reload requested.")
    }
}
