import Foundation
import IOKit.ps

/// Reports power changes as live activities: plugging in, unplugging, and the battery dropping past 20% / 10%.
@Observable final class PowerMonitor {
    struct State: Equatable {
        var onAC: Bool
        var percent: Int
        /// macOS's estimate while charging; it usually needs a little while after plugging in to have one.
        var minutesToFull: Int?
    }

    @ObservationIgnored private let onActivity: (LiveActivity) -> Void
    /// Live charge and power source, for the lock screen.
    private(set) var state: State
    /// When the charger went in without an estimate yet; the estimate is shown when it arrives, within two minutes.
    @ObservationIgnored private var awaitingEstimateSince: Date?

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
    static func activity(from old: State, to new: State, awaitingEstimate: Bool = false) -> LiveActivity? {
        if new.onAC != old.onAC {
            return new.onAC ? .charging(percent: new.percent, minutesToFull: new.minutesToFull) : .unplugged(percent: new.percent)
        }
        if awaitingEstimate, new.onAC, old.minutesToFull == nil, let minutes = new.minutesToFull {
            return .charging(percent: new.percent, minutesToFull: minutes)
        }
        let crossedLowMark = [20, 10].contains { new.percent <= $0 && old.percent > $0 }
        return !new.onAC && crossedLowMark ? .lowBattery(percent: new.percent) : nil
    }

    private func changed() {
        let now = Self.read()
        let awaiting = awaitingEstimateSince.map { Date().timeIntervalSince($0) < 120 } ?? false
        if let activity = Self.activity(from: state, to: now, awaitingEstimate: awaiting) { onActivity(activity) }
        if now.onAC != state.onAC || now.minutesToFull != nil {
            awaitingEstimateSince = now.onAC && now.minutesToFull == nil ? Date() : nil
        }
        state = now
    }

    private static func read() -> State {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let onAC = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPSACPowerValue
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        let battery = sources.first.flatMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
        let minutes = battery?[kIOPSTimeToFullChargeKey] as? Int ?? 0 // -1 while estimating, 0 when not charging
        return State(onAC: onAC, percent: battery?[kIOPSCurrentCapacityKey] as? Int ?? 0, minutesToFull: minutes > 0 ? minutes : nil)
    }
}
