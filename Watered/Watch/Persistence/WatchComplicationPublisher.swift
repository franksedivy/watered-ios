import Foundation
import WidgetKit

/// Publishes only the history successfully read for Today. Cache failure never affects logging.
@MainActor
final class WatchComplicationPublisher {
    private let reader: WidgetSummaryReader
    private let writer: WidgetSummaryWriter
    private let reload: () -> Void
    private var needsRetry = false

    /// Connects publication to the Watch cache and WidgetKit.
    ///
    /// - Parameters:
    ///   - reader: Reads the last summary to avoid redundant writes.
    ///   - writer: Replaces the cache. Nil selects the production writer.
    ///   - reload: Requests a complication timeline refresh after a successful write.
    init(reader: WidgetSummaryReader = .production(), writer: WidgetSummaryWriter? = nil,
         reload: @escaping () -> Void = {
             WidgetCenter.shared.reloadTimelines(ofKind: WatchComplicationPresentation.kind)
         }) {
        self.reader = reader
        self.writer = writer ?? .production()
        self.reload = reload
    }

    /// Retry even matching bytes after a failed write because final protection checks can fail after replacement.
    /// Request a timeline reload only after the writer confirms success.
    ///
    /// - Parameters:
    ///   - history: The committed history used for the Today screen.
    ///   - now: Timestamp used to select the day and date the cache.
    ///   - calendar: Local calendar used for both totals and day boundaries.
    func publish(_ history: WatchTodayHistory, at now: Date = .now, calendar: Calendar = .current) {
        guard let day = calendar.dateInterval(of: .day, for: now) else { return }
        let summary = WidgetSummary(snapshot: history.snapshot(at: now, calendar: calendar),
            displayUnit: history.settings.displayUnit, generatedAt: now, day: day, calendar: calendar)
        if !needsRetry, case .available(let previous) = reader.read(at: now, calendar: calendar),
           previous.hasSameContent(as: summary) { return }
        needsRetry = true
        do {
            try writer.write(summary, at: now, calendar: calendar)
            needsRetry = false
            reload()
        } catch {
            wateredLog("Watch complication publication failed; will retry on the next Today refresh.")
        }
    }
}
