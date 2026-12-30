import Foundation

/// Upright height follows the goal fraction. When the phone
/// lies flat the footprint spreads and the shader represents reduced depth.
final class SpringSurface {
    static let count = 64
    var fill: Float = 0.5

    /// A tilted rectangle fills first as a triangle, then as a trapezoid.
    /// Invert that area to preserve the resting volume as the phone rolls.
    static func level(fill: Float, aspect: Float, up: SIMD2<Float>) -> Float {
        let x = aspect * abs(up.x)
        let y = abs(up.y)
        let width = max(x, y)
        let height = min(x, y)
        let fraction = min(fill, 1 - fill)
        let distance: Float
        if 2 * width * fraction < height {
            distance = width + height - sqrt(8 * width * height * fraction)
        } else {
            distance = width * (1 - 2 * fraction)
        }
        return fill < 0.5 ? -distance : distance
    }
    private var heights = [Float](repeating: 0, count: count)
    private var velocities = [Float](repeating: 0, count: count)
    private var ripples = [Float](repeating: 0, count: count)
    private var rippleVelocities = [Float](repeating: 0, count: count)
    private(set) var angle: Float = 0
    private var angularSpeed: Float = 0
    private(set) var spread: Float = 0
    private(set) var ripple: Float = 0
    private(set) var phase: Float = 0
    private var spreadSpeed: Float = 0

    /// Advance a fixed 1/60 s. Projected gravity fades when the phone lies flat.
    func step(gravity: SIMD2<Float>) {
        let strength = min(1, hypot(gravity.x, gravity.y))
        // For unit gravity, its screen projection is the cosine of the pitch
        // away from vertical. Ignore small deviations at either end of travel.
        let pitch = min(1, max(0, (0.97 - strength) / 0.85))
        let footprint = pitch * pitch * (3 - 2 * pitch)
        spreadSpeed += (140 * (footprint - spread) - 21 * spreadSpeed) / 60
        spread = min(1, max(0, spread + spreadSpeed / 60))
        if abs(footprint - spread) < 0.0001 && abs(spreadSpeed) < 0.001 {
            spread = footprint
            spreadSpeed = 0
        }
        ripple = max(ripple * 0.976, min(1, abs(spreadSpeed) * 0.55))
        if ripple < 0.001 { ripple = 0 }
        phase = (phase + 0.085).truncatingRemainder(dividingBy: 2 * .pi)

        let target = strength > 0.12 ? atan2(gravity.x, -gravity.y) : angle
        let delta = target - angle
        let error = atan2(sin(delta), cos(delta))
        let acceleration = 115 * strength * error - 15 * angularSpeed
        angularSpeed += acceleration / 60
        angle += angularSpeed / 60
        if abs(angle) > .pi { angle -= angle.sign == .minus ? -2 * .pi : 2 * .pi }

        // Two short steps keep the coupled springs stable. Rotation sends a
        // disturbance inward from either end. Free ends reflect returning waves.
        let last = Self.count - 1
        let drive = min(95, max(-95, acceleration + 5 * angularSpeed))
        for _ in 0..<2 {
            for i in 0...last {
                let x = 2 * Float(i) / Float(last) - 1
                let h = heights[i]
                let bend = heights[max(0, i - 1)] + heights[min(last, i + 1)] - 2 * h
                // Concentrate the pressure at the walls so the middle responds
                // after the travelling crest reaches it, rather than as one slab.
                let wall = max(0, (abs(x) - 0.66) / 0.34)
                let impulse = 1.65 * drive * x * wall * wall
                let force = 11025 * bend - 24 * h - 3.8 * velocities[i] + impulse
                velocities[i] += force / 120

                // A short, slower wave trails the main surge as it leaves the wall.
                // Subtract the adjacent trough to keep the disturbance local.
                let r = ripples[i]
                let curvature = ripples[max(0, i - 1)] + ripples[min(last, i + 1)] - 2 * r
                let pulse = wall * wall * (4 * wall - 3)
                let secondary = 3600 * curvature - 95 * r - 5.2 * rippleVelocities[i]
                rippleVelocities[i] += (secondary + 2.4 * drive * x * pulse) / 120
            }
            for i in 0...last {
                heights[i] += velocities[i] / 120
                ripples[i] += rippleVelocities[i] / 120
            }
        }
    }

    /// Interleave the free surface and submerged edge for one triangle strip.
    func writeStrip(aspect: Float, vertex: (Int, SIMD2<Float>) -> Void) {
        let tangent = SIMD2<Float>(cos(angle), sin(angle))
        let up = SIMD2<Float>(-tangent.y, tangent.x)
        let extent = hypot(aspect, 1)
        let span = min(aspect / max(abs(tangent.x), 0.001), 1 / max(abs(tangent.y), 0.001))
        let scale = SIMD2<Float>(1 / aspect, 1)
        // Farthest corner in the up direction, including when held diagonally.
        let resting = Self.level(fill: fill, aspect: aspect, up: up)
        let lift = (1 - spread) * resting + spread * (aspect * abs(up.x) + abs(up.y) + 0.012)
        let amplitude = min(1, 5 * min(fill, 1 - fill))
        for i in 0..<Self.count {
            let x = 2 * Float(i) / Float(Self.count - 1) - 1
            // The ends of a diagonal-length strip lie outside the phone. Keep
            // the wave crests inside the visible chord and extend only its caps.
            let cap = i == 0 || i == Self.count - 1
            let base = tangent * (x * (cap ? extent : span))
            let h = lift + (1 - spread) * amplitude * 0.36 * tanh((heights[i] + ripples[i]) / 0.36) * span
            vertex(2 * i, (base + up * h) * scale)
            vertex(2 * i + 1, (base - up * (extent + 0.5)) * scale)
        }
    }
}
