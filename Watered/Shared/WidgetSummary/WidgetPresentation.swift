import Foundation

/// Display-ready values shared by the layouts and their tests. Never derives hydration from history.
nonisolated struct WidgetPresentation: Equatable {
    let isAvailable: Bool
    let percentage: String
    let ringFraction: Double?
    let goal: String?
    let remaining: String?
    let progressAccessibilityLabel: String

    var isUnknown: Bool { isAvailable && ringFraction == nil }
    static let updateMessage = "Open Watered to update"

    /// Builds display values for the widget, including unavailable and unknown states.
    ///
    /// - Parameters:
    ///   - result: Validated cache result for the rendering day.
    ///   - locale: Controls number formatting independently of the saved display unit.
    init(_ result: WidgetSummaryReadResult, locale: Locale = .current) {
        guard case .available(let summary) = result,
              let unit = LiquidUnit(persistenceIdentifier: summary.displayUnit) else {
            isAvailable = false
            percentage = "—"
            ringFraction = nil
            goal = nil
            remaining = nil
            progressAccessibilityLabel = Self.updateMessage
            return
        }
        isAvailable = true
        func volume(_ millilitres: Double) -> String {
            let value = Measurement(value: millilitres, unit: UnitVolume.milliliters)
                .converted(to: unit.foundationUnit).value
            return value.formatted(.number.precision(.fractionLength(0)).locale(locale)) + " " + unit.rawValue
        }
        goal = "Goal " + volume(summary.goalMillilitres)
        if let progress = summary.progressFraction, let remainingValue = summary.remainingMillilitres {
            // Bound the ring to one turn while retaining over-goal percentages.
            ringFraction = min(max(progress, 0), 1)
            percentage = max(progress, 0).formatted(.percent.precision(.fractionLength(0)).locale(locale))
            remaining = progress >= 1 ? "Goal reached" : volume(remainingValue) + " remaining"
            progressAccessibilityLabel = "Hydration progress \(percentage)"
        } else {
            ringFraction = nil
            percentage = "—"
            remaining = "Remaining hydration unknown"
            progressAccessibilityLabel = "Hydration progress unknown"
        }
    }

    var homeAccessibilityLabel: String {
        [progressAccessibilityLabel, goal, remaining].compactMap { $0 }.joined(separator: ". ")
    }
}
