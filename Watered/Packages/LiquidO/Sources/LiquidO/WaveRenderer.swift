import CLiquidO
import MetalKit

private enum RenderError: LocalizedError {
    case unavailable(String)
    var errorDescription: String? {
        switch self { case .unavailable(let reason): return reason }
    }
}

final class WaveRenderer: NSObject, MTKViewDelegate {
    private var world: OpaquePointer?
    private let surface: SpringSurface?
    private let glass: Bool
    private let screenAspect: Float?
    private let radiusFraction: Float
    private let preparationQueue = DispatchQueue(label: "LiquidO.water", qos: .userInitiated)
    private var pending: DispatchWorkItem?
    private var revision = 0
    private var activeGrid = ParticleSettings()
    private var card = ScreenObstacle()
    private var button = ScreenObstacle()

    func setObstacles(card: ScreenObstacle, button: ScreenObstacle) {
        guard let world, screenAspect != nil else { return }
        self.card = card
        self.button = button
        ScreenSetObstacles(world, card, button)
    }

    private static func makeScreen(_ aspect: Float, _ corner: Float, _ settings: ParticleSettings) -> OpaquePointer {
        if let fill = settings.fill { return ScreenCreateFilled(aspect, corner, fill)! }
        return ScreenCreate(aspect, corner, Float(settings.pressureStrength), Float(settings.particleRadius))!
    }

    init(glass: Bool = true, screenAspect: Float? = nil, radiusFraction: Float = 0,
         springs: Bool = false, settings: ParticleSettings = ParticleSettings()) {
        activeGrid = settings
        appliedSettings = settings
        self.surface = springs ? SpringSurface() : nil
        self.radiusFraction = radiusFraction
        self.glass = glass
        self.screenAspect = screenAspect
        if springs {
            vertices = Array(repeating: WavePoint(x: 0, y: 0), count: SpringSurface.count * 2)
        } else if let screenAspect {
            vertices = []
            world = Self.makeScreen(screenAspect, radiusFraction, settings)
        } else {
            world = glass ? GlassCreate()! : WaveCreate()!
        }
        super.init()
        surface?.fill = settings.fill ?? 0.5
        if screenAspect != nil && !springs { applyLiveSettings() }
    }
    private var appliedSettings = ParticleSettings()

    func setFill(_ fill: Float) { surface?.fill = fill }

    func setPhysics(_ settings: ParticleSettings) {
        guard surface == nil, let aspect = screenAspect, settings != appliedSettings else { return }
        let previous = appliedSettings
        appliedSettings = settings
        applyLiveSettings()
        guard previous.fill != settings.fill || previous.pressureStrength != settings.pressureStrength ||
              previous.particleRadius != settings.particleRadius else { return }

        pending?.cancel()
        revision += 1
        guard activeGrid.fill != settings.fill || activeGrid.pressureStrength != settings.pressureStrength ||
              activeGrid.particleRadius != settings.particleRadius else { return }

        // Warm up an independent world while Metal continues drawing the current one.
        let token = revision
        let corner = radiusFraction
        let work = DispatchWorkItem { [weak self] in
            let replacement = WaveRenderer.makeScreen(aspect, corner, settings)
            DispatchQueue.main.async {
                guard let self, self.revision == token else {
                    WaveDestroy(replacement)
                    return
                }
                WaveDestroy(self.world)
                self.world = replacement
                self.activeGrid = settings
                self.applyLiveSettings()
                ScreenSetObstacles(replacement, self.card, self.button)
                self.pending = nil
            }
        }
        pending = work
        preparationQueue.async(execute: work)
    }

    private func applyLiveSettings() {
        let settings = appliedSettings
        ScreenSetGravityScale(world, Float(settings.gravityScale))
        ScreenSetDensity(world, Float(settings.density))
        ScreenSetMaterial(world, Float(settings.damping), settings.surfaceTension, settings.viscosity)
    }

    func setParticleIterations(_ count: Int32) { GlassSetParticleIterations(world, count) }
    func setTilt(_ degrees: Float) { GlassSetTilt(world, degrees) }
    private var device: MTLDevice!
    private var queue: MTLCommandQueue!
    private var pipeline: MTLRenderPipelineState!
    private var vertices = [WavePoint](repeating: WavePoint(x: 0, y: 0), count: 30000)
    private var buffers: [MTLBuffer] = []
    private var fields: [MTLTexture] = []
    private var density: [Float] = []
    private var pixels: [UInt8] = []
    private var index = 0
    private let inFlight = DispatchSemaphore(value: 3)
    var framePresented: ((Double, Double) -> Void)?
    var playing = true
    var resetToken = 0
    var stepToken = 0
    deinit {
        pending?.cancel()
        if let world { WaveDestroy(world) }
    }
    func resetWorld() {
        guard screenAspect == nil else { return }
        WaveDestroy(world)
        world = glass ? GlassCreate()! : WaveCreate()!
    }
    var gravity: (() -> SIMD2<Float>)?
    func advance() {
        if let surface {
            surface.step(gravity: gravity?() ?? SIMD2(0, -1))
            return
        }
        if let sample = gravity?() {
            ScreenSetGravity(world, sample.x, sample.y)
        }
        WaveStep(world)
    }
    func prepare(view: MTKView) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw RenderError.unavailable("Metal unavailable") }
        try prepare(device: device)
        view.device = device
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = screenAspect == nil ? MTLClearColorMake(0.94, 0.94, 0.94, 1) : MTLClearColorMake(0, 0, 0, 0)
        #if os(iOS)
        if screenAspect != nil {
            view.isOpaque = false
            view.backgroundColor = .clear
            view.layer.isOpaque = false
        }
        #endif
        view.preferredFramesPerSecond = 60
        view.delegate = self
    }
    private func prepare(device: MTLDevice) throws {
        self.device = device
        guard let url = Bundle.module.url(forResource: "Wave.metal", withExtension: "txt"), let queue = device.makeCommandQueue() else { throw RenderError.unavailable("Wave renderer unavailable") }
        self.queue = queue
        let library = try device.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil)
        let desc = MTLRenderPipelineDescriptor()
        let lines = screenAspect == nil ? "waveLines" : "fluidQuad"
        desc.vertexFunction = library.makeFunction(name: surface == nil ? lines : "springStrip")
        let ink = screenAspect == nil ? "waveInk" : "fluidInk"
        desc.fragmentFunction = library.makeFunction(name: surface == nil ? ink : "springInk")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try device.makeRenderPipelineState(descriptor: desc)
        if let screenAspect, surface == nil {
            let height = 216
            let width = max(1, Int((Float(height) * screenAspect).rounded()))
            let field = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm,
                width: width, height: height, mipmapped: false)
            field.storageMode = .shared
            field.usage = .shaderRead
            density = Array(repeating: 0, count: width * height)
            pixels = Array(repeating: 0, count: width * height)
            for _ in 0..<3 {
                guard let texture = device.makeTexture(descriptor: field) else {
                    throw RenderError.unavailable("Cannot allocate water density field")
                }
                fields.append(texture)
            }
            return
        }
        for _ in 0..<3 {
            guard let buffer = device.makeBuffer(length: vertices.count*MemoryLayout<WavePoint>.stride, options: .storageModeShared) else { throw RenderError.unavailable("Cannot allocate line buffer") }
            buffers.append(buffer)
        }
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable, let pass = view.currentRenderPassDescriptor, let command = queue?.makeCommandBuffer() else { return }
        // Match the browser: one fixed physics step before each displayed frame.
        if playing {
            let start = CACurrentMediaTime()
            advance()
            let cost = CACurrentMediaTime() - start
            if let framePresented {
                #if targetEnvironment(simulator)
                // Simulator drawables do not expose presentation callbacks.
                DispatchQueue.main.async { framePresented(start, cost) }
                #else
                drawable.addPresentedHandler { frame in
                    let time = frame.presentedTime
                    DispatchQueue.main.async { framePresented(time, cost) }
                }
                #endif
            }
        }
        inFlight.wait()
        index = (index + 1) % (fields.isEmpty ? buffers.count : fields.count)
        encode(command: command, pass: pass, width: drawable.texture.width, height: drawable.texture.height)
        let semaphore = inFlight
        command.addCompletedHandler { _ in semaphore.signal() }
        command.present(drawable); command.commit()
    }
    private func encode(command: MTLCommandBuffer, pass: MTLRenderPassDescriptor, width: Int, height: Int) {
        if !fields.isEmpty, let screenAspect {
            let field = fields[index]
            let radius = ScreenDensityField(world, &density, &pixels, Int32(field.width), Int32(field.height))
            pixels.withUnsafeBytes {
                field.replace(region: MTLRegionMake2D(0, 0, field.width, field.height), mipmapLevel: 0,
                              withBytes: $0.baseAddress!, bytesPerRow: field.width)
            }
            guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
            var parameters = SIMD2<Float>(screenAspect, radius)
            var corner = radiusFraction
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentTexture(field, index: 0)
            encoder.setFragmentBytes(&parameters, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
            encoder.setFragmentBytes(&corner, length: MemoryLayout<Float>.stride, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            return
        }
        let count: Int
        if let surface, let screenAspect {
            surface.writeStrip(aspect: screenAspect) { i, point in
                vertices[i] = WavePoint(x: point.x, y: point.y)
            }
            count = vertices.count
        } else {
            count = Int(WaveCopyLines(world, &vertices, Int32(vertices.count)))
        }
        vertices.withUnsafeBytes { buffers[index].contents().copyMemory(from: $0.baseAddress!, byteCount: count*MemoryLayout<WavePoint>.stride) }
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
        var size = SIMD2(Float(width), Float(height))
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(buffers[index], offset: 0, index: 0)
        encoder.setVertexBytes(&size, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
        if let surface {
            var water = SIMD4<Float>(surface.spread, surface.ripple, surface.phase, radiusFraction)
            encoder.setFragmentBytes(&water, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        }
        encoder.drawPrimitives(type: surface == nil ? .line : .triangleStrip, vertexStart: 0, vertexCount: count)
        encoder.endEncoding()
    }
    #if os(macOS)
    static func snapshot(path: String, frames: Int, glass: Bool = false, tilt: Float = 0) throws {
        let renderer = WaveRenderer(glass: glass)
        renderer.setTilt(tilt)
        guard let device = MTLCreateSystemDefaultDevice() else { throw RenderError.unavailable("Metal unavailable") }
        try renderer.prepare(device: device)
        for _ in 0..<max(0,frames) { renderer.advance() }
        let width = 1200, height = 700
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        desc.usage = .renderTarget; desc.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: desc), let command = renderer.queue.makeCommandBuffer() else { throw RenderError.unavailable("Snapshot unavailable") }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0.94,0.94,0.94,1)
        renderer.encode(command: command, pass: pass, width: width, height: height)
        command.commit(); command.waitUntilCompleted()
        if let error = command.error { throw error }
        var bytes = [UInt8](repeating: 0,count: width*height*4)
        texture.getBytes(&bytes, bytesPerRow: width*4, from: MTLRegionMake2D(0,0,width,height), mipmapLevel: 0)
        for i in stride(from: 0,to: bytes.count,by: 4) { bytes.swapAt(i,i+2) }
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,pixelsWide: width,pixelsHigh: height,bitsPerSample: 8,samplesPerPixel: 4,hasAlpha: true,isPlanar: false,colorSpaceName: .deviceRGB,bytesPerRow: width*4,bitsPerPixel: 32),let destination = bitmap.bitmapData else { throw RenderError.unavailable("Cannot encode snapshot") }
        bytes.withUnsafeBytes { destination.update(from: $0.bindMemory(to: UInt8.self).baseAddress!,count: bytes.count) }
        try bitmap.representation(using: .png,properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
    #endif
}
