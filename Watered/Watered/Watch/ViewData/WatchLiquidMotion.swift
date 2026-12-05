import Foundation

/// Disposable visual state for the water experiment. Never changes hydration data.
nonisolated struct WatchLiquidMotion {
    private(set) var level: Double
    private(set) var target: Double
    private(set) var velocity = 0.0
    private(set) var surge = 0.0
    private(set) var surgeVelocity = 0.0
    private(set) var phase = 0.0

    init(level: Double) {
        let bounded = Self.bounded(level)
        self.level = bounded
        target = bounded
    }

    var isSettled: Bool {
        abs(target - level) < 0.0005 && abs(velocity) < 0.002
            && abs(surge) < 0.03 && abs(surgeVelocity) < 0.05
    }

    var rippleAmplitude: Double {
        min(7, abs(velocity) * 5 + abs(surge) * 0.4)
    }

    mutating func setTarget(_ value: Double) {
        let next = Self.bounded(value)
        // Successive fast changes accumulate an impulse; reversal counteracts it.
        surgeVelocity = min(max(surgeVelocity + (next - target) * 160, -100), 100)
        target = next
    }

    mutating func snap(to value: Double) {
        self = Self(level: value)
    }

    /// Small integration steps keep the damped springs stable at different frame rates.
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
            phase += (velocity * 5 + surgeVelocity * 0.025) * dt
        }
        if isSettled {
            level = target
            velocity = 0
            surge = 0
            surgeVelocity = 0
        }
    }

    private static func bounded(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }
}
