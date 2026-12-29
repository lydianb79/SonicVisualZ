import AppKit
import Metal
import MetalKit
import simd

struct SceneUniforms {
    var res = SIMD4<Float>(repeating: 0)     // width, height, time, dt
    var bands = SIMD4<Float>(repeating: 0)   // bass, mid, treble, level
    var beat = SIMD4<Float>(repeating: 0)    // beat pulse, beat count, transition, history phase
    var times = SIMD4<Float>(repeating: 0)   // bassTime, midTime, trebleTime, flowTime
    var extra = SIMD4<Float>(repeating: 0)   // beat phase, kick, snap, bpm
    var variation = SIMD4<Float>(repeating: 0) // section, section blend
}

struct PostUniforms {
    var a = SIMD4<Float>(repeating: 0)
    var b = SIMD4<Float>(repeating: 0)
}

struct Preset {
    let name: String
    let file: String
    let source: String
}

/// Renders the current preset into an HDR buffer (with access to the previous frame
/// for feedback effects), then applies bloom, tone mapping and a little lens character.
final class Renderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    let analyzer: AudioAnalyzer
    private let queue: MTLCommandQueue

    private(set) var presets: [Preset] = []
    private(set) var currentIndex = 0
    var autoCycle = true
    var cycleInterval: Double = 40
    var demo: DemoSynth?
    var onPresetChanged: ((Int) -> Void)?
    private(set) var frameCount = 0

    private var commonSource = ""
    private var sceneFooter = ""
    private var pipelines: [Int: MTLRenderPipelineState] = [:]
    private var failed: Set<Int> = []
    private let pipelineLock = NSLock()

    private var postLibrary: MTLLibrary?
    private var downPipeline: MTLRenderPipelineState?
    private var upPipeline: MTLRenderPipelineState?
    private var compositePipelines: [MTLPixelFormat: MTLRenderPipelineState] = [:]

    private let linearSampler: MTLSamplerState
    private var spectrumTexture: MTLTexture
    private var waveTexture: MTLTexture
    private var historyTexture: MTLTexture
    private var sceneTextures: [MTLTexture] = []
    private var bloomTextures: [MTLTexture] = []
    private var sceneIndex = 0
    private var targetSize = (0, 0)

    private var time: Float = 0
    private var transition: Float = 1
    private var sinceSwitch: Double = 0
    private var section: Float = 0
    private var sectionBlend: Float = 1
    private var sectionTime: Float = 0
    private var sectionBeatStart: Float = 0
    private var lastFrameTime: CFTimeInterval = 0
    private var scratch16 = [UInt16](repeating: 0, count: 512)

    private let sceneFormat: MTLPixelFormat = .rgba16Float
    private let maxSceneHeight = 1080
    private let bloomLevels = 6

    init?(device: MTLDevice, analyzer: AudioAnalyzer) {
        guard let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.analyzer = analyzer
        self.queue = queue

        let sampler = MTLSamplerDescriptor()
        sampler.minFilter = .linear
        sampler.magFilter = .linear
        sampler.sAddressMode = .clampToEdge
        sampler.tAddressMode = .clampToEdge
        linearSampler = device.makeSamplerState(descriptor: sampler)!

        func dataTexture(_ w: Int, _ h: Int) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Unorm, width: w, height: h, mipmapped: false)
            d.usage = .shaderRead
            d.storageMode = device.hasUnifiedMemory ? .shared : .managed
            return device.makeTexture(descriptor: d)!
        }
        spectrumTexture = dataTexture(AudioAnalyzer.bandCount, 1)
        waveTexture = dataTexture(AudioAnalyzer.waveCount, 1)
        historyTexture = dataTexture(AudioAnalyzer.bandCount, AudioAnalyzer.historyRows)
        super.init()

        loadShaders()
    }

    // MARK: - Shader loading

    static func shaderDirectory() -> URL? {
        var candidates: [URL] = []
        if let env = ProcessInfo.processInfo.environment["SONICVISUALZ_SHADERS"] {
            candidates.append(URL(fileURLWithPath: env))
        }
        if let res = Bundle.main.resourceURL { candidates.append(res.appendingPathComponent("Shaders")) }
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Shaders"))
        return candidates.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Common.metal").path) }
    }

    static var userPresetDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SonicVisualZ/Presets")
    }

    private func loadShaders() {
        guard let dir = Self.shaderDirectory() else {
            NSLog("SonicVisualZ: shader directory not found")
            return
        }
        func read(_ name: String) -> String {
            (try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)) ?? ""
        }
        commonSource = read("Common.metal")
        sceneFooter = read("Scene.metal")

        do {
            let library = try device.makeLibrary(source: commonSource + "\n" + read("Post.metal"), options: nil)
            postLibrary = library
            downPipeline = try makePipeline(library, fragment: "bloom_down_fs", format: sceneFormat, additive: false)
            upPipeline = try makePipeline(library, fragment: "bloom_up_fs", format: sceneFormat, additive: true)
        } catch {
            NSLog("SonicVisualZ: post shader error: \(error)")
        }

        var files: [URL] = []
        for folder in [dir.appendingPathComponent("Presets"), Self.userPresetDirectory] {
            let found = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            files += found.filter { $0.pathExtension == "metal" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
        presets = files.compactMap { url in
            guard let source = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            var name = url.deletingPathExtension().lastPathComponent
            if let line = source.split(separator: "\n").first(where: { $0.hasPrefix("// name:") }) {
                name = line.dropFirst("// name:".count).trimmingCharacters(in: .whitespaces)
            }
            return Preset(name: name, file: url.lastPathComponent, source: source)
        }
    }

    private func makePipeline(_ library: MTLLibrary, fragment: String, format: MTLPixelFormat, additive: Bool) throws -> MTLRenderPipelineState {
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "fullscreen_vs")
        d.fragmentFunction = library.makeFunction(name: fragment)
        d.colorAttachments[0].pixelFormat = format
        if additive {
            let a = d.colorAttachments[0]!
            a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = .one
            a.destinationRGBBlendFactor = .one
            a.sourceAlphaBlendFactor = .one
            a.destinationAlphaBlendFactor = .one
        }
        return try device.makeRenderPipelineState(descriptor: d)
    }

    /// Compiles (or fetches) the pipeline for a preset. Safe to call from any thread.
    @discardableResult
    func pipeline(for index: Int) -> MTLRenderPipelineState? {
        pipelineLock.lock()
        defer { pipelineLock.unlock() }
        if let p = pipelines[index] { return p }
        if failed.contains(index) || !presets.indices.contains(index) { return nil }
        let source = commonSource + "\n" + presets[index].source + "\n" + sceneFooter
        do {
            let library = try device.makeLibrary(source: source, options: nil)
            let p = try makePipeline(library, fragment: "scene_fs", format: sceneFormat, additive: false)
            pipelines[index] = p
            return p
        } catch {
            NSLog("SonicVisualZ: preset '\(presets[index].name)' failed to compile: \(error)")
            failed.insert(index)
            return nil
        }
    }

    /// Warm up every preset in the background so switching never stutters.
    func precompileAll() {
        let count = presets.count
        DispatchQueue.global(qos: .utility).async { [weak self] in
            for i in 0..<count { self?.pipeline(for: i) }
        }
    }

    // MARK: - Preset control

    func setPreset(_ index: Int, animated: Bool = true) {
        guard !presets.isEmpty else { return }
        let n = presets.count
        var i = ((index % n) + n) % n
        // Skip presets that failed to compile.
        var attempts = 0
        while pipeline(for: i) == nil && attempts < n {
            i = (i + 1) % n
            attempts += 1
        }
        currentIndex = i
        transition = animated ? 0 : 1
        sinceSwitch = 0
        onPresetChanged?(i)
    }

    func nextPreset() { setPreset(currentIndex + 1) }
    func previousPreset() {
        guard !presets.isEmpty else { return }
        let n = presets.count
        var i = (currentIndex - 1 + n) % n
        var attempts = 0
        while pipeline(for: i) == nil && attempts < n {
            i = (i - 1 + n) % n
            attempts += 1
        }
        setPreset(i)
    }

    // MARK: - Render targets

    private func renderTexture(_ w: Int, _ h: Int) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: sceneFormat, width: max(1, w), height: max(1, h), mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        return device.makeTexture(descriptor: d)!
    }

    private func ensureTargets(width: Int, height: Int, commandBuffer: MTLCommandBuffer) {
        guard targetSize != (width, height) || sceneTextures.isEmpty else { return }
        targetSize = (width, height)
        let scale = min(1.0, Double(maxSceneHeight) / Double(height))
        let sw = max(16, Int(Double(width) * scale))
        let sh = max(16, Int(Double(height) * scale))
        sceneTextures = [renderTexture(sw, sh), renderTexture(sw, sh)]
        bloomTextures = (1...bloomLevels).map { renderTexture(sw >> $0, sh >> $0) }
        for texture in sceneTextures {
            pass(commandBuffer, target: texture, load: .clear) { _ in }
        }
    }

    private func pass(_ commandBuffer: MTLCommandBuffer, target: MTLTexture, load: MTLLoadAction = .dontCare, _ body: (MTLRenderCommandEncoder) -> Void) {
        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = target
        d.colorAttachments[0].loadAction = load
        d.colorAttachments[0].storeAction = .store
        d.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: d) else { return }
        body(encoder)
        encoder.endEncoding()
    }

    private func upload(_ values: [Float], to texture: MTLTexture, signed: Bool) {
        let n = values.count
        if scratch16.count < n { scratch16 = [UInt16](repeating: 0, count: n) }
        for i in 0..<n {
            let v = signed ? values[i] * 0.5 + 0.5 : values[i]
            scratch16[i] = UInt16(max(0, min(1, v)) * 65535)
        }
        scratch16.withUnsafeBytes {
            texture.replace(region: MTLRegionMake2D(0, 0, n, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: n * 2)
        }
    }

    // MARK: - Frame

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable, let commandBuffer = queue.makeCommandBuffer() else { return }
        let now = CACurrentMediaTime()
        let dt = lastFrameTime == 0 ? 1.0 / 60.0 : min(1.0 / 15.0, max(1.0 / 240.0, now - lastFrameTime))
        lastFrameTime = now
        frameCount += 1
        render(dt: Float(dt), target: drawable.texture, commandBuffer: commandBuffer)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    func render(dt: Float, target: MTLTexture, commandBuffer: MTLCommandBuffer) {
        if let demo { analyzer.push(demo.generate(seconds: Double(dt))) }
        analyzer.update(dt: dt)
        time += dt
        transition = min(1, transition + dt / 1.6)

        // A new section every 16 beats (or after a while without a clear beat): presets use it
        // to change camera, shape and palette.
        sectionTime += dt
        sectionBlend = min(1, sectionBlend + dt / 2.5)
        if (analyzer.beatCount - sectionBeatStart >= 16 && sectionTime > 5) || sectionTime > 16 {
            section += 1
            sectionBlend = 0
            sectionTime = 0
            sectionBeatStart = analyzer.beatCount
        }

        // Change preset on a beat once the interval has passed.
        sinceSwitch += Double(dt)
        if autoCycle, presets.count > 1,
           sinceSwitch > cycleInterval, analyzer.beat > 0.95 || sinceSwitch > cycleInterval + 4 {
            nextPreset()
        }

        ensureTargets(width: target.width, height: target.height, commandBuffer: commandBuffer)
        guard let scenePipeline = pipeline(for: currentIndex),
              let downPipeline, let upPipeline,
              let compositePipeline = compositePipeline(for: target.pixelFormat) else {
            pass(commandBuffer, target: target, load: .clear) { _ in }
            return
        }

        upload(analyzer.spectrum, to: spectrumTexture, signed: false)
        upload(analyzer.wave, to: waveTexture, signed: true)
        analyzer.history.withUnsafeBytes {
            historyTexture.replace(
                region: MTLRegionMake2D(0, 0, AudioAnalyzer.bandCount, AudioAnalyzer.historyRows),
                mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: AudioAnalyzer.bandCount * 2)
        }

        let scene = sceneTextures[sceneIndex]
        let previous = sceneTextures[1 - sceneIndex]
        var uniforms = SceneUniforms(
            res: SIMD4(Float(scene.width), Float(scene.height), time, dt),
            bands: SIMD4(analyzer.bass, analyzer.mid, analyzer.treble, analyzer.level),
            beat: SIMD4(analyzer.beat, analyzer.beatCount, transition, analyzer.historyPhase),
            times: SIMD4(analyzer.bassTime, analyzer.midTime, analyzer.trebleTime, analyzer.flowTime),
            extra: SIMD4(analyzer.beatPhase, analyzer.kick, analyzer.snap, analyzer.bpm),
            variation: SIMD4(section, sectionBlend, 0, 0))

        // 1. Scene
        pass(commandBuffer, target: scene) { e in
            e.setRenderPipelineState(scenePipeline)
            e.setFragmentBytes(&uniforms, length: MemoryLayout<SceneUniforms>.stride, index: 0)
            e.setFragmentTexture(spectrumTexture, index: 0)
            e.setFragmentTexture(waveTexture, index: 1)
            e.setFragmentTexture(historyTexture, index: 2)
            e.setFragmentTexture(previous, index: 3)
            e.setFragmentSamplerState(linearSampler, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }

        // 2. Bloom: progressively downsample, then add back up the chain.
        var source = scene
        for (i, level) in bloomTextures.enumerated() {
            var u = PostUniforms(a: SIMD4(1 / Float(source.width), 1 / Float(source.height), i == 0 ? 1 : 0, 1.0))
            pass(commandBuffer, target: level) { e in
                e.setRenderPipelineState(downPipeline)
                e.setFragmentBytes(&u, length: MemoryLayout<PostUniforms>.stride, index: 0)
                e.setFragmentTexture(source, index: 0)
                e.setFragmentSamplerState(linearSampler, index: 0)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            source = level
        }
        for i in stride(from: bloomTextures.count - 2, through: 0, by: -1) {
            let small = bloomTextures[i + 1]
            var u = PostUniforms(a: SIMD4(1 / Float(small.width), 1 / Float(small.height), 0, 0))
            pass(commandBuffer, target: bloomTextures[i], load: .load) { e in
                e.setRenderPipelineState(upPipeline)
                e.setFragmentBytes(&u, length: MemoryLayout<PostUniforms>.stride, index: 0)
                e.setFragmentTexture(small, index: 0)
                e.setFragmentSamplerState(linearSampler, index: 0)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }

        // 3. Composite to the screen
        var post = PostUniforms(
            a: SIMD4(0.0012 + 0.004 * analyzer.kick, 0.075, 1.0, time),
            b: SIMD4(0.35, 0.025, 0, 0))
        pass(commandBuffer, target: target) { e in
            e.setRenderPipelineState(compositePipeline)
            e.setFragmentBytes(&post, length: MemoryLayout<PostUniforms>.stride, index: 0)
            e.setFragmentTexture(scene, index: 0)
            e.setFragmentTexture(bloomTextures[0], index: 1)
            e.setFragmentSamplerState(linearSampler, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }

        sceneIndex = 1 - sceneIndex
    }

    private func compositePipeline(for format: MTLPixelFormat) -> MTLRenderPipelineState? {
        if let p = compositePipelines[format] { return p }
        guard let postLibrary,
              let p = try? makePipeline(postLibrary, fragment: "composite_fs", format: format, additive: false) else { return nil }
        compositePipelines[format] = p
        return p
    }

    // MARK: - Offscreen rendering (used for snapshots and self-tests)

    /// Simulates `frames` frames of the built-in demo groove and returns the last one.
    func snapshot(preset index: Int, width: Int, height: Int, frames: Int) -> CGImage? {
        guard pipeline(for: index) != nil else { return nil }
        currentIndex = index
        transition = 1
        sinceSwitch = 0
        let savedCycle = autoCycle
        autoCycle = false
        defer { autoCycle = savedCycle }
        if demo == nil { demo = DemoSynth() }

        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = device.hasUnifiedMemory ? .shared : .managed
        guard let target = device.makeTexture(descriptor: d) else { return nil }

        for frame in 0..<frames {
            guard let commandBuffer = queue.makeCommandBuffer() else { return nil }
            render(dt: 1.0 / 60.0, target: target, commandBuffer: commandBuffer)
            if frame == frames - 1, !device.hasUnifiedMemory, let blit = commandBuffer.makeBlitCommandEncoder() {
                blit.synchronize(resource: target)
                blit.endEncoding()
            }
            commandBuffer.commit()
            if frame % 8 == 7 || frame == frames - 1 { commandBuffer.waitUntilCompleted() }
        }

        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: info),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
