import Accelerate
import Foundation
import os

/// Turns raw audio into the things the shaders react to: a log-frequency spectrum,
/// an oscilloscope waveform, a scrolling spectrogram, band energies and beats.
final class AudioAnalyzer {
    static let fftSize = 2048
    static let log2n: vDSP_Length = 11
    static let bandCount = 256
    static let waveCount = 512
    static let historyRows = 128

    var sampleRate: Double = 48000 {
        didSet { if sampleRate != oldValue { bandEdgesDirty = true } }
    }

    // MARK: Outputs (read on the render thread after `update`)
    private(set) var spectrum = [Float](repeating: 0, count: bandCount)
    private(set) var wave = [Float](repeating: 0, count: waveCount)
    private(set) var history = [UInt16](repeating: 0, count: bandCount * historyRows)
    private(set) var historyPhase: Float = 0
    private(set) var bass: Float = 0
    private(set) var mid: Float = 0
    private(set) var treble: Float = 0
    private(set) var level: Float = 0
    private(set) var beat: Float = 0
    private(set) var beatCount: Float = 0
    private(set) var beatPhase: Float = 0     // 0 on a beat, rising to 1 just before the next
    private(set) var bpm: Float = 0           // 0 until a tempo is found
    private(set) var kick: Float = 0          // low-frequency hits (decaying envelope)
    private(set) var snap: Float = 0          // high-frequency hits: snares, hats, claps
    private(set) var bassTime: Float = 0
    private(set) var midTime: Float = 0
    private(set) var trebleTime: Float = 0
    private(set) var flowTime: Float = 0
    private(set) var silentSeconds: Float = 0

    // MARK: Ring buffer (written from the audio thread)
    private let ringSize = 1 << 15
    private var ring: [Float]
    private var writePos = 0
    private let lock = OSAllocatedUnfairLock()

    // MARK: FFT state
    private let fftSetup: FFTSetup
    private var window = [Float](repeating: 0, count: fftSize)
    private var frame = [Float](repeating: 0, count: fftSize)
    private var windowed = [Float](repeating: 0, count: fftSize)
    private var real = [Float](repeating: 0, count: fftSize / 2)
    private var imag = [Float](repeating: 0, count: fftSize / 2)
    private var mags = [Float](repeating: 0, count: fftSize / 2)
    private var bandLo = [Float](repeating: 0, count: bandCount)
    private var bandHi = [Float](repeating: 0, count: bandCount)
    private var bandTilt = [Float](repeating: 0, count: bandCount)
    private var bandEdgesDirty = true
    private var rawBands = [Float](repeating: 0, count: bandCount)

    // MARK: Feature state
    private var referenceDB: Float = -30
    private var waveGain: Float = 0.05
    private var totalWritten = 0
    private var processed = 0
    private var beatTracker = BeatTracker()
    private var historyAccumulator: Float = 0

    private let minFrequency: Float = 30
    private let maxFrequency: Float = 16000

    init() {
        ring = [Float](repeating: 0, count: ringSize)
        fftSetup = vDSP_create_fftsetup(Self.log2n, FFTRadix(kFFTRadix2))!
        vDSP_hann_window(&window, vDSP_Length(Self.fftSize), Int32(vDSP_HANN_NORM))
    }

    deinit { vDSP_destroy_fftsetup(fftSetup) }

    /// Thread-safe: called from the audio IO thread.
    func push(_ samples: UnsafePointer<Float>, count: Int) {
        lock.lock()
        let mask = ringSize - 1
        ring.withUnsafeMutableBufferPointer { buffer in
            var pos = writePos
            for i in 0..<count {
                buffer[pos] = samples[i]
                pos = (pos + 1) & mask
            }
            writePos = pos
        }
        totalWritten += count
        lock.unlock()
    }

    func push(_ samples: [Float]) {
        samples.withUnsafeBufferPointer { push($0.baseAddress!, count: $0.count) }
    }

    private func updateBandEdges() {
        bandEdgesDirty = false
        let binWidth = Float(sampleRate) / Float(Self.fftSize)
        let ratio = maxFrequency / minFrequency
        for i in 0..<Self.bandCount {
            let f0 = minFrequency * pow(ratio, Float(i) / Float(Self.bandCount))
            let f1 = minFrequency * pow(ratio, Float(i + 1) / Float(Self.bandCount))
            bandLo[i] = f0 / binWidth
            bandHi[i] = f1 / binWidth
            // Music falls off toward the highs; tilt so the whole spectrum is lively.
            bandTilt[i] = 4.0 * log2(max(f0, 60) / 60)
        }
    }

    private func bandRange(_ fromHz: Float, _ toHz: Float) -> Range<Int> {
        let ratio = log(maxFrequency / minFrequency)
        let n = Float(Self.bandCount)
        let a = Int(max(0, min(n - 1, log(fromHz / minFrequency) / ratio * n)))
        let b = Int(max(1, min(n, log(toHz / minFrequency) / ratio * n)))
        return a..<max(a + 1, b)
    }

    /// Fills `frame` with the `fftSize` samples ending at an absolute sample position and
    /// `mags` with their magnitude spectrum. Returns the RMS level of the frame.
    private func transform(endingAt end: Int) -> Float {
        let n = Self.fftSize
        let mask = ringSize - 1
        lock.lock()
        let start = end - n
        for i in 0..<n { frame[i] = ring[(start + i) & mask] }
        lock.unlock()

        var rms: Float = 0
        vDSP_rmsqv(frame, 1, &rms, vDSP_Length(n))

        vDSP_vmul(frame, 1, window, 1, &windowed, 1, vDSP_Length(n))
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBufferPointer { wp in
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2))
                    }
                }
                vDSP_fft_zrip(fftSetup, &split, 1, Self.log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &mags, 1, vDSP_Length(n / 2))
            }
        }
        var scale = 1.0 / Float(n)
        vDSP_vsmul(mags, 1, &scale, &mags, 1, vDSP_Length(n / 2))
        return rms
    }

    /// Called once per rendered frame.
    func update(dt: Float) {
        if bandEdgesDirty { updateBandEdges() }
        let n = Self.fftSize

        // 1. Onset analysis at a fixed hop, independent of the frame rate, so no hit is missed.
        lock.lock()
        let written = totalWritten
        lock.unlock()
        let hop = BeatTracker.hop
        if written - processed > hop * 16 { processed = written - hop * 16 }
        if written < processed { processed = written }
        let hopsPerSecond = Float(sampleRate) / Float(hop)
        let binWidth = Float(sampleRate) / Float(n)
        var events = BeatTracker.Events()
        while processed + hop <= written {
            processed += hop
            let rms = transform(endingAt: processed)
            beatTracker.step(mags: mags, binWidth: binWidth, hopsPerSecond: hopsPerSecond, audible: rms > 1e-4, events: &events)
        }

        // 2. Spectrum of the very latest samples for display
        let rms = transform(endingAt: written)
        if rms < 1e-5 { silentSeconds += dt } else { silentSeconds = 0 }

        // 4. Log-frequency bands in dB
        let lastBin = n / 2 - 1
        var frameMax: Float = -120
        for i in 0..<Self.bandCount {
            let lo = bandLo[i], hi = bandHi[i]
            var m: Float
            if hi - lo < 1.5 {
                let center = min(Float(lastBin) - 0.001, max(1, (lo + hi) * 0.5))
                let k = Int(center)
                let f = center - Float(k)
                m = mags[k] * (1 - f) + mags[min(lastBin, k + 1)] * f
            } else {
                m = 0
                let a = max(1, Int(lo)), b = min(lastBin, Int(hi))
                if a <= b { for k in a...b { m = max(m, mags[k]) } }
            }
            let db = 20 * log10(m + 1e-7) + bandTilt[i]
            rawBands[i] = db
            frameMax = max(frameMax, db)
        }

        // 5. Automatic gain: follow the loudest band so quiet and loud music both fill the range.
        if frameMax > referenceDB {
            referenceDB += (frameMax - referenceDB) * min(1, dt * 10)
        } else {
            referenceDB -= 4 * dt
        }
        referenceDB = max(referenceDB, -52)

        let range: Float = 46
        for i in 0..<Self.bandCount {
            var v = (rawBands[i] - referenceDB + range) / range
            v = max(0, min(1, v))
            v *= v
            rawBands[i] = v
            let s = spectrum[i]
            let rate: Float = v > s ? 32 : 9
            spectrum[i] = s + (v - s) * min(1, dt * rate)
        }

        // 6. Band energies
        func energy(_ r: Range<Int>) -> Float {
            var sum: Float = 0
            var peak: Float = 0
            for i in r { sum += rawBands[i]; peak = max(peak, rawBands[i]) }
            return min(1, 0.6 * sum / Float(r.count) + 0.4 * peak)
        }
        let bassRaw = energy(bandRange(35, 150))
        let midRaw = energy(bandRange(150, 2000))
        let trebleRaw = energy(bandRange(2000, 12000))
        let levelRaw = (bassRaw + midRaw + trebleRaw) / 3

        func follow(_ current: Float, _ target: Float, attack: Float, release: Float) -> Float {
            current + (target - current) * min(1, dt * (target > current ? attack : release))
        }
        bass = follow(bass, bassRaw, attack: 40, release: 6)
        mid = follow(mid, midRaw, attack: 30, release: 6)
        treble = follow(treble, trebleRaw, attack: 30, release: 7)
        level = follow(level, levelRaw, attack: 12, release: 3)

        // 7. Beats, tempo and hits from the tracker
        if events.beat {
            beat = 1
            beatCount += Float(events.beatCount)
        } else {
            beat *= exp(-dt * 5.5)
        }
        kick = max(kick * exp(-dt * 7), events.kick)
        snap = max(snap * exp(-dt * 9), events.snap)
        bpm = beatTracker.bpm(hopsPerSecond: hopsPerSecond)
        beatPhase = beatTracker.phase(at: Double(written) / Double(hop))

        // 8. Music-driven clocks: motion speeds up with the music instead of jumping.
        bassTime += dt * (0.15 + 1.7 * bass)
        midTime += dt * (0.15 + 1.7 * mid)
        trebleTime += dt * (0.15 + 1.7 * treble)
        flowTime += dt * (0.25 + 1.5 * level)

        // 9. Oscilloscope waveform, triggered on a rising zero crossing so it stands still.
        var trigger = 1
        for i in 1..<(n / 2) where frame[i - 1] < 0 && frame[i] >= 0 {
            trigger = i
            break
        }
        var peak: Float = 0
        vDSP_maxmgv(frame, 1, &peak, vDSP_Length(n))
        if peak > waveGain { waveGain = peak } else { waveGain = max(0.01, waveGain - waveGain * dt * 0.5) }
        let gain = 1 / max(waveGain, 0.01)
        for i in 0..<Self.waveCount {
            let k = trigger + i * 2
            wave[i] = max(-1, min(1, (frame[k] + frame[min(n - 1, k + 1)]) * 0.5 * gain))
        }

        // 10. Scrolling spectrogram at a fixed 60 rows per second
        historyAccumulator += dt * 60
        var rowsToPush = Int(historyAccumulator)
        historyAccumulator -= Float(rowsToPush)
        rowsToPush = min(rowsToPush, 4)
        let rowBytes = Self.bandCount * MemoryLayout<UInt16>.size
        for _ in 0..<rowsToPush {
            history.withUnsafeMutableBytes { raw in
                let base = raw.baseAddress!
                memmove(base + rowBytes, base, rowBytes * (Self.historyRows - 1))
            }
            for i in 0..<Self.bandCount { history[i] = UInt16(max(0, min(1, spectrum[i])) * 65535) }
        }
        historyPhase = historyAccumulator
    }
}

/// Finds onsets in the audio, estimates the tempo from them and keeps a steady beat that is
/// predicted from the tempo and corrected by the onsets it hears.
struct BeatTracker {
    static let hop = 512

    struct Events {
        var beat = false
        var beatCount = 0
        var kick: Float = 0
        var snap: Float = 0
    }

    /// Picks peaks out of an onset-strength signal using a threshold that adapts to the music.
    private struct PeakPicker {
        var recent = [Float](repeating: 0, count: 96)
        var index = 0
        var sum: Float = 0
        var longPeak: Float = 1e-3
        var previous1: Float = 0
        var previous2: Float = 0
        var sinceLast = 1000
        let minGap: Int
        let sensitivity: Float

        /// Returns the strength (0...1.5) if the previous hop was an onset, otherwise 0.
        mutating func push(_ value: Float, peakDecay: Float) -> Float {
            let mean = sum / Float(recent.count)
            var strength: Float = 0
            sinceLast += 1
            if previous1 > previous2, previous1 >= value,
               previous1 > mean * sensitivity + 0.1 * longPeak, previous1 > 0.02, sinceLast > minGap {
                strength = min(1.5, previous1 / max(longPeak, 1e-4))
                sinceLast = 0
            }
            longPeak = max(longPeak * peakDecay, value)
            sum += value - recent[index]
            recent[index] = value
            index = (index + 1) % recent.count
            previous2 = previous1
            previous1 = value
            return strength
        }
    }

    private var previousLog = [Float](repeating: 0, count: AudioAnalyzer.fftSize / 2)
    private var beatPicker = PeakPicker(minGap: 10, sensitivity: 1.6)
    private var kickPicker = PeakPicker(minGap: 8, sensitivity: 1.7)
    private var snapPicker = PeakPicker(minGap: 6, sensitivity: 1.8)

    private static let odfLength = 768
    private var odf = [Float](repeating: 0, count: odfLength)
    private var odfIndex = 0
    private var hopCounter = 0

    private var period: Double = 0          // hops per beat, 0 = unknown
    private var confidence: Float = 0
    private var pendingPeriod: Double = 0
    private var pendingCount = 0
    private var lastBeat: Double = -1000
    private var unmatched = 0
    private var predicted = false
    private var lastInterval: Double = 0

    private var locked: Bool { period > 0 && confidence > 0.1 }

    func bpm(hopsPerSecond: Float) -> Float {
        locked ? hopsPerSecond * 60 / Float(period) : 0
    }

    func phase(at hopTime: Double) -> Float {
        let length = locked ? period : lastInterval
        guard length > 0 else { return 0 }
        return Float(max(0, min(1, (hopTime - lastBeat) / length)))
    }

    mutating func step(mags: [Float], binWidth: Float, hopsPerSecond: Float, audible: Bool, events: inout Events) {
        hopCounter += 1

        // Spectral flux on a compressed magnitude scale, split into three regions.
        func flux(_ fromHz: Float, _ toHz: Float) -> Float {
            let a = max(1, Int(fromHz / binWidth))
            let b = min(mags.count - 1, max(a, Int(toHz / binWidth)))
            var total: Float = 0
            for k in a...b {
                let value = log(1 + 1500 * mags[k])
                total += max(0, value - previousLog[k])
                previousLog[k] = value
            }
            return total / Float(b - a + 1)
        }
        let low = flux(30, 190)
        let mid = flux(190, 2500)
        let high = flux(2500, 11000)
        let combined = low + 0.4 * mid + 0.15 * high

        odf[odfIndex] = combined
        odfIndex = (odfIndex + 1) % Self.odfLength

        let decay = exp(-1 / (hopsPerSecond * 4))
        let onset = beatPicker.push(combined, peakDecay: decay)
        events.kick = max(events.kick, min(1, kickPicker.push(low, peakDecay: decay)))
        events.snap = max(events.snap, min(1, snapPicker.push(high, peakDecay: decay)))

        if hopCounter % 48 == 0 { estimateTempo(hopsPerSecond: hopsPerSecond) }

        func emit() {
            events.beat = true
            events.beatCount += 1
        }

        if onset > 0 {
            let time = Double(hopCounter - 1)
            let since = time - lastBeat
            if locked {
                if since >= 0.8 * period || unmatched >= 3 {
                    // On (or just ahead of) the expected beat, or we lost the phase: take it.
                    if since > 0 { lastInterval = min(since, period * 2) }
                    emit()
                    lastBeat = time
                    unmatched = 0
                    predicted = false
                } else if predicted, abs(since) < 0.22 * period {
                    // The beat we predicted was confirmed; nudge the phase toward what we heard.
                    lastBeat += since * 0.5
                    unmatched = 0
                    predicted = false
                }
            } else if since > Double(hopsPerSecond) * 0.27 {
                lastInterval = min(since, Double(hopsPerSecond) * 1.5)
                emit()
                lastBeat = time
            }
        }

        // No onset yet at the expected time: keep the pulse going for a few beats on tempo alone.
        if locked, audible, unmatched < 4, Double(hopCounter) - lastBeat >= period {
            emit()
            lastBeat += period
            if Double(hopCounter) - lastBeat >= period { lastBeat = Double(hopCounter) }
            unmatched += 1
            predicted = true
        }
    }

    private mutating func estimateTempo(hopsPerSecond: Float) {
        let n = Self.odfLength
        var x = [Float](repeating: 0, count: n)
        for i in 0..<n { x[i] = odf[(odfIndex + i) % n] }
        var mean: Float = 0
        vDSP_meanv(x, 1, &mean, vDSP_Length(n))
        mean = -mean
        vDSP_vsadd(x, 1, &mean, &x, 1, vDSP_Length(n))

        var energy: Float = 0
        vDSP_dotpr(x, 1, x, 1, &energy, vDSP_Length(n))
        energy /= Float(n)
        guard energy > 1e-6 else {
            confidence = 0
            return
        }

        let minLag = max(8, Int(hopsPerSecond * 60 / 190))
        let maxLag = Int(hopsPerSecond * 60 / 68)
        let top = min(n / 2, maxLag * 3 + 2)
        var ac = [Float](repeating: 0, count: top + 1)
        x.withUnsafeBufferPointer { p in
            for lag in 1...top {
                var value: Float = 0
                vDSP_dotpr(p.baseAddress!, 1, p.baseAddress! + lag, 1, &value, vDSP_Length(n - lag))
                ac[lag] = value / Float(n - lag)
            }
        }

        var bestLag = 0
        var bestScore: Float = 0
        for lag in minLag...maxLag {
            var score = ac[lag]
            if lag * 2 <= top { score += 0.5 * ac[lag * 2] }
            if lag * 3 <= top { score += 0.25 * ac[lag * 3] }
            let octaves = log2(hopsPerSecond * 60 / Float(lag) / 122)
            score *= exp(-0.5 * (octaves / 0.75) * (octaves / 0.75))
            if score > bestScore {
                bestScore = score
                bestLag = lag
            }
        }
        guard bestLag > 0 else {
            confidence *= 0.7
            return
        }

        // Refine to a fraction of a hop.
        var lag = Double(bestLag)
        if bestLag > 1, bestLag < top {
            let a = ac[bestLag - 1], b = ac[bestLag], c = ac[bestLag + 1]
            let denominator = a - 2 * b + c
            if abs(denominator) > 1e-9 { lag += Double(0.5 * (a - c) / denominator) }
        }
        let newConfidence = max(0, ac[bestLag] / energy)

        if period == 0 {
            period = lag
            confidence = newConfidence
        } else if abs(lag - period) / period < 0.06 {
            period += (lag - period) * 0.35
            confidence += (newConfidence - confidence) * 0.5
            pendingCount = 0
        } else {
            // A different tempo has to show up a few times in a row before we switch to it.
            if pendingPeriod > 0, abs(lag - pendingPeriod) / pendingPeriod < 0.06 {
                pendingCount += 1
            } else {
                pendingPeriod = lag
                pendingCount = 1
            }
            confidence *= 0.85
            if pendingCount >= 3 {
                period = pendingPeriod
                confidence = newConfidence
                pendingCount = 0
            }
        }
    }
}

/// A small built-in groove so the visuals can be previewed (and tested) without any music playing.
final class DemoSynth {
    let sampleRate: Double = 48000
    private var sampleIndex = 0
    private var remainder: Double = 0
    private var rng: UInt32 = 0x1234_5678
    private var previousNoise: Float = 0
    private let tempo: Double

    init(bpm: Double = 124) { tempo = bpm }

    private func noise() -> Float {
        rng = rng &* 1_664_525 &+ 1_013_904_223
        return Float(rng >> 8) / Float(1 << 23) - 1
    }

    func generate(seconds: Double) -> [Float] {
        let exact = seconds * sampleRate + remainder
        let count = Int(exact)
        remainder = exact - Double(count)
        var out = [Float](repeating: 0, count: count)
        let beatLength = 60.0 / tempo
        let arpNotes: [Double] = [440, 523.25, 587.33, 659.25, 783.99, 880]
        let bassNotes: [Double] = [55, 55, 65.41, 49]
        for i in 0..<count {
            let t = Double(sampleIndex) / sampleRate
            sampleIndex += 1
            let beatIndex = Int(t / beatLength)
            let bt = t - Double(beatIndex) * beatLength
            let breakdown = (beatIndex % 32) >= 28

            var s = 0.0
            if !breakdown {
                let phase = 45 * bt + (110.0 / 28.0) * (1 - exp(-28 * bt))
                s += sin(2 * .pi * phase) * exp(-bt * 6) * 0.9
            }
            let bassFreq = bassNotes[(beatIndex / 4) % bassNotes.count]
            let offT = (t + beatLength / 2).truncatingRemainder(dividingBy: beatLength)
            s += (sin(2 * .pi * bassFreq * t) + 0.4 * sin(4 * .pi * bassFreq * t)) * exp(-offT * 5) * 0.45

            let sixteenth = beatLength / 4
            let stepIndex = Int(t / sixteenth)
            let st = t - Double(stepIndex) * sixteenth
            let white = noise()
            let hat = Double(white - previousNoise)
            previousNoise = white
            s += hat * exp(-st * 70) * (stepIndex % 4 == 2 ? 0.22 : 0.07)
            if beatIndex % 2 == 1, !breakdown {
                s += Double(white) * exp(-bt * 18) * 0.3 + sin(2 * .pi * 190 * bt) * exp(-bt * 22) * 0.3
            }

            let note = arpNotes[(stepIndex * 5 + (stepIndex / 16) * 2) % arpNotes.count] * (breakdown ? 2 : 1)
            s += sin(2 * .pi * note * t) * exp(-st * 9) * 0.16

            let pad = sin(2 * .pi * 220 * t) + sin(2 * .pi * 261.63 * t) + sin(2 * .pi * 329.63 * t)
            s += pad * 0.04 * (0.6 + 0.4 * sin(0.3 * t))

            out[i] = Float(s * 0.6)
        }
        return out
    }
}
