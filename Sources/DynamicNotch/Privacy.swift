import CoreAudio
import CoreMediaIO
import Foundation

/// Whether any app uses the camera or the microphone, for the iPhone-style green and orange dot beside the notch.
/// Only property listeners: nothing runs until macOS reports a change.
final class PrivacyMonitor {
    private let onChange: (PrivacyIndicator?) -> Void
    private var microphone = AudioObjectID(kAudioObjectUnknown)
    private var cameras: [CMIOObjectID] = []
    private var current: PrivacyIndicator?
    // Kept to remove them again: a listener is identified by its block.
    private lazy var microphoneRunning: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.report() }
    private lazy var cameraRunning: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in self?.report() }

    init(onChange: @escaping (PrivacyIndicator?) -> Void) {
        self.onChange = onChange
        var defaultInput = Self.audioAddress(kAudioHardwarePropertyDefaultInputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultInput, .main) { [weak self] _, _ in
            self?.followMicrophone()
        }
        var devices = Self.cameraAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &devices, .main) { [weak self] _, _ in
            self?.followCameras()
        }
        followMicrophone()
        followCameras()
    }

    /// Watches the default input device, moving the listener when the default changes (AirPods connecting, say).
    private func followMicrophone() {
        var running = Self.audioAddress(kAudioDevicePropertyDeviceIsRunningSomewhere)
        if microphone != kAudioObjectUnknown { AudioObjectRemovePropertyListenerBlock(microphone, &running, .main, microphoneRunning) }
        microphone = audioProperty(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, as: microphone)
            ?? AudioObjectID(kAudioObjectUnknown)
        if microphone != kAudioObjectUnknown { AudioObjectAddPropertyListenerBlock(microphone, &running, .main, microphoneRunning) }
        report()
    }

    /// Watches every camera, built-in or not (Continuity Camera, USB, virtual), as they come and go.
    private func followCameras() {
        var running = Self.cameraAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
        for camera in cameras { CMIOObjectRemovePropertyListenerBlock(camera, &running, .main, cameraRunning) }
        var devices = Self.cameraAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        var size: UInt32 = 0
        CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &devices, 0, nil, &size)
        var found = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &devices, 0, nil, size, &used, &found)
        cameras = found
        for camera in cameras { CMIOObjectAddPropertyListenerBlock(camera, &running, .main, cameraRunning) }
        report()
    }

    /// The camera wins over the microphone, as on the iPhone (a video call uses both).
    private func report() {
        let indicator: PrivacyIndicator? = cameras.contains(where: Self.isRunning) ? .camera
            : audioProperty(microphone, kAudioDevicePropertyDeviceIsRunningSomewhere, as: UInt32(0)) == 1 ? .microphone : nil
        guard indicator != current else { return }
        current = indicator
        onChange(indicator)
    }

    private static func isRunning(_ camera: CMIOObjectID) -> Bool {
        var address = cameraAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
        var running: UInt32 = 0, used: UInt32 = 0
        return CMIOObjectGetPropertyData(camera, &address, 0, nil, 4, &used, &running) == noErr && running != 0
    }

    private static func audioAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func cameraAddress(_ selector: CMIOObjectPropertySelector) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: selector,
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
    }
}
