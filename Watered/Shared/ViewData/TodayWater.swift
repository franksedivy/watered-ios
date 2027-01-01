import Foundation

/// User preference is local to each device. Release follows the automatic Spring policy.
nonisolated enum TodayRenderer: String {
    case still = "Static"
    case spring = "Spring"

    static let preferenceKey = "debug.today.renderer"
}

/// Visual state only. Unknown hydration stays distinct from a dry day.
nonisolated struct TodayWaterInput: Equatable {
    let fill: Double?
    let membership: UInt64

    /// A stable, order-independent fingerprint of committed entries. Avoid Swift's
    /// process-randomised hash and keep drink identifiers out of preferences.
    init(progress: Double?, ids: [UUID]) {
        fill = progress.flatMap { $0.isFinite ? min(1, max(0, $0)) : nil }
        membership = ids.reduce(0) { result, id in
            var bytes = id.uuid
            return result ^ withUnsafeBytes(of: &bytes) {
                $0.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
            }
        }
    }

    func needsMotion(renderer: TodayRenderer, active: Bool, reduceMotion: Bool) -> Bool {
        guard let fill, fill > 0, fill < 1 else { return false }
        return active && renderer == .spring && !reduceMotion
    }
}

/// Persist only the latest wave. Ignore the transient empty store during launch.
nonisolated struct TodayWave: Codable, Equatable {
    let membership: UInt64
    let seed: UInt64

    static func resolve(_ input: TodayWaterInput, previous: Self?) -> Self? {
        guard input.membership != 0 else { return previous }
        if let previous, previous.membership == input.membership { return previous }
        // UUIDs supply the randomness. Mix in the last seed so undoing a drink
        // selects a fresh shape, and repeated evaluation before saving is stable.
        return Self(membership: input.membership, seed: (previous?.seed ?? 0) &+ input.membership)
    }
}

// MARK: - Motion availability

nonisolated enum TodayMotionAvailability {
    case waiting, ready, missing
}

/// Allow one second for the first sample. Never keep animating on stale input.
nonisolated struct TodayMotionStream {
    private var last: TimeInterval?
    private var attempts = 0

    var pollInterval: Duration { last == nil ? .milliseconds(100) : .milliseconds(500) }

    mutating func observe(timestamp: TimeInterval?) -> TodayMotionAvailability {
        attempts += 1
        if let timestamp, timestamp.isFinite, last != timestamp {
            last = timestamp
            return .ready
        }
        return last == nil && attempts < 10 ? .waiting : .missing
    }
}
