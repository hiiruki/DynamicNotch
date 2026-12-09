import AppKit
import Observation

@Observable final class NotchModel {
    var track: Track?
    /// Short-lived live activity (charging, AirPods, low battery), shown over the music for a few seconds.
    var activity: LiveActivity?
    /// An app is using the camera or the microphone; the island shows a dot for it beside the notch.
    var privacy: PrivacyIndicator?
    var hovering = false
    /// Seek-bar position (seconds) while the user drags it; nil when following playback.
    var scrubbing: Double?
    var notchSize = CGSize(width: 185, height: 32)
    /// Subtitle of the hello intro shown after an install or an update; nil once Get Started is clicked.
    var intro: String?

    enum Mode { case idle, music, activity, expanded, intro }

    var mode: Mode {
        if intro != nil { return .intro }
        if hovering && track != nil { return .expanded }
        if activity != nil { return .activity }
        return track?.playing == true ? .music : .idle
    }

    /// Island size including the 4pt concave "ears" on each side.
    /// Live-activity wings are 28pt (ear + 8pt inset + 16pt item) so they fit the gap macOS leaves beside the notch;
    /// banner activities grow downward instead, to fit a line of text under the notch.
    /// The camera/microphone dot adds 12pt on each side (the island stays centred), outside the wings' items.
    var size: CGSize {
        let n = notchSize, dot: CGFloat = privacy == nil ? 0 : 12
        switch mode {
        case .idle: return CGSize(width: n.width + (privacy == nil ? 8 : 48), height: n.height)
        case .music: return CGSize(width: n.width + 56 + 2 * dot, height: n.height)
        case .activity: return CGSize(width: n.width + 56 + 2 * dot, height: n.height + (activity?.showsBanner == true ? 28 : 0))
        case .expanded: return CGSize(width: max(n.width + 160, 420), height: n.height + 136)
        case .intro: return CGSize(width: 400, height: n.height + 176)
        }
    }
}

/// Green while the camera is on, orange while only the microphone is, like the iPhone and macOS's own indicators.
enum PrivacyIndicator: Equatable {
    case camera, microphone
}
/// Short-lived live activities, like the iPhone's charging and AirPods pop-ups.
enum LiveActivity: Equatable {
    /// `minutesToFull` once macOS has an estimate; then a line under the notch says when it'll be full.
    case charging(percent: Int, minutesToFull: Int?)
    case unplugged(percent: Int)
    case lowBattery(percent: Int)
    case headphones(name: String, battery: Int)
    /// The default audio output switched; the name needs a line under the notch.
    case outputDevice(name: String, symbol: String)
    /// The song changed: its title and artist under the notch for a moment.
    case trackChanged(title: String, artist: String)
    case lowPowerMode(enabled: Bool)

    var showsBanner: Bool {
        switch self {
        case .outputDevice, .trackChanged, .lowPowerMode: return true
        case .charging(_, let minutesToFull): return minutesToFull != nil
        default: return false
        }
    }
}

/// Like Spotify's and Music's repeat button: off, the whole list or album, or the current song.
enum RepeatMode: String {
    case off, all, one
}

struct Track {
    var app: MediaApp
    var title: String
    var artist: String
    var duration: Double
    var position: Double
    var playing: Bool
    var shuffling = false
    var repeatMode = RepeatMode.off
    /// Spotify's "E" badge; Music's AppleScript doesn't expose it, so it stays false there.
    var explicit = false
    /// Cover sized for the expanded player, and a smaller copy for the compact island.
    var artwork: NSImage?
    var thumbnail: NSImage?
    /// The cover as the player app gave it, for the lock screen's full album art.
    var cover: NSImage?
    /// Colour derived from the cover that tints the sound bars, like the iPhone island.
    var tint: NSColor?
    var fetchedAt = Date()

    func elapsed(at date: Date) -> Double {
        min(duration, position + (playing ? date.timeIntervalSince(fetchedAt) : 0))
    }
}
