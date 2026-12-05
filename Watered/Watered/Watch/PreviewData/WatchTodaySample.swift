import Foundation

/// Explicit fixtures only: no drink records, storage, cloud status or Health access.
enum WatchTodaySample: String, CaseIterable, Identifiable {
    case empty = "Empty", partial = "Partial", reached = "Goal reached"
    case exceeded = "Over goal", unknown = "Unknown", negative = "Negative"

    var id: String { rawValue }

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
    static func snapshot(progress: Double) -> HydrationSnapshot {
        snapshot(hydration: 2100 * progress)
    }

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
