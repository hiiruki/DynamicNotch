import CoreAudio
import Foundation

/// Reports the default audio output changing (AirPods, Mac speakers, a display, AirPlay…).
/// Core Audio calls back as soon as it switches; no permission needed.
final class AudioOutputMonitor {
    struct Device: Equatable {
        let name: String
        let transport: UInt32
    }

    private let onChange: (Device) -> Void
    private var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private var listener: AudioObjectPropertyListenerBlock?
    private var current = defaultOutputDevice()

    init(onChange: @escaping (Device) -> Void) {
        self.onChange = onChange
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.changed() }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        self.listener = listener
    }

    deinit {
        if let listener {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        }
    }

    private func changed() {
        let device = defaultOutputDevice()
        // Core Audio can report one switch several times.
        guard device != current, let name = audioStringProperty(device, kAudioObjectPropertyName) else { return }
        current = device
        onChange(Device(name: name, transport: audioProperty(device, kAudioDevicePropertyTransportType, as: UInt32(0)) ?? 0))
    }
}

/// Where apps' audio goes right now (unlike the "system output" used for alert sounds).
func defaultOutputDevice() -> AudioObjectID {
    let system = AudioObjectID(kAudioObjectSystemObject)
    return audioProperty(system, kAudioHardwarePropertyDefaultOutputDevice, as: AudioObjectID(kAudioObjectUnknown))
        ?? AudioObjectID(kAudioObjectUnknown)
}

/// SF Symbol for an audio device: AirPods models by name, otherwise by how it's connected.
func audioDeviceSymbol(name: String, transport: UInt32 = kAudioDeviceTransportTypeBluetooth) -> String {
    if name.localizedCaseInsensitiveContains("AirPods Max") { return "airpodsmax" }
    if name.localizedCaseInsensitiveContains("AirPods Pro") { return "airpodspro" }
    if name.localizedCaseInsensitiveContains("AirPods") { return "airpods" }
    switch transport {
    case kAudioDeviceTransportTypeBuiltIn:
        return name.localizedCaseInsensitiveContains("headphone") ? "headphones" : "laptopcomputer"
    case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
    case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
    case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
    case kAudioDeviceTransportTypeUSB: return "hifispeaker"
    default: return "speaker.wave.2.fill"
    }
}

func audioProperty<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, as initial: T) -> T? {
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

/// String properties (names, UIDs) come back as a +1 CFString.
func audioStringProperty(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    audioProperty(object, selector, as: Unmanaged<CFString>?.none)??.takeRetainedValue() as String?
}
