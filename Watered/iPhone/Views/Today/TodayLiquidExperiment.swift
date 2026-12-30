#if DEBUG
import CoreMotion
import LiquidO
import SwiftUI

/// The upright water height tracks hydration progress across the full display.
struct TodayLiquidExperiment: View {
    static let key = "debug.today.liquidO"
    static let springsKey = "debug.today.liquidO.springs"
    @AppStorage(springsKey) private var springs = false

    let progress: Double
    let bannerFrame: CGRect
    let profileFrame: CGRect

    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion = CMMotionManager()
    @State private var visible = false

    var body: some View {
        let active = visible && phase == .active && !reduceMotion
        LiquidOParticleView(playing: active, springs: springs, settings: ParticleSettings(progress: progress), gravity: { [motion] in
            guard let gravity = motion.deviceMotion?.gravity else { return SIMD2(0, -1) }
            return SIMD2(Float(gravity.x), Float(gravity.y))
        }, cardFrame: bannerFrame, cardRadius: AppAnnouncementView.cornerRadius, buttonFrame: profileFrame)
        .onAppear { visible = true }
        .onDisappear {
            visible = false
            motion.stopDeviceMotionUpdates()
        }
        .onChange(of: active, initial: true) {
            guard active, motion.isDeviceMotionAvailable else {
                motion.stopDeviceMotionUpdates()
                return
            }
            motion.deviceMotionUpdateInterval = 1.0 / 60
            motion.startDeviceMotionUpdates()
        }
    }
}
#endif
