import Foundation

/// Read-only Watch presentation. The liquid and ruler represent estimated hydration,
/// not raw consumed volume. The ruler's top is the goal; overflow remains in the text.
nonisolated struct WatchTodayPresentation {
    /// Formatted hydration percentage, or Unknown for missing/nonfinite/extreme progress.
    let progressText: String
    /// Goal formatted with the shared iPhone volume formatter in the selected unit.
    let goalText: String
    /// Clamped visual fill fraction; nil means hydration is unknown, not zero.
    let liquidFraction: Double?
    /// A ruler mark positioned relative to the unrounded goal volume.
    struct Tick: Identifiable {
        /// One-based minor-interval index, stable within a generated scale.
        let id: Int
        /// Vertical position as a fraction of the goal, measured upward from the bottom.
        let fraction: Double
        /// Compact major-mark text; nil identifies an unlabelled minor mark.
        let label: String?
    }
    /// Ordered minor/major marks below the goal; empty for a nonpositive or nonfinite goal.
    let scaleTicks: [Tick]

    /// Derives display-only text, fill and ruler marks without modifying the snapshot.
    ///
    /// Negative progress displays as zero; above-goal text remains uncapped while water
    /// clamps to full. Missing, nonfinite or absolute progress of at least one million
    /// uses Unknown. The ruler uses litres for metric and the selected fluid-ounce
    /// conversion otherwise; 1/2/5 intervals keep labels compact.
    ///
    /// - Parameters:
    ///   - snapshot: Hydration totals and a goal in the supported profile range.
    ///   - displayUnit: The intended iPhone display preference; defaults to millilitres.
    ///   - locale: Locale for goal formatting and ruler numbers; defaults to the current locale.
    init(snapshot: HydrationSnapshot, displayUnit: LiquidUnit = .milliliters, locale: Locale = .current) {
        let progress = snapshot.hydrationProgress
        if let progress, progress.isFinite, abs(progress) < 1_000_000 {
            progressText = ProgressFormatter().percentageString(from: max(0, progress))
            liquidFraction = snapshot.clampedHydrationProgress
        } else {
            progressText = "Unknown"
            liquidFraction = nil
        }
        let scaleUnit: UnitVolume = displayUnit == .milliliters ? .liters : displayUnit.foundationUnit
        let scaleSuffix = displayUnit == .milliliters ? "l" : "oz"
        let goal = snapshot.goalVolume.converted(to: scaleUnit).value
        let formatter = VolumeFormatter(locale: locale)
        goalText = "Goal: \(formatter.wholeNumberString(from: snapshot.goalVolume, displayedAs: displayUnit))"
        guard goal.isFinite, goal > 0 else {
            scaleTicks = []
            return
        }
        // Compact ruler labels follow the selected system; the goal identifies US/imperial.
        let magnitude = pow(10, floor(log10(goal / 4)))
        let normalized = goal / 4 / magnitude
        let major = (normalized >= 5 ? 5.0 : normalized >= 2 ? 2.0 : 1.0) * magnitude
        let minor = major / 5
        scaleTicks = (1...Int(ceil(goal / minor))).compactMap { index in
            let volume = Double(index) * minor
            guard volume < goal else { return nil }
            let format = FloatingPointFormatStyle<Double>.number.locale(locale)
                .precision(.fractionLength(0...2))
            let label = "\(volume.formatted(format))\(scaleSuffix)"
            return Tick(id: index, fraction: volume / goal,
                        label: index.isMultiple(of: 5) ? label : nil)
        }
    }
}
