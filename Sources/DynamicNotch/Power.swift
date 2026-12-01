import Foundation
import IOKit.ps

/// Calls `onPlug(batteryPercent)` when the Mac switches from battery to AC power.
final class PowerMonitor {
    private let onPlug: (Int) -> Void
    private var onAC: Bool

    init(onPlug: @escaping (Int) -> Void) {
        self.onPlug = onPlug
        onAC = Self.read().onAC
        let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue().changed()
        }, Unmanaged.passUnretained(self).toOpaque()).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func changed() {
        let now = Self.read()
        if now.onAC && !onAC { onPlug(now.percent) }
        onAC = now.onAC
    }

    private static func read() -> (onAC: Bool, percent: Int) {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let onAC = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPSACPowerValue
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        let battery = sources.first.flatMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
        return (onAC, battery?[kIOPSCurrentCapacityKey] as? Int ?? 0)
    }
}
