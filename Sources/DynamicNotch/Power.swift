import Foundation
import IOKit.ps

/// Reports power changes as live activities: plugging in, unplugging, and the battery dropping past 20% / 10%.
@Observable final class PowerMonitor {
    struct State: Equatable {
        var onAC: Bool
        var percent: Int
    }

    @ObservationIgnored private let onActivity: (LiveActivity) -> Void
    /// Live charge and power source, for the lock screen.
    private(set) var state: State

    init(onActivity: @escaping (LiveActivity) -> Void) {
        self.onActivity = onActivity
        state = Self.read()
        let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue().changed()
        }, Unmanaged.passUnretained(self).toOpaque()).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    /// The live activity a power change deserves, if any.
    static func activity(from old: State, to new: State) -> LiveActivity? {
        if new.onAC != old.onAC { return new.onAC ? .charging(percent: new.percent) : .unplugged(percent: new.percent) }
        let crossedLowMark = [20, 10].contains { new.percent <= $0 && old.percent > $0 }
        return !new.onAC && crossedLowMark ? .lowBattery(percent: new.percent) : nil
    }

    private func changed() {
        let now = Self.read()
        if let activity = Self.activity(from: state, to: now) { onActivity(activity) }
        state = now
    }

    private static func read() -> State {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let onAC = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPSACPowerValue
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        let battery = sources.first.flatMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
        return State(onAC: onAC, percent: battery?[kIOPSCurrentCapacityKey] as? Int ?? 0)
    }
}
