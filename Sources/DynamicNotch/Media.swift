import CoreImage.CIFilterBuiltins
import AppKit

enum MediaApp: String, CaseIterable {
    case spotify = "Spotify", music = "Music"

    var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
    var notification: String { self == .spotify ? "com.spotify.client.PlaybackStateChanged" : "com.apple.Music.playerInfo" }
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    /// Brings the player to the front, reopening its window if it was closed.
    func open() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Returns {title, artist, duration (s), position (s), playing, artwork (URL string for Spotify, raw image data for Music)}.
    private var script: String {
        switch self {
        case .spotify: return """
            tell application "Spotify"
                set t to current track
                return {name of t, artist of t, (duration of t) / 1000, player position, player state is playing, artwork url of t}
            end tell
            """
        case .music: return """
            tell application "Music"
                set t to current track
                set art to missing value
                try
                    set art to raw data of artwork 1 of t
                end try
                return {name of t, artist of t, duration of t, player position, player state is playing, art}
            end tell
            """
        }
    }

    /// Blocking: runs AppleScript (and downloads Spotify artwork). Call off the main thread.
    func fetch() -> Track? {
        guard let r = runScript(script), r.numberOfItems == 6 else { return nil }
        let art = r.atIndex(6)
        let artwork: NSImage?
        if self == .spotify {
            artwork = art?.stringValue.flatMap(URL.init(string:)).flatMap { try? Data(contentsOf: $0) }.flatMap(NSImage.init(data:))
        } else {
            artwork = art.flatMap { NSImage(data: $0.data) }
        }
        return Track(
            app: self,
            title: r.atIndex(1)?.stringValue ?? "",
            artist: r.atIndex(2)?.stringValue ?? "",
            duration: r.atIndex(3)?.doubleValue ?? 0,
            position: r.atIndex(4)?.doubleValue ?? 0,
            playing: r.atIndex(5)?.booleanValue ?? false,
            artwork: artwork,
            palette: artwork?.palette ?? []
        )
    }
}

private let ciContext = CIContext(options: [.workingColorSpace: NSNull()])

extension NSImage {
    /// Vivid dominant colours of the cover's left and right halves, for the iPhone-style gradient on the sound bars.
    var palette: [NSColor] {
        guard let bitmap = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        let image = CIImage(cgImage: bitmap)
        let halves = image.extent.divided(atDistance: image.extent.width / 2, from: .minXEdge)
        return [halves.slice, halves.remainder].compactMap { vividColor(of: image, in: $0) }
    }
}

/// Most vivid of the four dominant colours in `rect` (k-means), pushed bright so it reads on black.
/// Averaging instead washes dark or busy covers out to grey.
private func vividColor(of image: CIImage, in rect: CGRect) -> NSColor? {
    let kMeans = CIFilter.kMeans()
    kMeans.inputImage = image
    kMeans.extent = rect
    kMeans.count = 4
    kMeans.passes = 5
    guard let output = kMeans.outputImage else { return nil }
    let clusters = output.settingAlphaOne(in: output.extent) // alpha holds cluster weight; we only want the colours
    var pixels = [UInt8](repeating: 0, count: 4 * kMeans.count)
    ciContext.render(clusters, toBitmap: &pixels, rowBytes: pixels.count, bounds: clusters.extent, format: .RGBA8, colorSpace: nil)
    let colors = stride(from: 0, to: pixels.count, by: 4).map { offset -> NSColor in
        let rgb = pixels[offset..<offset + 3].map { CGFloat($0) / 255 }
        return NSColor(red: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
    }
    let vividness = { (color: NSColor) -> CGFloat in color.saturationComponent * color.brightnessComponent }
    guard let c = colors.max(by: { vividness($0) < vividness($1) }) else { return nil }
    return NSColor(
        hue: c.hueComponent, saturation: min(c.saturationComponent * 1.5, 1), brightness: max(c.brightnessComponent, 0.85), alpha: 1
    )
}

private func runScript(_ source: String) -> NSAppleEventDescriptor? {
    var error: NSDictionary?
    let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
    if let error { NSLog("DynamicNotch AppleScript error: \(error)") }
    return result
}

/// Tracks Spotify / Music via their distributed notifications; details and controls go through AppleScript.
final class MediaController {
    let meter = AudioMeter()
    private let model: NotchModel
    // NSAppleScript is not thread-safe: keep every script on one serial queue.
    private let queue = DispatchQueue(label: "DynamicNotch.applescript")

    init(model: NotchModel) {
        self.model = model
        for app in MediaApp.allCases {
            let center = DistributedNotificationCenter.default()
            center.addObserver(forName: .init(app.notification), object: nil, queue: .main) { [weak self] note in
                if note.userInfo?["Player State"] as? String == "Stopped" { self?.clear(app) } else { self?.refresh(app) }
            }
            refresh(app)
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            if let app = MediaApp.allCases.first(where: { $0.bundleID == id }) { self?.clear(app) }
        }
    }

    func refresh(_ app: MediaApp) {
        // `tell application` would launch a closed player.
        guard app.isRunning else { return clear(app) }
        queue.async { [weak self] in
            let track = app.fetch()
            DispatchQueue.main.async { self?.apply(track, from: app) }
        }
    }

    func send(_ command: String, to app: MediaApp) {
        guard app.isRunning else { return }
        queue.async { _ = runScript("tell application \"\(app.rawValue)\" to \(command)") }
    }

    private func apply(_ track: Track?, from app: MediaApp) {
        guard let track else { return clear(app) }
        // A paused player must not steal the island from one that is playing.
        if let current = model.track, current.app != app, current.playing, !track.playing { return }
        model.track = track
        meter.setActive(track.playing)
    }

    private func clear(_ app: MediaApp) {
        if model.track?.app == app { model.track = nil }
        meter.setActive(model.track?.playing == true)
    }
}
