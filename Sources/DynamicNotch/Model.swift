import AppKit
import Observation

@Observable final class NotchModel {
    var track: Track?
    var timer: CountdownTimer?
    /// Short-lived live activity (charging, AirPods, low battery), shown over everything for a few seconds.
    var activity: LiveActivity?
    /// Ongoing activity the user swiped to: it gets the island, the other one the detached bubble.
    var preferred: Ongoing = .music
    var hovering = false
    /// Seek-bar position (seconds) while the user drags it; nil when following playback.
    var scrubbing: Double?
    var notchSize = CGSize(width: 185, height: 32)

    enum Mode: Equatable {
        case idle
        case activity
        case compact(Ongoing)
        /// Two ongoing activities, like the iPhone: the first rides the island, the second gets a detached bubble.
        case split(Ongoing, Ongoing)
        case expanded(Ongoing)

        var isExpanded: Bool {
            if case .expanded = self { return true }
            return false
        }

        var detached: Ongoing? {
            if case let .split(_, second) = self { return second }
            return nil
        }
    }

    /// Ongoing activities that can expand, the preferred one first. A paused track still counts.
    var available: [Ongoing] {
        Ongoing.allCases
            .filter { $0 == .music ? track != nil : timer != nil }
            .sorted { $0 == preferred && $1 != preferred }
    }

    var mode: Mode {
        if hovering, let first = available.first { return .expanded(first) }
        if activity != nil { return .activity }
        // Only a playing track takes space in the menu bar.
        let live = available.filter { $0 != .music || track?.playing == true }
        switch live.count {
        case 0: return .idle
        case 1: return .compact(live[0])
        default: return .split(live[0], live[1])
        }
    }

    /// Swipe: the next ongoing activity takes the island.
    func showNext() {
        let list = available
        if list.count > 1 { preferred = list[1] }
    }

    /// Island size including the 4pt concave "ears" on each side.
    /// Live-activity wings are 28pt (ear + 8pt inset + 16pt item) so they fit the gap macOS leaves beside the notch;
    /// in split mode the right wing becomes the bubble, inside the same footprint.
    var size: CGSize {
        let n = notchSize
        switch mode {
        case .idle: return CGSize(width: n.width + 8, height: n.height)
        case .activity, .compact, .split: return CGSize(width: n.width + 56, height: n.height)
        case .expanded(.music): return CGSize(width: max(n.width + 160, 420), height: n.height + 136)
        case .expanded(.timer): return CGSize(width: max(n.width + 120, 360), height: n.height + 76)
        }
    }

    // Split layout, in points from the notch's centre: the island keeps only its left wing (28pt incl. ear) plus a
    // 4pt right ear, so it's 32pt wider than the notch and sits 12pt left; the bubble is 6pt right of the notch.
    static let splitIslandExtraWidth: CGFloat = 32
    static let splitIslandShift: CGFloat = -12
    static let bubbleDiameter: CGFloat = 22
    var bubbleCenterX: CGFloat { notchSize.width / 2 + 6 + Self.bubbleDiameter / 2 }
}

/// Live activities that last (unlike `LiveActivity` alerts) and can share the island.
enum Ongoing: CaseIterable, Equatable {
    case music, timer
}

/// Short-lived live activities, like the iPhone's charging and AirPods pop-ups.
enum LiveActivity: Equatable {
    case charging(percent: Int)
    case unplugged(percent: Int)
    case lowBattery(percent: Int)
    case headphones(name: String, battery: Int?)
    case timerDone
}

struct Track {
    var app: MediaApp
    var title: String
    var artist: String
    var duration: Double
    var position: Double
    var playing: Bool
    /// Cover sized for the expanded player, and a smaller copy for the compact island.
    var artwork: NSImage?
    var thumbnail: NSImage?
    /// Colour derived from the cover that tints the sound bars, like the iPhone island.
    var tint: NSColor?
    var fetchedAt = Date()

    func elapsed(at date: Date) -> Double {
        min(duration, position + (playing ? date.timeIntervalSince(fetchedAt) : 0))
    }
}
