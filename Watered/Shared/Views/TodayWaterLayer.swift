import CoreMotion
import SwiftUI
import LiquidOSurface

#if DEBUG
struct TodayRendererPicker: View {
    @AppStorage(TodayRenderer.preferenceKey) private var selection = TodayRenderer.spring

    var body: some View {
        Picker("Today renderer", selection: $selection) {
            Text("Static").tag(TodayRenderer.still)
            Text("Spring").tag(TodayRenderer.spring)
        }
        .accessibilityIdentifier("todayRendererPicker")
    }
}
#endif

// MARK: - Motion input

/// Reads only the most recent sample. Changes to individual samples never invalidate Today.
@MainActor
final class TodayMotionSource {
    private lazy var manager = CMMotionManager()
    private var generation = 0

    func start() -> Int? {
        guard manager.isDeviceMotionAvailable else { return nil }
        generation += 1
        #if os(watchOS)
        manager.deviceMotionUpdateInterval = 1.0 / 30
        #else
        manager.deviceMotionUpdateInterval = 1.0 / 60
        #endif
        if !manager.isDeviceMotionActive { manager.startDeviceMotionUpdates() }
        return generation
    }

    /// Cancellation of an old task must never stop a new session.
    func stop(_ session: Int) {
        if generation == session { manager.stopDeviceMotionUpdates() }
    }

    var timestamp: TimeInterval? { manager.deviceMotion?.timestamp }

    func sample() -> LiquidMotion {
        #if os(watchOS)
        // Core Motion reports positive z counterclockwise. LiquidO uses clockwise.
        return .rotationRate(-(manager.deviceMotion?.rotationRate.z ?? 0))
        #else
        guard let gravity = manager.deviceMotion?.gravity else { return .gravity(.zero) }
        return .gravity(SIMD2(gravity.x, gravity.y))
        #endif
    }
}

// MARK: - Presentation

struct TodayWaterFrame: Equatable {
    var fill: Double?
    var seed: UInt64 = 0
    var renderer: LiquidSurfaceRenderer = .static
}

/// Owns the sensor only while Today can respond. The last visible snapshot stays
/// frozen under sheets and changes atomically when the screen becomes active.
struct TodayWaterLayer<Surface: View>: View {
    let input: TodayWaterInput
    let visible: Bool
    @ViewBuilder let surface: (TodayWaterFrame, TodayMotionSource, Bool) -> Surface

    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if DEBUG
    @AppStorage(TodayRenderer.preferenceKey) private var renderer = TodayRenderer.spring
    @State private var missingReason = "motion unavailable"
    #else
    private let renderer = TodayRenderer.spring
    #endif
    @AppStorage("today.lastWave") private var savedWave = Data()
    @State private var motion = TodayMotionSource()
    @State private var availability = TodayMotionAvailability.waiting
    @State private var frozen = TodayWaterFrame()
    @State private var mounted = false

    private var active: Bool { visible && mounted && phase == .active }

    var body: some View {
        let moving = input.needsMotion(renderer: renderer, active: active, reduceMotion: reduceMotion)
        let previous = try? JSONDecoder().decode(TodayWave.self, from: savedWave)
        let wave = TodayWave.resolve(input, previous: previous)
        let current = TodayWaterFrame(fill: input.fill, seed: wave?.seed ?? 0,
                                      renderer: moving && availability != .missing ? .spring : .static)
        // Keep lifecycle hooks mounted even when the initial snapshot has no water.
        Color.clear
            .overlay {
                surface(active ? current : frozen, motion, !active || (moving && availability == .waiting))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { mounted = true }
            .onDisappear {
                mounted = false
                #if DEBUG
                logRenderer("stopped | Today disappeared")
                #endif
            }
            #if DEBUG
            .onChange(of: diagnostic(current)) { _, message in
                if let message { logRenderer(message) }
            }
            #endif
            .onChange(of: input.membership, initial: true) {
                if let wave, wave != previous,
                   let data = try? JSONEncoder().encode(wave) {
                    savedWave = data
                }
            }
            .onChange(of: current, initial: true) {
                if active { frozen = current }
            }
            .onChange(of: active) {
                if active { frozen = current }
            }
            .task(id: moving) {
                guard !Task.isCancelled else { return }
                availability = .waiting
                guard moving else { return }
                guard let session = motion.start() else {
                    #if DEBUG
                    missingReason = "device motion unavailable"
                    #endif
                    availability = .missing
                    return
                }
                defer { motion.stop(session) }
                var stream = TodayMotionStream()
                while !Task.isCancelled {
                    do { try await Task.sleep(for: stream.pollInterval) }
                    catch { return }
                    guard !Task.isCancelled else { return }
                    let next = stream.observe(timestamp: motion.timestamp)
                    #if DEBUG
                    if next == .missing {
                        missingReason = availability == .ready ? "motion stream stalled" : "no first motion sample"
                    }
                    #endif
                    if availability != next { availability = next }
                    if next == .missing { return }
                }
            }
    }

    #if DEBUG
    // MARK: - Renderer diagnostics

    /// Log transitions only. Never include hydration values, drink IDs or sensor samples.
    private func diagnostic(_ frame: TodayWaterFrame) -> String? {
        guard mounted else { return nil }
        guard visible else { return "paused | Today covered or offscreen" }
        guard phase == .active else { return "paused | scene inactive" }
        let selection = "selected=\(renderer.rawValue)"
        guard let fill = frame.fill else { return "\(selection) | effective=none | no drawable progress" }
        if frame.renderer == .spring {
            let state = availability == .waiting ? "waiting for motion" : "motion active"
            return "\(selection) | effective=Spring | \(state)"
        }
        let reason: String
        if renderer == .still { reason = "manual selection" }
        else if reduceMotion { reason = "Reduce Motion" }
        else if fill == 0 || fill == 1 { reason = "no moving waterline" }
        else { reason = missingReason }
        return "\(selection) | effective=Static | \(reason)"
    }

    private func logRenderer(_ message: String) {
        #if os(watchOS)
        let platform = "Watch"
        #else
        let platform = "iPhone"
        #endif
        wateredLog("\(platform) | Today renderer | \(message)")
    }
    #endif
}
