import SwiftUI
import MetalKit

/// The fixed half-filled glass study. The simulation owns its particle state.
public struct LiquidOView: View {
    private let surface: GlassSurface

    /// - Parameters:
    ///   - tilt: Target vessel angle in degrees, clamped to ±30.
    ///   - particleIterations: Solver iterations per 1/60-second step, clamped to 1...5.
    ///   - playing: Advance on each displayed frame while true.
    ///   - reset: Increment to rebuild the original upright glass.
    ///   - step: Increment while paused to advance one frame.
    ///   - onFrame: Main-queue presentation timestamp and CPU simulation duration, both in seconds.
    ///     Simulator uses the draw timestamp because presentation timing is unavailable.
    ///   - onFailure: Main-queue error message if Metal setup fails.
    public init(
        tilt: Double = 0, particleIterations: Int = 1, playing: Bool = true,
        reset: Int = 0, step: Int = 0,
        onFrame: ((Double, Double) -> Void)? = nil,
        onFailure: @escaping (String) -> Void = { _ in }
    ) {
        surface = GlassSurface(tilt: tilt, particleIterations: particleIterations, playing: playing,
                               reset: reset, step: step, onFrame: onFrame, onFailure: onFailure)
    }

    public var body: some View { surface }
}

#if os(macOS)
private typealias PlatformView = NSViewRepresentable
#else
private typealias PlatformView = UIViewRepresentable
#endif

private struct GlassSurface: PlatformView {
    let tilt: Double
    let particleIterations: Int
    let playing: Bool
    let reset: Int
    let step: Int
    let onFrame: ((Double, Double) -> Void)?
    let onFailure: (String) -> Void

    var screenAspect: Float? = nil
    var radiusFraction: Float = 0
    var settings = ParticleSettings()
    var gravity: (() -> SIMD2<Float>)? = nil

    func makeCoordinator() -> WaveRenderer { WaveRenderer(screenAspect: screenAspect, radiusFraction: radiusFraction, settings: settings) }

    #if os(macOS)
    func makeNSView(context: Context) -> MTKView { makeView(context) }
    func updateNSView(_ view: MTKView, context: Context) { update(view, context) }
    #else
    func makeUIView(context: Context) -> MTKView { makeView(context) }
    func updateUIView(_ view: MTKView, context: Context) { update(view, context) }
    #endif

    private func makeView(_ context: Context) -> MTKView {
        let view = MTKView(frame: .zero)
        #if os(iOS)
        if #available(iOS 26, *), screenAspect != nil {
            view.cornerConfiguration = .corners(radius: .containerConcentric())
            view.clipsToBounds = true
        }
        #endif
        do { try context.coordinator.prepare(view: view) }
        catch {
            let message = error.localizedDescription
            DispatchQueue.main.async { onFailure(message) }
        }
        return view
    }

    private func update(_ view: MTKView, _ context: Context) {
        let renderer = context.coordinator
        renderer.gravity = gravity
        renderer.framePresented = onFrame
        renderer.playing = playing
        if renderer.resetToken != reset { renderer.resetToken = reset; renderer.resetWorld() }
        if screenAspect != nil { renderer.setPhysics(settings) }
        renderer.setParticleIterations(Int32(clamping: particleIterations))
        if renderer.stepToken != step { renderer.stepToken = step; renderer.advance() }
        renderer.setTilt(Float(tilt))
        view.isPaused = !playing
        if !playing { view.draw() }
    }
}

/// Live controls for the screen simulation. Enabled materials use LiquidFun’s native strengths.
public struct ParticleSettings: Equatable {
    public var density = 1.0
    public var damping = 0.2
    public var pressureStrength = 0.05
    public var gravityScale = 1.0
    public var particleRadius = 0.025
    public var surfaceTension = false
    public var viscosity = false
    private(set) var fill: Float?

    /// Calibrated viscous water for an upright portrait screen. Values above goal fill the tank.
    public init(progress: Double) {
        fill = progress.isFinite ? Float(min(1, max(0, progress))) : 0
        particleRadius = 0.04
        viscosity = true
    }

    public init() {}
}

/// Particle outlines in an edge-to-edge portrait container, without a visible vessel.
public struct LiquidOParticleView: View {
    private let playing: Bool
    private let settings: ParticleSettings
    private let gravity: (() -> SIMD2<Float>)?
    @State private var cornerRadius: CGFloat? = {
        #if os(iOS)
        if #available(iOS 26, *) { return nil }
        #endif
        return 0
    }()
    private let onFrame: ((Double, Double) -> Void)?

    /// - Parameters:
    ///   - playing: Advance while the playground is visible.
    ///   - settings: Pressure and radius rebuild the water. Other settings apply live.
    ///   - gravity: Latest screen-plane gravity in g, positive right and up, sampled before each step.
    ///   - onFrame: Presentation time and CPU step duration in seconds. Simulator uses draw time.
    public init(
        playing: Bool = true, settings: ParticleSettings = ParticleSettings(), gravity: (() -> SIMD2<Float>)? = nil,
        onFrame: ((Double, Double) -> Void)? = nil
    ) {
        self.playing = playing
        self.settings = settings
        self.gravity = gravity
        self.onFrame = onFrame
    }

    public var body: some View {
        GeometryReader { proxy in
            if let cornerRadius, proxy.size.width > 0 && proxy.size.height > 0 {
                let aspect = Float(proxy.size.width / proxy.size.height)
                let radiusFraction = Float(cornerRadius / proxy.size.height)
                GlassSurface(tilt: 0, particleIterations: 2, playing: playing, reset: 0, step: 0,
                             onFrame: onFrame, onFailure: { print($0) }, screenAspect: aspect,
                             radiusFraction: radiusFraction, settings: settings, gravity: gravity)
                    .id(SIMD2(aspect, radiusFraction))
            }
        }
        #if os(iOS)
        .background {
            if #available(iOS 26, *) { DisplayCorners(radius: $cornerRadius) }
        }
        #endif
    }
}

#if os(iOS)
@available(iOS 26, *)
private struct DisplayCorners: UIViewRepresentable {
    @Binding var radius: CGFloat?

    final class Probe: UIView {
        var update: ((CGFloat) -> Void)?
        override func layoutSubviews() {
            super.layoutSubviews()
            let value = effectiveRadius(corner: .bottomLeft)
            DispatchQueue.main.async { [weak self] in self?.update?(value) }
        }
    }

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.cornerConfiguration = .corners(radius: .containerConcentric())
        view.update = { if radius != $0 { radius = $0 } }
        return view
    }

    func updateUIView(_ view: Probe, context: Context) {}
}
#endif
