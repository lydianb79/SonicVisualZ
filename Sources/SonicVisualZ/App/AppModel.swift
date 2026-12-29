import AppKit
import Combine
import Metal

/// Shared state between the renderer, the audio capture and the on-screen controls.
final class AppModel: ObservableObject {
    @Published var presetNames: [String] = []
    @Published var presetIndex = 0
    @Published var autoCycle = true { didSet { renderer?.autoCycle = autoCycle } }
    @Published var demoMode = false { didSet { applyAudioSource() } }
    @Published var hudVisible = true
    @Published var titleVisible = false
    @Published var hint: String?

    let analyzer = AudioAnalyzer()
    private(set) var renderer: Renderer?
    private var tap: SystemAudioTap?
    private var hudTimer: Timer?
    private var titleTimer: Timer?
    private var statusTimer: Timer?
    private var nextTapRetry: Float = 6
    private let debugLogging = CommandLine.arguments.contains("--debug")
    weak var window: NSWindow?

    var presetName: String { presetNames.indices.contains(presetIndex) ? presetNames[presetIndex] : "" }

    init() {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device, analyzer: analyzer) else { return }
        self.renderer = renderer
        presetNames = renderer.presets.map(\.name)
        renderer.onPresetChanged = { [weak self] index in
            self?.presetIndex = index
            self?.flashTitle()
        }
        let saved = UserDefaults.standard.integer(forKey: "preset")
        renderer.setPreset(saved, animated: false)
        renderer.precompileAll()
        if UserDefaults.standard.object(forKey: "autoCycle") != nil {
            autoCycle = UserDefaults.standard.bool(forKey: "autoCycle")
        }
        renderer.autoCycle = autoCycle
        if CommandLine.arguments.contains("--demo") { demoMode = true }
    }

    func start() {
        tap = SystemAudioTap(analyzer: analyzer)
        applyAudioSource()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refreshHint() }
        showHUD()
    }

    func shutdown() {
        tap?.stop()
        UserDefaults.standard.set(presetIndex, forKey: "preset")
        UserDefaults.standard.set(autoCycle, forKey: "autoCycle")
    }

    private func applyAudioSource() {
        guard let tap else { return }
        if demoMode {
            tap.stop()
            analyzer.sampleRate = 48000
            renderer?.demo = DemoSynth()
        } else {
            renderer?.demo = nil
            tap.start()
        }
        refreshHint()
    }

    private func refreshHint() {
        // Capture stays silent until the permission prompt is answered; reconnect now and then
        // so the music appears without relaunching.
        if !demoMode, let tap {
            if analyzer.silentSeconds < 1 {
                nextTapRetry = 6
            } else if analyzer.silentSeconds > nextTapRetry {
                nextTapRetry = analyzer.silentSeconds + 15
                tap.start()
            }
        }
        if debugLogging {
            let line = String(format: "frames=%d preset=%@ tap=%@ silent=%.1fs level=%.2f bass=%.2f beats=%.0f bpm=%.1f error=%@\n",
                              renderer?.frameCount ?? -1, presetName, (tap?.isRunning ?? false) ? "running" : "stopped",
                              analyzer.silentSeconds, analyzer.level, analyzer.bass, analyzer.beatCount, analyzer.bpm, tap?.lastError ?? "none")
            FileHandle.standardError.write(Data(line.utf8))
        }
        let newHint: String?
        if demoMode {
            newHint = nil
        } else if let error = tap?.lastError {
            newHint = "\(error). Press D for the built-in demo."
        } else if analyzer.silentSeconds > 4 {
            newHint = "Waiting for sound. Play some music — if nothing happens, allow SonicVisualZ under System Settings › Privacy & Security › Screen & System Audio Recording › System Audio Recording Only. Press D for a demo."
        } else {
            newHint = nil
        }
        if newHint != hint { hint = newHint }
    }

    // MARK: Actions

    func next() { renderer?.nextPreset() }
    func previous() { renderer?.previousPreset() }
    func select(_ index: Int) { renderer?.setPreset(index) }
    func toggleFullscreen() { window?.toggleFullScreen(nil) }

    func showHUD() {
        if !hudVisible { hudVisible = true }
        hudTimer?.invalidate()
        hudTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.hudVisible = false
            if let window = self.window, window.isKeyWindow,
               window.frame.contains(NSEvent.mouseLocation) {
                NSCursor.setHiddenUntilMouseMoves(true)
            }
        }
    }

    private func flashTitle() {
        titleVisible = true
        titleTimer?.invalidate()
        titleTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            self?.titleVisible = false
        }
    }
}
