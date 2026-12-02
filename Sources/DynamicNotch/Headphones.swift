import Foundation
import IOBluetooth

/// Reports Bluetooth headphones (AirPods etc.) connecting, then again with their battery once macOS knows it.
final class HeadphonesMonitor: NSObject {
    private let onConnect: (_ name: String, _ battery: Int?) -> Void
    private var registration: IOBluetoothUserNotification?
    private let startedAt = Date()

    init(onConnect: @escaping (_ name: String, _ battery: Int?) -> Void) {
        self.onConnect = onConnect
        super.init()
        registration = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
    }

    @objc private func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        // shortcut: registering also reports devices already connected at launch; a 2 s grace period skips those.
        guard Date().timeIntervalSince(startedAt) > 2,
              Int(device.deviceClassMajor) == kBluetoothDeviceClassMajorAudio,
              let name = device.name,
              let address = device.addressString
        else { return }
        onConnect(name, nil)
        // macOS needs a moment after connecting before it reports the earbuds' battery.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let battery = Self.battery(ofDeviceAt: address) else { return }
            DispatchQueue.main.async { self?.onConnect(name, battery) }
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
