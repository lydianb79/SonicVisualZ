import AppKit
import Metal

// `SonicVisualZ --snapshot <dir> [--frames N] [--size WxH]` renders every preset offscreen
// against the built-in demo groove and writes PNGs. Used to check the shaders.
let arguments = CommandLine.arguments
if let i = arguments.firstIndex(of: "--snapshot"), i + 1 < arguments.count {
    let directory = URL(fileURLWithPath: arguments[i + 1])
    var frames = 240
    var width = 1600, height = 900
    if let f = arguments.firstIndex(of: "--frames"), f + 1 < arguments.count { frames = Int(arguments[f + 1]) ?? frames }
    if let s = arguments.firstIndex(of: "--size"), s + 1 < arguments.count {
        let parts = arguments[s + 1].split(separator: "x").compactMap { Int($0) }
        if parts.count == 2 { width = parts[0]; height = parts[1] }
    }
    var only: Int?
    if let o = arguments.firstIndex(of: "--preset"), o + 1 < arguments.count { only = Int(arguments[o + 1]) }

    guard let device = MTLCreateSystemDefaultDevice(),
          let renderer = Renderer(device: device, analyzer: AudioAnalyzer()) else {
        print("Metal is not available")
        exit(1)
    }
    if let b = arguments.firstIndex(of: "--bpm"), b + 1 < arguments.count, let tempo = Double(arguments[b + 1]) {
        renderer.demo = DemoSynth(bpm: tempo)
    }
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var failures = 0
    for (index, preset) in renderer.presets.enumerated() where only == nil || only == index {
        let started = CFAbsoluteTimeGetCurrent()
        guard let image = renderer.snapshot(preset: index, width: width, height: height, frames: frames) else {
            print("FAILED  \(preset.name)")
            failures += 1
            continue
        }
        let ms = (CFAbsoluteTimeGetCurrent() - started) * 1000 / Double(frames)
        let url = directory.appendingPathComponent(preset.file.replacingOccurrences(of: ".metal", with: ".png"))
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        let a = renderer.analyzer
        print(String(format: "ok  %@  %.2f ms/frame  beats=%.0f bpm=%.1f bass=%.2f mid=%.2f treble=%.2f",
                     preset.name, ms, a.beatCount, a.bpm, a.bass, a.mid, a.treble))
    }
    exit(failures == 0 && !renderer.presets.isEmpty ? 0 : 1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
