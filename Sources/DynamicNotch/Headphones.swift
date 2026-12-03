import Foundation
import IOBluetooth

/// Reports the battery of Bluetooth headphones (AirPods etc.) that just connected, once macOS knows it.
/// Which device is playing is the output banner's job, so devices without a battery (speakers) stay quiet here.
final class HeadphonesMonitor: NSObject {
    private let onBattery: (_ name: String, _ battery: Int) -> Void
    private var registration: IOBluetoothUserNotification?
    /// Devices already connected at launch. IOBluetooth reports them as fresh connects seconds later,
    /// so they're ignored until they actually disconnect.
    private var connectedAtLaunch: Set<String> = []

    init(onBattery: @escaping (_ name: String, _ battery: Int) -> Void) {
        self.onBattery = onBattery
        super.init()
        for device in IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [] where device.isConnected() {
            guard let address = device.addressString else { continue }
            connectedAtLaunch.insert(address)
            device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
        }
        registration = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
    }

    @objc private func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard let address = device.addressString,
              !connectedAtLaunch.contains(address),
              Int(device.deviceClassMajor) == kBluetoothDeviceClassMajorAudio,
              let name = device.name
        else { return }
        // macOS needs a moment after connecting before it reports the earbuds' battery.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let battery = Self.battery(ofDeviceAt: address) else { return }
            DispatchQueue.main.async { self?.onBattery(name, battery) }
        }
    }

    @objc private func disconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        notification.unregister()
        if let address = device.addressString { connectedAtLaunch.remove(address) }
    }

    /// Connected Bluetooth audio devices, for the lock screen's battery readout.
    static func connectedAudioDevices() -> [(name: String, address: String)] {
        (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).compactMap { device in
            guard device.isConnected(), Int(device.deviceClassMajor) == kBluetoothDeviceClassMajorAudio,
                  let name = device.name, let address = device.addressString
            else { return nil }
            return (name, address)
        }
    }

    /// Battery via `system_profiler` (public, unlike IOBluetooth's private battery properties).
    static func battery(ofDeviceAt address: String) -> Int? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let output = Pipe()
        process.standardOutput = output
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return battery(inSystemProfilerJSON: data, address: address)
    }

    /// Lowest earbud level (the case doesn't count), or the single battery of other headphones.
    static func battery(inSystemProfilerJSON data: Data, address: String) -> Int? {
        // IOBluetooth writes "aa-bb-…", system_profiler "AA:BB:…".
        let normalized = { (raw: String) in raw.uppercased().replacingOccurrences(of: "-", with: ":") }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]]
        else { return nil }
        let devices = controllers
            .flatMap { $0["device_connected"] as? [[String: [String: Any]]] ?? [] }
            .flatMap(\.values)
        guard let device = devices.first(where: { ($0["device_address"] as? String).map(normalized) == normalized(address) })
        else { return nil }
        return ["device_batteryLevelLeft", "device_batteryLevelRight", "device_batteryLevelMain"]
            .compactMap { (device[$0] as? String).flatMap { Int($0.filter(\.isNumber)) } }
            .min()
    }
}
