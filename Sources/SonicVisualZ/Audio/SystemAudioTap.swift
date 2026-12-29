import AudioToolbox
import CoreAudio
import Foundation

/// Captures whatever the Mac is playing (Music, Spotify, a browser, ...) using a
/// Core Audio process tap, and feeds a mono mix into the analyzer.
/// Requires the "System Audio Recording" permission (NSAudioCaptureUsageDescription).
final class SystemAudioTap {
    private let analyzer: AudioAnalyzer
    private let queue = DispatchQueue(label: "sonicvisualz.audio.tap", qos: .userInteractive)
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var listenerInstalled = false
    private let control = DispatchQueue(label: "sonicvisualz.audio.control", qos: .userInitiated)
    private var isStarting = false
    private let scratchCapacity = 16384
    private let scratch: UnsafeMutablePointer<Float>

    private(set) var isRunning = false
    private(set) var lastError: String?

    init(analyzer: AudioAnalyzer) {
        self.analyzer = analyzer
        scratch = .allocate(capacity: scratchCapacity)
        scratch.initialize(repeating: 0, count: scratchCapacity)
    }

    deinit {
        stopNow()
        scratch.deallocate()
    }

    /// Starting can block while macOS shows the permission prompt, so it never runs on the main thread.
    func start() {
        guard !isStarting else { return }
        isStarting = true
        control.async { [weak self] in
            guard let self else { return }
            self.startNow()
            self.isStarting = false
        }
    }

    func stop() {
        control.async { [weak self] in self?.stopNow() }
    }

    @discardableResult
    private func startNow() -> Bool {
        stopNow()
        installDeviceListener()

        guard let outputUID = Self.defaultOutputDeviceUID() else {
            lastError = "No audio output device found"
            return false
        }

        // A stereo mix of every process on the system, left audible for the user.
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.name = "SonicVisualZ"
        description.isPrivate = true
        description.muteBehavior = .unmuted

        var newTap = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateProcessTap(description, &newTap)
        guard status == noErr else {
            lastError = "Could not create audio tap (\(status))"
            return false
        }
        tapID = newTap

        // Read the tap's stream format so the analyzer knows the sample rate.
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        if AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format) == noErr, format.mSampleRate > 0 {
            analyzer.sampleRate = format.mSampleRate
            if format.mFormatFlags & kAudioFormatFlagIsFloat == 0 {
                lastError = "Unsupported tap sample format"
                stopNow()
                return false
            }
        }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "SonicVisualZ Tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: description.uuid.uuidString,
            ]],
        ]
        var newAggregate = AudioObjectID(kAudioObjectUnknown)
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &newAggregate)
        guard status == noErr else {
            lastError = "Could not create aggregate device (\(status))"
            stopNow()
            return false
        }
        aggregateID = newAggregate

        let analyzer = self.analyzer
        let scratch = self.scratch
        let capacity = scratchCapacity
        status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { _, inInputData, _, _, _ in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
            guard buffers.count > 0 else { return }
            var frames = 0
            if buffers.count == 1 {
                // Interleaved
                let buffer = buffers[0]
                let channels = max(1, Int(buffer.mNumberChannels))
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { return }
                frames = min(capacity, Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels))
                let gain = 1 / Float(channels)
                for i in 0..<frames {
                    var sum: Float = 0
                    for ch in 0..<channels { sum += data[i * channels + ch] }
                    scratch[i] = sum * gain
                }
            } else {
                // One buffer per channel
                frames = min(capacity, Int(buffers[0].mDataByteSize) / MemoryLayout<Float>.size)
                for i in 0..<frames { scratch[i] = 0 }
                var used: Float = 0
                for buffer in buffers {
                    guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                    let n = min(frames, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
                    for i in 0..<n { scratch[i] += data[i] }
                    used += 1
                }
                if used > 1 {
                    let gain = 1 / used
                    for i in 0..<frames { scratch[i] *= gain }
                }
            }
            if frames > 0 { analyzer.push(scratch, count: frames) }
        }
        guard status == noErr, procID != nil else {
            lastError = "Could not create audio IO proc (\(status))"
            stopNow()
            return false
        }

        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else {
            lastError = "Could not start audio capture (\(status))"
            stopNow()
            return false
        }

        lastError = nil
        isRunning = true
        return true
    }

    private func stopNow() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        isRunning = false
    }

    /// Follow the user when they switch output device (speakers -> AirPods, ...).
    private func installDeviceListener() {
        guard !listenerInstalled else { return }
        listenerInstalled = true
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, control) { [weak self] _, _ in
            guard let self, self.isRunning else { return }
            self.startNow()
        }
    }

    private static func defaultOutputDeviceUID() -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }

        address.mSelector = kAudioDevicePropertyDeviceUID
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }
}
