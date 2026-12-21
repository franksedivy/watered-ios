import Foundation

/// Circular face values use the same rounding and unknown bounds as Watch Today.
nonisolated struct WatchComplicationPresentation {
    static let kind = "WateredWatchProgress"
    let percentage: String
    let ringFraction: Double?
    let accessibilityLabel: String

    /// Nearest quarter fill, capped at three quarters until the actual goal is reached.
    /// The surrounding ring retains exact progress.
    var dropFillFraction: Double {
        guard let ringFraction, ringFraction > 0 else { return 0 }
        return ringFraction >= 1 ? 1 : min((ringFraction * 4).rounded() / 4, 0.75)
    }

    /// Distinguishes an unavailable cache from a valid summary with unknown hydration.
    ///
    /// - Parameter result: The summary after applying the timeline’s local-day policy.
    init(_ result: WidgetSummaryReadResult) {
        guard case .available(let summary) = result else {
            percentage = "—"
            ringFraction = nil
            accessibilityLabel = "Open Watered to update"
            return
        }
        if let progress = summary.progressFraction, progress.isFinite, abs(progress) < 1_000_000 {
            percentage = ProgressFormatter().percentageString(from: max(0, progress))
            ringFraction = min(max(progress, 0), 1)
            accessibilityLabel = "Hydration: \(percentage)"
        } else {
            percentage = "—"
            ringFraction = nil
            accessibilityLabel = "Hydration unknown"
        }
    }
}
