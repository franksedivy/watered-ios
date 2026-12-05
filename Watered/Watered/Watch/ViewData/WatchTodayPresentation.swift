import Foundation

/// Read-only Watch presentation. The liquid and ruler represent estimated hydration,
/// not raw consumed volume. The ruler's top is the goal; overflow remains in the text.
nonisolated struct WatchTodayPresentation {
    let progressText: String
    let goalText: String
    let liquidFraction: Double?
    struct Tick: Identifiable {
        let id: Int
        let fraction: Double
        let label: String?
    }
    let scaleTicks: [Tick]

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
