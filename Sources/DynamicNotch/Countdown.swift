import AppKit

/// A countdown like the iPhone Clock timer; a paused timer keeps its remaining time.
struct CountdownTimer: Equatable {
    let duration: TimeInterval
    /// When it rings; nil while paused.
    private(set) var endsAt: Date?
    /// Time left while paused.
    private var pausedRemaining: TimeInterval

    init(duration: TimeInterval, startingAt date: Date) {
        self.duration = duration
        pausedRemaining = duration
        endsAt = date.addingTimeInterval(duration)
    }

    var isRunning: Bool { endsAt != nil }

    func remaining(at date: Date) -> TimeInterval {
        endsAt.map { max(0, $0.timeIntervalSince(date)) } ?? pausedRemaining
    }

    mutating func pause(at date: Date) {
        pausedRemaining = remaining(at: date)
        endsAt = nil
    }

    mutating func resume(at date: Date) {
        endsAt = date.addingTimeInterval(pausedRemaining)
    }

    /// Fits the 16pt compact slot: "25m" (minutes rounded up) or "45s" in the last minute.
    static func shortLabel(_ remaining: TimeInterval) -> String {
        remaining >= 60 ? "\(Int((remaining / 60).rounded(.up)))m" : "\(Int(remaining.rounded(.up)))s"
    }

    /// "4:59", or "1:02:03" from an hour up.
    static func clockLabel(_ remaining: TimeInterval) -> String {
        let pattern: Duration.TimeFormatStyle.Pattern = remaining >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(Int(remaining.rounded(.up))).formatted(.time(pattern: pattern))
    }
}

/// Starts, pauses and rings the countdown; the island reads it from the model.
final class TimerController {
    private let model: NotchModel
    private let onFinish: () -> Void
    private var alarm: Timer?

    init(model: NotchModel, onFinish: @escaping () -> Void) {
        self.model = model
        self.onFinish = onFinish
    }

    func start(minutes: Int) {
        model.timer = CountdownTimer(duration: TimeInterval(minutes * 60), startingAt: Date())
        model.preferred = .timer // a new timer takes the island, like on iPhone
        scheduleAlarm()
    }

    /// Pause or resume.
    func toggle() {
        guard var timer = model.timer else { return }
        if timer.isRunning { timer.pause(at: Date()) } else { timer.resume(at: Date()) }
        model.timer = timer
        scheduleAlarm()
    }

    func cancel() {
        alarm?.invalidate()
        model.timer = nil
    }

    private func scheduleAlarm() {
        alarm?.invalidate()
        guard let endsAt = model.timer?.endsAt else { return }
        let alarm = Timer(fire: endsAt, interval: 0, repeats: false) { [weak self] _ in self?.ring() }
        RunLoop.main.add(alarm, forMode: .common)
        self.alarm = alarm
    }

    private func ring() {
        model.timer = nil
        NSSound(named: "Glass")?.play()
        onFinish()
    }
}
