import Testing
@testable import Watered

/// Deterministic coverage of settling, directional impulses, bounds and motion resets.
struct WatchLiquidMotionTests {
    @Test func variedWavesKeepTheSameFillInBothDirections() {
        var a = WatchLiquidMotion(level: 0.25)
        var b = a
        for target in [0.5, 0.33] {
            a.setTarget(target, variation: -1)
            b.setTarget(target, variation: 1)
            for _ in 0..<120 {
                a.advance(by: 1.0 / 30)
                b.advance(by: 1.0 / 30)
                #expect(abs(a.level - b.level) < 0.0005)
            }
            #expect(a.phase != b.phase)
            #expect(a.isSettled && b.isSettled)
            #expect(a.level == target && b.level == target)
        }
    }

    @Test func levelLagsThenSettlesOnTarget() {
        var motion = WatchLiquidMotion(level: 0.2)
        motion.setTarget(0.8)
        motion.advance(by: 1.0 / 30)
        #expect(motion.level > 0.2 && motion.level < 0.8)
        #expect(motion.surge > 0)
        for _ in 0..<240 { motion.advance(by: 1.0 / 30) }
        #expect(motion.isSettled)
        #expect(motion.level == 0.8)
        #expect(motion.rippleAmplitude == 0)
    }

    @Test func oppositeTravelHasOppositeMomentum() {
        var rising = WatchLiquidMotion(level: 0.2)
        var falling = WatchLiquidMotion(level: 0.8)
        rising.setTarget(0.8)
        falling.setTarget(0.2)
        for _ in 0..<10 {
            rising.advance(by: 1.0 / 30)
            falling.advance(by: 1.0 / 30)
        }
        #expect(abs(rising.level + falling.level - 1) < 0.000001)
        #expect(abs(rising.surge + falling.surge) < 0.000001)
        let previousImpulse = rising.surgeVelocity
        rising.setTarget(0.1)
        #expect(rising.surgeVelocity < previousImpulse)
    }

    @Test func fasterChangeMakesLargerWaves() {
        var fast = WatchLiquidMotion(level: 0.2)
        var slow = WatchLiquidMotion(level: 0.2)
        fast.setTarget(0.7)
        var fastPeak = 0.0
        var slowPeak = 0.0
        for frame in 1...120 {
            slow.setTarget(0.2 + 0.5 * Double(min(frame, 90)) / 90)
            fast.advance(by: 1.0 / 30)
            slow.advance(by: 1.0 / 30)
            fastPeak = max(fastPeak, abs(fast.surge))
            slowPeak = max(slowPeak, abs(slow.surge))
        }
        #expect(fastPeak > slowPeak)
    }

    @Test func edgesAndDelayedFramesStayBounded() {
        var motion = WatchLiquidMotion(level: 0.5)
        for target in [1.5, -1.0, 0.9, 0.0, 1.0] {
            motion.setTarget(target)
            for _ in 0..<100 {
                motion.advance(by: 2)
                #expect((0...1).contains(motion.level))
                #expect(motion.surge.isFinite)
            }
        }
        #expect(motion.isSettled)
        #expect(motion.level == 1)
    }

    @Test func snapDropsAllPendingMotion() {
        var motion = WatchLiquidMotion(level: 0.1)
        motion.setTarget(0.9)
        motion.advance(by: 0.1)
        motion.snap(to: 0.4)
        #expect(motion.level == 0.4)
        #expect(motion.isSettled)
        #expect(motion.velocity == 0 && motion.surgeVelocity == 0)
    }
}
