import AppKit
import Observation

@Observable final class NotchModel {
    var track: Track?
    /// Non-nil while the "charging" live activity is showing.
    var chargePercent: Int?
    var hovering = false
    /// Seek-bar position (seconds) while the user drags it; nil when following playback.
    var scrubbing: Double?
    var notchSize = CGSize(width: 185, height: 32)

    enum Mode { case idle, music, charging, expanded }

    var mode: Mode {
        if hovering && track != nil { return .expanded }
        if chargePercent != nil { return .charging }
        return track?.playing == true ? .music : .idle
    }

    /// Island size including the 4pt concave "ears" on each side.
    /// Live-activity wings are 28pt (ear + 8pt inset + 16pt item) so they fit the gap macOS leaves beside the notch.
    var size: CGSize {
        let n = notchSize
        switch mode {
        case .idle: return CGSize(width: n.width + 8, height: n.height)
        case .music, .charging: return CGSize(width: n.width + 56, height: n.height)
        case .expanded: return CGSize(width: max(n.width + 160, 420), height: n.height + 136)
        }
    }
}

struct Track {
    var app: MediaApp
    var title: String
    var artist: String
    var duration: Double
    var position: Double
    var playing: Bool
    var artwork: NSImage?
    /// Colours sampled from the cover (left → right) that tint the sound bars.
    var palette: [NSColor] = []
    var fetchedAt = Date()

    func elapsed(at date: Date) -> Double {
        min(duration, position + (playing ? date.timeIntervalSince(fetchedAt) : 0))
    }
}
