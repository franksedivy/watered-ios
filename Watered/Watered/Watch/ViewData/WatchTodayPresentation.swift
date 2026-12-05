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

    init(snapshot: HydrationSnapshot, locale: Locale = .current) {
        let progress = snapshot.hydrationProgress
        if let progress, progress.isFinite, abs(progress) < 1_000_000 {
            progressText = ProgressFormatter().percentageString(from: max(0, progress))
            liquidFraction = snapshot.clampedHydrationProgress
        } else {
            progressText = "Unknown"
            liquidFraction = nil
        }
        let litres = snapshot.goalVolume.converted(to: .liters).value
        let format = FloatingPointFormatStyle<Double>.number.locale(locale)
            .precision(.fractionLength(0...2))
        goalText = "Goal: \(litres.formatted(format)) litres"
        guard litres.isFinite, litres > 0 else {
            scaleTicks = []
            return
        }
        // Readable 1/2/5 intervals retain the reference's 0.5l major marks at 2.1l.
        let magnitude = pow(10, floor(log10(litres / 4)))
        let normalized = litres / 4 / magnitude
        let major = (normalized >= 5 ? 5.0 : normalized >= 2 ? 2.0 : 1.0) * magnitude
        let minor = major / 5
        scaleTicks = (1...Int(ceil(litres / minor))).compactMap { index in
            let volume = Double(index) * minor
            guard volume < litres else { return nil }
            return Tick(id: index, fraction: volume / litres,
                        label: index.isMultiple(of: 5) ? "\(volume.formatted(format))l" : nil)
        }
    }
}
