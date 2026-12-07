import Accelerate
import CoreAudio
import os

/// Live 5-band spectrum of what the Mac is playing, captured with a Core Audio process tap (macOS 14.2+).
/// shortcut: taps all system audio, so other sounds move the bars too; tap only the player's process if that bothers anyone.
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

    // DSP state: only touched on `queue` (start() hands `bins` over through it).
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

    /// Music is playing and the display is awake; set by MediaController.
    private var allowed = false
    /// Bars on screen that show the real levels (the open player, the lock screen, or the compact island with
    /// Live Sound Bars on). The tap, its aggregate device and macOS's recording indicator only run while one is up.
    private var viewers = 0
    /// Closing the player stops the tap only after a moment, so hovering in and out of the notch keeps one tap
    /// instead of rebuilding it (and flashing the recording indicator) each time.
    private var pendingStop: DispatchWorkItem?

    func setAllowed(_ allowed: Bool) {
        self.allowed = allowed
        update()
    }

    func addViewer() {
        viewers += 1
        update()
    }

    func removeViewer() {
        viewers -= 1
        update()
    }

    enum TapAction: Equatable { case start, stay, stopNow, stopLater }

    /// What the tap should do now. It runs while music plays, the display is awake and a live view is up; it stops at
    /// once when the music or the display stops, and a moment after the last view closes.
    static func tapAction(allowed: Bool, viewers: Int, running: Bool) -> TapAction {
        if allowed && viewers > 0 { return running ? .stay : .start }
        guard running else { return .stay }
        return allowed ? .stopLater : .stopNow
    }

    private func update() {
        pendingStop?.cancel()
        pendingStop = nil
        switch Self.tapAction(allowed: allowed, viewers: viewers, running: procID != nil) {
        case .start: start()
        case .stopNow: stop()
        case .stopLater:
            let stop = DispatchWorkItem { [weak self] in self?.stop() }
            pendingStop = stop
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: stop)
        case .stay: break
        }
    }

    /// The tap's aggregate device is tied to the output it started on, so rebuild it on the new one.
    func outputChanged() {
        guard procID != nil else { return }
        stop()
        start()
    }

    private func start() {
        let tap = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        tap.isPrivate = true
        tap.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(tap, &tapID) == noErr,
              let outputUID = audioStringProperty(defaultOutputDevice(), kAudioDevicePropertyDeviceUID),
              let format = audioProperty(tapID, kAudioTapPropertyFormat, as: AudioStreamBasicDescription())
        else { NSLog("DynamicNotch: audio tap unavailable (permission?)"); return stop() }

        let rate = Float(format.mSampleRate > 0 ? format.mSampleRate : 48000)
        let bins = zip(Self.edges, Self.edges.dropFirst()).map { low, high in
            max(1, Int(low / rate * Float(Self.n)))..<min(Self.n / 2, Int(high / rate * Float(Self.n)))
        }
        queue.sync { self.bins = bins } // after an output switch, the old device's last IOProc may still be reading them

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
}
