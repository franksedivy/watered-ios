import SwiftUI
import Observation
import LiquidOSurface

// MARK: - Background

/// Shared sky and water layers for Today and Add.
struct WatchLiquidBackground: View {
    let fraction: Double?
    let dimmed: Bool
    let adding: Bool
    let visible: Bool
    let input: TodayWaterInput
    let effect: WatchLiquidEffect

    var body: some View {
        ZStack(alignment: .bottom) {
            if dimmed {
                Color.black
            } else {
                LinearGradient(colors: [Color(red: 0.48, green: 0.78, blue: 0.9),
                                        Color(red: 0.82, green: 0.93, blue: 0.97)],
                               startPoint: .top, endPoint: .bottom)
                if let fraction {
                    if adding {
                        WatchLiquidSurface(fraction: fraction, variesWaves: true, effect: effect)
                    } else {
                        TodayWaterLayer(input: input, visible: visible) { frame, source, paused in
                            WatchTodayWater(frame: frame, source: source, paused: paused, effect: effect)
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: - Today

/// One simulation produces the screen-space path for both the fill and every glyph.
private struct WatchTodayWater: View {
    let frame: TodayWaterFrame
    let source: TodayMotionSource
    let paused: Bool
    let effect: WatchLiquidEffect

    @Environment(\.colorSchemeContrast) private var contrast
    @State private var mask = LiquidSurfaceMask()
    @State private var last: ContinuousClock.Instant?

    var body: some View {
        let moving = !paused && frame.renderer == .spring
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { tick in
            GeometryReader { proxy in
                let bounds = proxy.frame(in: .global)
                (effect.todayPath ?? Path())
                    .fill(LinearGradient(
                        colors: contrast == .increased
                            ? [Color(red: 0.02, green: 0.25, blue: 0.43), Color(red: 0.01, green: 0.16, blue: 0.30)]
                            : [Color(red: 0.06, green: 0.55, blue: 0.83), Color(red: 0.04, green: 0.35, blue: 0.69)],
                        startPoint: .top, endPoint: .bottom))
                    .onChange(of: bounds, initial: true) {
                        effect.frame = bounds
                        redraw()
                    }
            }
            .onChange(of: tick.date) {
                guard moving else { return }
                let now = ContinuousClock.now
                defer { last = now }
                guard let last else { return }
                let elapsed = last.duration(to: now).components
                mask.advance(seconds: Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18,
                             motion: source.sample())
                redraw()
            }
        }
        .onChange(of: frame, initial: true) { previous, current in
            if previous.renderer != current.renderer || current.renderer == .static {
                mask = LiquidSurfaceMask(renderer: current.renderer, seed: current.seed)
                last = nil
            }
            redraw()
        }
        .onAppear {
            mask = LiquidSurfaceMask(renderer: frame.renderer, seed: frame.seed)
            redraw()
        }
        .onChange(of: moving) { last = nil }
        .onDisappear {
            last = nil
            effect.todayPath = nil
        }
        .transaction { $0.disablesAnimations = true; $0.animation = nil }
        .clipped()
    }

    private func redraw() {
        effect.todayPath = mask.path(fill: frame.fill ?? 0, size: effect.frame.size)
    }
}

// MARK: - Add Drink

/// Crown-driven draft surface, independent of committed Today progress.
/// Receives only display progress; it owns no hydration, Crown or persistence state.
struct WatchLiquidSurface: View {
    /// Requested visual fill fraction; normalized by the motion model.
    let fraction: Double
    var variesWaves = false

    /// Shared per-screen motion and geometry used by the surface and submerged-text masks.
    var effect: WatchLiquidEffect
    /// Timestamp of the previous frame, reset when animation resumes or the view appears.
    @State private var lastFrame: Date?

    /// System contrast preference selecting the opaque dark-water palette.
    @Environment(\.colorSchemeContrast) private var contrast
    /// System preference to omit translucent layers.
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// System preference to snap the water level without waves or inertia.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// System reduced-luminance state, which disables animation.
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    /// Scene lifecycle used to prevent inactive animation.
    @Environment(\.scenePhase) private var scenePhase

    /// True only for an active, full-luminance scene with motion enabled.
    private var canAnimate: Bool {
        !reduceMotion && !luminanceReduced && scenePhase == .active
    }

    /// A capped 30fps surface that pauses when settled and snaps when animation is disabled.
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
                effect.motion.setTarget(fraction, variation: variesWaves ? .random(in: -1...1) : 0)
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

    /// Draws the wave layers using the current accessibility palette.
    ///
    /// - Parameter motion: Current visual simulation state, not the target hydration value.
    /// - Returns: A foreground wave plus an optional translucent rear wave; opaque modes omit the rear layer.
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

// MARK: - Shared Liquid Effect

/// Water and text share one contour per frame. Add Drink keeps its Crown-driven motion.
@Observable
final class WatchLiquidEffect {
    /// Today’s filled region in the vessel’s local coordinates.
    var todayPath: Path?
    /// Shared simulation state so water and text masks use identical foreground contours.
    var motion = WatchLiquidMotion(level: 0)
    /// Water container bounds in global coordinates; zero until geometry is available.
    var frame = CGRect.zero
    /// Whether the water view is mounted; prevents masks when water is absent.
    var isVisible = false
}

// MARK: - Submerged Text

extension View {
    /// Recolours submerged glyphs using the foreground wave in screen coordinates.
    /// - Parameter effect: The same effect instance used by the corresponding water surface.
    /// - Returns: Content with submerged portions recoloured white; the overlay is noninteractive and accessibility-hidden.
    func watchLiquidText(_ effect: WatchLiquidEffect) -> some View {
        modifier(WatchLiquidTextMask(effect: effect))
    }
}

/// Reuses the foreground wave to mask a white copy of text or ruler content.
private struct WatchLiquidTextMask: ViewModifier {
    /// Shared water geometry and motion used to align this local mask globally.
    let effect: WatchLiquidEffect

    /// Adds the mask only while the matching water surface is visible and measured.
    ///
    /// - Parameter content: Original view retaining its accessibility and interaction semantics.
    /// - Returns: Original content with a decorative, globally aligned submerged overlay.
    func body(content: Content) -> some View {
        content.overlay {
            if (effect.todayPath != nil || effect.isVisible) && effect.frame.width > 0 {
                content
                    .foregroundStyle(.white)
                    .mask {
                        GeometryReader { proxy in
                            let localFrame = proxy.frame(in: .global)
                            Group {
                                if let path = effect.todayPath {
                                    path.fill(.white)
                                } else {
                                    LiquidWave(fraction: effect.motion.level, phase: effect.motion.phase,
                                               amplitude: effect.motion.rippleAmplitude, surge: effect.motion.surge)
                                        .fill(.white)
                                }
                            }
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

// MARK: - Wave Geometry

/// Signed surge bows the surface with travel direction; ripples taper at empty/full.
private struct LiquidWave: Shape {
    /// Finite fill fraction from the motion model, clamped to 0–1 when drawing.
    let fraction: Double
    /// Ripple phase in radians.
    let phase: Double
    /// Nonnegative ripple amplitude in points before boundary tapering.
    let amplitude: Double
    /// Signed directional bow displacement in points.
    let surge: Double

    /// Samples the surface and closes the water shape along the bottom edge.
    ///
    /// - Parameter rect: Drawing bounds in points.
    /// - Returns: A filled-region path with tapered waves near empty/full, or an empty path for nonpositive bounds.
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

// MARK: - Preview

#Preview {
    WatchLiquidSurface(fraction: 0.5, effect: WatchLiquidEffect())
        .background(Color(red: 0.82, green: 0.93, blue: 0.97))
}
