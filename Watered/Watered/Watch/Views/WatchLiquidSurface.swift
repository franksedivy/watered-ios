import SwiftUI
import Observation

/// Removable visual experiment inspired by the supplied Depth demo.
/// Receives only display progress; it owns no hydration, Crown or persistence state.
struct WatchLiquidSurface: View {
    let fraction: Double
    var isActive = true

    var effect: WatchLiquidEffect
    @State private var lastFrame: Date?

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    @Environment(\.scenePhase) private var scenePhase

    private var canAnimate: Bool {
        isActive && !reduceMotion && !luminanceReduced && scenePhase == .active
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !canAnimate || effect.motion.isSettled)) { timeline in
            surface(motion: effect.motion)
                .onChange(of: timeline.date) { _, date in
                    guard canAnimate else { return }
                    if let lastFrame {
                        effect.motion.advance(by: date.timeIntervalSince(lastFrame))
                    }
                    lastFrame = date
                }
        }
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            effect.frame = frame
        }
        .onAppear {
            effect.isVisible = true
            effect.motion.snap(to: fraction)
            lastFrame = .now
        }
        .onDisappear { effect.isVisible = false }
        .onChange(of: fraction) { _, fraction in
            if canAnimate {
                if effect.motion.isSettled { lastFrame = .now }
                effect.motion.setTarget(fraction)
            } else {
                effect.motion.snap(to: fraction)
            }
        }
        .onChange(of: canAnimate) { _, _ in
            effect.motion.snap(to: fraction)
            lastFrame = .now
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func surface(motion: WatchLiquidMotion) -> some View {
        ZStack {
            // One opaque surface keeps the high-contrast colour boundary aligned with the text mask.
            if contrast != .increased && !reduceTransparency {
                LiquidWave(fraction: motion.level, phase: motion.phase * 0.8 + 2,
                           amplitude: motion.rippleAmplitude * 1.3, surge: motion.surge * 1.25)
                    .fill(Color(red: 0.12, green: 0.57, blue: 0.84).opacity(0.45))
            }
            LiquidWave(fraction: motion.level, phase: motion.phase,
                       amplitude: motion.rippleAmplitude, surge: motion.surge)
                .fill(LinearGradient(
                    colors: contrast == .increased
                        ? [Color(red: 0.02, green: 0.25, blue: 0.43),
                           Color(red: 0.01, green: 0.16, blue: 0.30)]
                        : [Color(red: 0.32, green: 0.77, blue: 0.97).opacity(reduceTransparency ? 1 : 0.88),
                           Color(red: 0.1, green: 0.51, blue: 0.88)],
                    startPoint: .top, endPoint: .bottom
                ))
        }
    }
}

/// Shared only by the removable surface and text mask: one motion state per frame.
@Observable
final class WatchLiquidEffect {
    var motion = WatchLiquidMotion(level: 0)
    var frame = CGRect.zero
    var isVisible = false
}

extension View {
    /// Recolours submerged glyphs using the foreground wave in screen coordinates.
    func watchLiquidText(_ effect: WatchLiquidEffect) -> some View {
        modifier(WatchLiquidTextMask(effect: effect))
    }
}

private struct WatchLiquidTextMask: ViewModifier {
    let effect: WatchLiquidEffect

    func body(content: Content) -> some View {
        content.overlay {
            if effect.isVisible && effect.frame.width > 0 {
                content
                    .foregroundStyle(.white)
                    .mask {
                        GeometryReader { proxy in
                            let localFrame = proxy.frame(in: .global)
                            LiquidWave(
                                fraction: effect.motion.level,
                                phase: effect.motion.phase,
                                amplitude: effect.motion.rippleAmplitude,
                                surge: effect.motion.surge
                            )
                            .fill(.white)
                            .frame(width: effect.frame.width, height: effect.frame.height)
                            .offset(x: effect.frame.minX - localFrame.minX,
                                    y: effect.frame.minY - localFrame.minY)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Signed surge bows the surface with travel direction; ripples taper at empty/full.
private struct LiquidWave: Shape {
    let fraction: Double
    let phase: Double
    let amplitude: Double
    let surge: Double

    func path(in rect: CGRect) -> Path {
        guard rect.width > 0, rect.height > 0 else { return Path() }
        let level = min(max(fraction, 0), 1)
        let baseline = rect.height * (1 - level)
        let room = rect.height * min(level, 1 - level)
        let taper = min(1, room / max(1, amplitude + abs(surge)))
        var path = Path()
        // Fixed sampling keeps the small Watch surface inexpensive and smooth.
        for step in 0...64 {
            let position = Double(step) / 64
            let ripple = sin(position * .pi * 2 + phase) * 0.65
                + sin(position * .pi * 4 - phase * 1.3) * 0.35
            let point = CGPoint(x: rect.minX + rect.width * position,
                                y: rect.minY + baseline + taper * (amplitude * ripple - surge * cos(position * .pi * 2)))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

#Preview {
    WatchLiquidSurface(fraction: 0.5, effect: WatchLiquidEffect())
        .background(Color(red: 0.82, green: 0.93, blue: 0.97))
}
