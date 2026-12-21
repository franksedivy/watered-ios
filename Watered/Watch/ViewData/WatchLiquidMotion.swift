import Foundation

/// Disposable visual state for the water experiment. Never changes hydration data.
nonisolated struct WatchLiquidMotion {
    /// Current visual fill fraction, bounded to 0–1; independent of stored hydration.
    private(set) var level: Double
    /// Requested fill fraction toward which the level spring settles.
    private(set) var target: Double
    /// Level velocity in fill fractions per second.
    private(set) var velocity = 0.0
    /// Signed surface displacement in points; positive values follow rising input.
    private(set) var surge = 0.0
    /// Rate of change of surface displacement in points per second.
    private(set) var surgeVelocity = 0.0
    /// Accumulated ripple phase in radians, driven by level and surge velocity.
    private(set) var phase = 0.0

    private var rippleDrift = 0.0

    /// Creates settled visual state with no momentum.
    ///
    /// - Parameter level: Initial fill fraction; finite values clamp to 0–1 and nonfinite values become zero.
    init(level: Double) {
        let bounded = Self.bounded(level)
        self.level = bounded
        target = bounded
    }

    /// Whether level and surge are within the tolerances used to pause frame updates.
    var isSettled: Bool {
        abs(target - level) < 0.0005 && abs(velocity) < 0.002
            && abs(surge) < 0.03 && abs(surgeVelocity) < 0.05
    }

    /// Ripple height in points, derived from motion and capped at seven points.
    var rippleAmplitude: Double {
        min(7, abs(velocity) * 5 + abs(surge) * 0.4)
    }

    /// Changes the destination and adds a bounded directional impulse.
    ///
    /// - Parameters:
    ///   - value: New fill fraction; finite values clamp to 0–1 and nonfinite values become zero.
    ///   - variation: Signed ripple variation for this change, clamped to −1…1.
    mutating func setTarget(_ value: Double, variation: Double = 0) {
        let next = Self.bounded(value)
        guard next != target else { return }
        rippleDrift = variation.isFinite ? min(max(variation, -1), 1) : 0
        // Successive fast changes accumulate an impulse; reversal counteracts it.
        surgeVelocity = min(max(surgeVelocity + (next - target) * (160 + 45 * rippleDrift), -100), 100)
        target = next
    }

    /// Immediately sets the level and clears velocity, surge and phase.
    ///
    /// - Parameter value: Fill fraction, normalized using the same rules as initialization.
    mutating func snap(to value: Double) {
        self = Self(level: value)
    }

    /// Small integration steps keep the damped springs stable at different frame rates.
    /// Ignores nonfinite or nonpositive durations and caps a delayed frame at 0.1 seconds.
    /// Settling snaps to the exact target and clears residual movement.
    ///
    /// - Parameter elapsed: Seconds since the previous animation frame.
    mutating func advance(by elapsed: Double) {
        guard elapsed.isFinite, elapsed > 0 else { return }
        let duration = min(elapsed, 0.1)
        let steps = max(1, Int(ceil(duration * 120)))
        let dt = duration / Double(steps)
        for _ in 0..<steps {
            velocity += ((target - level) * 100 - velocity * 15) * dt
            level += velocity * dt
            if level < 0 || level > 1 {
                level = min(max(level, 0), 1)
                velocity = 0
            }
            surgeVelocity += (-surge * 70 - surgeVelocity * 7 + velocity * 35) * dt
            surge += surgeVelocity * dt
            // Vary crest travel continuously, without jumping when the Crown reverses.
            phase += rippleDrift * abs(velocity) * 14 * dt
            phase += (velocity * 5 + surgeVelocity * 0.025) * dt
        }
        if isSettled {
            level = target
            velocity = 0
            surge = 0
            surgeVelocity = 0
        }
    }

    /// Normalizes an external fraction for the visual simulation.
    ///
    /// - Parameter value: Potentially out-of-range or nonfinite fraction.
    /// - Returns: A finite value in 0–1, or zero for nonfinite input.
    private static func bounded(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }
}
