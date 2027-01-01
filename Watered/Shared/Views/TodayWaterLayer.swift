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
            .onDisappear { mounted = false }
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
                    if availability != next { availability = next }
                    if next == .missing { return }
                }
            }
    }
}
