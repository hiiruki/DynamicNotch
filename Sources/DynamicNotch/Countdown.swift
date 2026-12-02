import AppKit

/// The macOS Clock app's timer as the island shows it; a paused timer keeps its remaining time.
struct CountdownTimer: Equatable {
    let duration: TimeInterval
    /// When it rings; nil while paused.
    let endsAt: Date?
    /// Time left while paused.
    private let pausedRemaining: TimeInterval

    init(duration: TimeInterval, endsAt: Date) {
        self.duration = duration
        self.endsAt = endsAt
        pausedRemaining = 0
    }

    init(duration: TimeInterval, pausedRemaining: TimeInterval) {
        self.duration = duration
        endsAt = nil
        self.pausedRemaining = pausedRemaining
    }

    /// From a mobiletimerd record: state 3 = running (fire time is a date), 2 = paused (fire time is the time left).
    /// Anything else (1 = stopped / recent) isn't shown.
    init?(clockRecord record: [String: Any]) {
        guard let state = record["MTTimerState"] as? Int,
              let duration = record["MTTimerDuration"] as? Double,
              let fireTime = record["MTTimerFireTime"] as? [String: Any]
        else { return nil }
        switch state {
        case 3:
            guard let date = (fireTime["$MTTimerDate"] as? [String: Any])?["MTTimerTimeDate"] as? Date else { return nil }
            self.init(duration: duration, endsAt: date)
        case 2:
            guard let left = (fireTime["$MTTimerTimeInterval"] as? [String: Any])?["MTTimerTimeInterval"] as? Double
            else { return nil }
            self.init(duration: duration, pausedRemaining: left)
        default:
            return nil
        }
    }

    var isRunning: Bool { endsAt != nil }

    /// A past instant on the same sub-second phase as `endsAt` (plus 50 ms), so 1 s timeline ticks land just after
    /// each displayed second changes, like Clock's own countdown, instead of up to a second late.
    var tickStart: Date {
        guard let endsAt else { return Date() }
        return endsAt.addingTimeInterval(0.05 - (endsAt.timeIntervalSinceNow.rounded(.up) + 1))
    }

    func remaining(at date: Date) -> TimeInterval {
        endsAt.map { max(0, $0.timeIntervalSince(date)) } ?? pausedRemaining
    }

    /// Fits the 16pt compact slot: "25m" or, in the last minute, "45s". Rounded down like `clockLabel`.
    static func shortLabel(_ remaining: TimeInterval) -> String {
        remaining >= 60 ? "\(Int(remaining / 60))m" : "\(Int(remaining))s"
    }

    /// "4:59", or "1:02:03" from an hour up. Rounded down, as Clock shows it (110.6 s left reads 1:50).
    static func clockLabel(_ remaining: TimeInterval) -> String {
        let pattern: Duration.TimeFormatStyle.Pattern = remaining >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(Int(remaining)).formatted(.time(pattern: pattern))
    }
}

/// Mirrors the Clock app's timer; there's no public API for it. Clock's daemon (mobiletimerd) keeps its timers in its
/// preferences, and observing that domain reports every start, pause, resume and cancel within milliseconds.
/// (The plist on disk is only flushed about every 10 s, so watching the file lagged by up to 10 s.)
final class ClockTimerMonitor {
    private static let clockApp = URL(fileURLWithPath: "/System/Applications/Clock.app")
    private let defaults = UserDefaults(suiteName: "com.apple.mobiletimerd")
    private let onChange: (CountdownTimer?) -> Void
    private var observation: NSKeyValueObservation?
    /// Clock doesn't touch its timers when one rings, so the monitor re-checks by itself at that moment.
    private var expiry: Timer?

    init(onChange: @escaping (CountdownTimer?) -> Void) {
        self.onChange = onChange
        observation = defaults?.observe(\.clockTimers) { [weak self] _, _ in
            DispatchQueue.main.async { self?.reload() }
        }
        reload()
    }

    static func openClock() {
        NSWorkspace.shared.openApplication(at: clockApp, configuration: NSWorkspace.OpenConfiguration())
    }

    /// From the `MTTimers` preference: the running timer that rings first, else a paused one. Running timers whose
    /// time is up are over; Clock leaves them marked as running until the alarm is dismissed.
    static func activeTimer(in timers: Any?, now: Date = Date()) -> CountdownTimer? {
        guard let records = (timers as? [String: Any])?["MTTimers"] as? [[String: Any]] else { return nil }
        return records
            .compactMap { ($0["$MTTimer"] as? [String: Any]).flatMap(CountdownTimer.init(clockRecord:)) }
            .filter { ($0.endsAt ?? .distantFuture) > now }
            .min { ($0.endsAt ?? .distantFuture) < ($1.endsAt ?? .distantFuture) }
    }

    private func reload() {
        let timer = Self.activeTimer(in: defaults?.clockTimers)
        expiry?.invalidate()
        if let endsAt = timer?.endsAt {
            let expiry = Timer(fire: endsAt, interval: 0, repeats: false) { [weak self] _ in self?.reload() }
            RunLoop.main.add(expiry, forMode: .common)
            self.expiry = expiry
        }
        onChange(timer)
    }
}

private extension UserDefaults {
    /// mobiletimerd's `MTTimers` preference; KVO follows the Objective-C name, so it must match the key exactly.
    @objc(MTTimers) dynamic var clockTimers: Any? { object(forKey: "MTTimers") }
}
