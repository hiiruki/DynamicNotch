import SwiftUI

/// Ring that empties as `fraction` goes to 0, like the iPhone's timer and AirPods battery.
struct ProgressRing: View {
    let fraction: Double
    let color: Color
    var size: CGFloat = 14

    var body: some View {
        Circle().stroke(color.opacity(0.25), lineWidth: 2)
            .overlay {
                Circle().trim(from: 0, to: min(max(fraction, 0), 1))
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: size, height: size)
    }
}

/// The timer's minimal form when it shares the island: an orange ring emptying as it counts down.
struct TimerRing: View {
    let timer: CountdownTimer
    var size: CGFloat = 14

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ProgressRing(fraction: timer.remaining(at: context.date) / timer.duration, color: .orange, size: size)
        }
    }
}

/// Remaining time short enough for the compact slot ("25m", "45s").
struct TimerLabel: View {
    let timer: CountdownTimer

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(CountdownTimer.shortLabel(timer.remaining(at: context.date))).monospacedDigit()
        }
    }
}

/// Expanded timer, laid out like the iPhone's: pause/resume and cancel on the left, the countdown on the right.
struct TimerPanel: View {
    let timer: CountdownTimer
    let timers: TimerController
    let topInset: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            roundButton(timer.isRunning ? "pause.fill" : "play.fill", tint: .orange) { timers.toggle() }
            roundButton("xmark", tint: .white) { timers.cancel() }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                Text("Timer").font(.system(size: 12, weight: .semibold))
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(CountdownTimer.clockLabel(timer.remaining(at: context.date)))
                        .font(.system(size: 32, weight: .medium).monospacedDigit())
                }
            }
            .foregroundStyle(.orange)
        }
        .padding(.horizontal, 24)
        .padding(.top, topInset + 8)
        .padding(.bottom, 14)
    }

    private func roundButton(_ symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .background(tint.opacity(0.22), in: Circle())
        }
        .buttonStyle(.plain)
    }
}

/// Which ongoing activity the expanded island shows; swipe to move between them.
struct PageDots: View {
    let pages: [Ongoing]
    let current: Ongoing

    var body: some View {
        HStack(spacing: 4) {
            ForEach(pages, id: \.self) { page in
                Circle().fill(.white.opacity(page == current ? 0.9 : 0.3)).frame(width: 5, height: 5)
            }
        }
    }
}
