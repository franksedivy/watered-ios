import Foundation

@main
struct SpringProgress {
    static func main() {
        // GIVEN a full-display spring surface with changing hydration progress
        // WHEN the phone settles at several angles, including upside down
        // THEN the submerged share of the rectangular display tracks the goal fraction
        let surface = SpringSurface()
        let aspect: Float = 0.46
        for fill: Float in [0.074, 0.25, 0.5, 0.75, 1] {
            surface.fill = fill
            for degrees: Float in [0, 30, -45, 90, 180] {
                let angle = degrees * .pi / 180
                let up = SIMD2<Float>(-sin(angle), cos(angle))
                for _ in 0..<300 { surface.step(gravity: -up) }
                var level: Float = 0
                surface.writeStrip(aspect: aspect) { i, point in
                    guard i.isMultiple(of: 2) else { return }
                    level += (point.x * aspect * up.x + point.y * up.y) / Float(SpringSurface.count)
                }
                var submerged = 0
                for row in 0..<200 {
                    let y = (Float(row) + 0.5) / 100 - 1
                    for column in 0..<100 {
                        let x = ((Float(column) + 0.5) / 50 - 1) * aspect
                        if x * up.x + y * up.y <= level { submerged += 1 }
                    }
                }
                precondition(abs(Float(submerged) / 20000 - fill) < 0.006)
            }
        }
        print("PASS: spring progress across 25 fill and orientation combinations")
    }
}
