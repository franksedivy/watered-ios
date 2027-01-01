import Foundation
import Testing
@testable import Watered

struct TodayWaterTests {
    // GIVEN prepared visual progress including above-goal and unknown estimates
    // WHEN selecting the waterline
    // THEN only known values are drawn and the vessel clamps at both ends
    @Test func fill() {
        for value in [0.0, 0.11, 0.28, 0.5, 1.0] {
            #expect(TodayWaterInput(progress: value, ids: []).fill == value)
        }
        #expect(TodayWaterInput(progress: -0.5, ids: []).fill == 0)
        #expect(TodayWaterInput(progress: 1.6, ids: []).fill == 1)
        #expect(TodayWaterInput(progress: nil, ids: []).fill == nil)
        #expect(TodayWaterInput(progress: .nan, ids: []).fill == nil)
    }

    // GIVEN a full day with committed drink identities
    // WHEN adding, reordering, reloading and removing a drink above goal
    // THEN only membership changes select a new wave, even on returning to the same set
    @Test func waveIdentity() throws {
        let a = UUID(), b = UUID()
        let first = TodayWaterInput(progress: 1.1, ids: [a])
        let initial = try #require(TodayWave.resolve(first, previous: nil))
        let added = TodayWaterInput(progress: 1.3, ids: [a, b])
        let wave = try #require(TodayWave.resolve(added, previous: initial))
        #expect(initial.seed != wave.seed)
        let saved = try JSONEncoder().encode(wave)
        let restored = try JSONDecoder().decode(TodayWave.self, from: saved)
        let empty = TodayWaterInput(progress: 0, ids: [])
        #expect(TodayWave.resolve(empty, previous: restored) == wave)
        let reordered = TodayWaterInput(progress: 0.7, ids: [b, a])
        #expect(TodayWave.resolve(reordered, previous: restored) == wave)
        let removed = try #require(TodayWave.resolve(first, previous: restored))
        #expect(removed.seed != wave.seed)
        #expect(removed.seed != initial.seed)
        #expect(TodayWave.resolve(first, previous: removed) == removed)
    }

    // GIVEN scene, accessibility, renderer and fill choices
    // WHEN Today decides whether to request sensor updates
    // THEN only visible partial Spring water with motion enabled needs samples
    @Test func motionPolicy() {
        for progress: Double? in [nil, 0, 0.5, 1, 1.5] {
            let input = TodayWaterInput(progress: progress, ids: [])
            #expect(input.needsMotion(renderer: .spring, active: true, reduceMotion: false) == (progress == 0.5))
            #expect(!input.needsMotion(renderer: .still, active: true, reduceMotion: false))
            #expect(!input.needsMotion(renderer: .spring, active: false, reduceMotion: false))
            #expect(!input.needsMotion(renderer: .spring, active: true, reduceMotion: true))
        }
    }

    // GIVEN a sensor that never responds or stops after valid samples
    // WHEN startup times out or the timestamp stalls
    // THEN the surface can fall back to Static and a new session starts fresh
    @Test func missingMotion() {
        var stream = TodayMotionStream()
        for _ in 1...9 { #expect(stream.observe(timestamp: nil) == .waiting) }
        #expect(stream.observe(timestamp: nil) == .missing)
        stream = TodayMotionStream()
        #expect(stream.observe(timestamp: 12) == .ready)
        #expect(stream.observe(timestamp: 13) == .ready)
        #expect(stream.observe(timestamp: 13) == .missing)
    }
}
