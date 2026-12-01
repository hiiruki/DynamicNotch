import AppKit
import Observation

@Observable final class NotchModel {
    var track: Track?
    /// Non-nil while the "charging" live activity is showing.
    var chargePercent: Int?
    var hovering = false
    var notchSize = CGSize(width: 185, height: 32)

    enum Mode { case idle, music, charging, expanded }

    var mode: Mode {
        if hovering && track != nil { return .expanded }
        if chargePercent != nil { return .charging }
        return track?.playing == true ? .music : .idle
    }

    /// Island size including the 6pt concave "ears" on each side.
    /// Music wings are one notch-height wide, like the iPhone, so they cover as few menu bar icons as possible.
    var size: CGSize {
        let n = notchSize
        switch mode {
        case .idle: return CGSize(width: n.width + 12, height: n.height)
        case .music: return CGSize(width: n.width + 2 * n.height + 12, height: n.height)
        case .charging: return CGSize(width: n.width + 2 * n.height + 36, height: n.height)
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
    /// Album-derived tint for the sound bars.
    var accent: NSColor?
    var fetchedAt = Date()

    func elapsed(at date: Date) -> Double {
        min(duration, position + (playing ? date.timeIntervalSince(fetchedAt) : 0))
    }
}
