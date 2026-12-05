import Foundation

/// Explicit fixtures only: no drink records, storage, cloud status or Health access.
enum WatchTodaySample: String, CaseIterable, Identifiable {
    /// Zero, 11% and exactly-at-goal fixtures against a 2100ml goal.
    case empty = "Empty", partial = "Partial", reached = "Goal reached"
    /// 130%, missing hydration and a negative 100ml estimate, respectively.
    case exceeded = "Over goal", unknown = "Unknown", negative = "Negative"

    /// Human-readable fixture identity used by the sample picker.
    var id: String { rawValue }

    /// Synthetic totals for this fixture, with no underlying drink records.
    var snapshot: HydrationSnapshot {
        let hydration: Double? = switch self {
        case .empty: 0
        case .partial: 231
        case .reached: 2100
        case .exceeded: 2730
        case .unknown: nil
        case .negative: -100
        }
        return Self.snapshot(hydration: hydration)
    }

    /// A Crown-controlled fixture; changing it never creates or saves a drink.
    /// - Parameter progress: Unclamped goal fraction supplied by the sample Crown control.
    /// - Returns: A synthetic snapshot whose hydration is 2100ml multiplied by progress.
    static func snapshot(progress: Double) -> HydrationSnapshot {
        snapshot(hydration: 2100 * progress)
    }

    /// Builds synthetic totals without claiming saved history or cloud completeness.
    ///
    /// - Parameter hydration: Estimated hydration in millilitres; nil preserves unknown status.
    /// - Returns: A zero-record snapshot with a 2100ml goal and remaining volume clamped at zero.
    private static func snapshot(hydration: Double?) -> HydrationSnapshot {
        HydrationSnapshot(
            drinkCount: 0,
            totalVolume: .init(value: 0, unit: .milliliters),
            totalHydrationVolume: hydration.map(VolumeCalculation.measurement),
            goalVolume: .init(value: 2100, unit: .milliliters),
            remainingHydrationVolume: hydration.map { .init(value: max(0, 2100 - $0), unit: .milliliters) },
            drinkBreakdown: []
        )
    }
}
