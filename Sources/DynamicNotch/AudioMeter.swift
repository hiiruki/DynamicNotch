import Accelerate
import CoreAudio
import os

/// Live 5-band spectrum of what the Mac is playing, captured with a Core Audio process tap (macOS 14.2+).
/// shortcut: taps all system audio, so other sounds move the bars too; tap only the player's process if that bothers anyone.
/// shortcut: the tap is bound to the output device at start; switching outputs mid-song needs a pause/play to rebind.
final class AudioMeter {
    static let bands = 5
    private static let n = 1024 // FFT size: ~47 updates/s at 48 kHz
    private static let edges: [Float] = [60, 150, 400, 1000, 2500, 8000] // band edges, Hz

    private let lock = OSAllocatedUnfairLock(initialState: [Float](repeating: 0, count: bands))
    /// 0...1 per band; safe to read from any thread.
    var levels: [Float] { lock.withLock { $0 } }

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "DynamicNotch.audio", qos: .userInteractive)

    // DSP state: written in start() before the IOProc runs, then only touched on `queue`.
    private var bins: [Range<Int>] = []
    private let dft: vDSP.DiscreteFourierTransform<Float>
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
    private let zeros = [Float](repeating: 0, count: n)
    private var samples = [Float](repeating: 0, count: n)
    private var windowed = [Float](repeating: 0, count: n)
    private var real = [Float](repeating: 0, count: n)
    private var imag = [Float](repeating: 0, count: n)
    private var fill = 0
    private var means = [Float](repeating: 0, count: bands)
    private var shown = [Float](repeating: 0, count: bands)

    init() {
        do {
            dft = try vDSP.DiscreteFourierTransform(
                previous: nil, count: Self.n, direction: .forward, transformType: .complexComplex, ofType: Float.self
            )
        } catch {
            preconditionFailure("\(Self.n)-point DFT is unsupported: \(error)")
        }
    }

    /// Runs the tap only while something plays (macOS shows its recording indicator while it runs).
    func setActive(_ active: Bool) {
        guard active != (procID != nil) else { return }
        if active { start() } else { stop() }
    }

    private func start() {
        let tap = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        tap.isPrivate = true
        tap.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(tap, &tapID) == noErr,
              let output = Self.property(
                  AudioObjectID(kAudioObjectSystemObject),
                  kAudioHardwarePropertyDefaultSystemOutputDevice,
                  as: AudioObjectID(kAudioObjectUnknown)
              ),
              let outputUID = Self.property(output, kAudioDevicePropertyDeviceUID, as: Unmanaged<CFString>?.none)??
                  .takeRetainedValue() as String?,
              let format = Self.property(tapID, kAudioTapPropertyFormat, as: AudioStreamBasicDescription())
        else { NSLog("DynamicNotch: audio tap unavailable (permission?)"); return stop() }

        let rate = Float(format.mSampleRate > 0 ? format.mSampleRate : 48000)
        bins = zip(Self.edges, Self.edges.dropFirst()).map { low, high in
            max(1, Int(low / rate * Float(Self.n)))..<min(Self.n / 2, Int(high / rate * Float(Self.n)))
        }

        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Dynamic Notch Meter",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: tap.uuid.uuidString]]
        ]
        let ioBlock: AudioDeviceIOBlock = { [weak self] _, input, _, _, _ in self?.process(input) }
        guard AudioHardwareCreateAggregateDevice(description as CFDictionary, &deviceID) == noErr,
              AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, queue, ioBlock) == noErr,
              AudioDeviceStart(deviceID, procID) == noErr
        else { NSLog("DynamicNotch: audio meter failed to start"); return stop() }
    }

    private func stop() {
        if let procID {
            AudioDeviceStop(deviceID, procID)
            AudioDeviceDestroyIOProcID(deviceID, procID)
        }
        procID = nil
        AudioHardwareDestroyAggregateDevice(deviceID)
        AudioHardwareDestroyProcessTap(tapID)
        deviceID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
        // Queued after any in-flight IOProc so the bars settle flat.
        queue.async { [weak self] in
            guard let self else { return }
            let flat = [Float](repeating: 0, count: Self.bands)
            shown = flat
            lock.withLock { $0 = flat }
        }
    }

    private func process(_ list: UnsafePointer<AudioBufferList>) {
        let buffer = list.pointee.mBuffers // first buffer; channel 0 is enough for a meter
        guard let data = buffer.mData else { return }
        let channels = Int(max(buffer.mNumberChannels, 1))
        let input = data.assumingMemoryBound(to: Float.self)
        for frame in 0..<(Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels) {
            samples[fill] = input[frame * channels]
            fill += 1
            if fill == Self.n { fill = 0; analyze() }
        }
    }

    private func analyze() {
        vDSP.multiply(samples, window, result: &windowed)
        dft.transform(inputReal: windowed, inputImaginary: zeros, outputReal: &real, outputImaginary: &imag)
        for (band, range) in bins.enumerated() {
            var power: Float = 0
            for k in range { power += real[k] * real[k] + imag[k] * imag[k] }
            let decibels = 10 * log10(power / Float(range.count) + 1e-12)
            // Per-band auto gain: bars show how far this frame is above/below the band's ~0.5 s average,
            // so beats and transients move them regardless of volume. Near-silence stays flat.
            means[band] += (decibels - means[band]) * 0.05
            let level = decibels < -50 ? 0 : min(max(0.45 + (decibels - means[band]) / 12, 0), 1)
            shown[band] = max(level, shown[band] - 0.08) // instant attack, quick fall
        }
        let levels = shown
        lock.withLock { $0 = levels }
    }

    private static func property<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, as initial: T) -> T? {
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        let status = withUnsafeMutableBytes(of: &value) { bytes in
            guard let pointer = bytes.baseAddress else { return OSStatus(kAudioHardwareBadPropertySizeError) }
            return AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer)
        }
        return status == noErr ? value : nil
    }
}
