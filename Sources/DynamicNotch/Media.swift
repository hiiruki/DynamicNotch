import CoreImage.CIFilterBuiltins
import AppKit
import os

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

    /// Spotify and Music have no common way to flip shuffle or repeat in AppleScript, so the player sets the new state.
    func shuffleCommand(enabled: Bool) -> String { self == .spotify ? "set shuffling to \(enabled)" : "set shuffle enabled to \(enabled)" }
    /// The mode the repeat button moves to, in the order the player's own button cycles through.
    /// Spotify's AppleScript only has repeat on or off, and reports repeating one song as on.
    func repeatMode(after mode: RepeatMode) -> RepeatMode {
        let modes: [RepeatMode] = self == .spotify ? [.off, .all] : [.off, .all, .one]
        return modes[((modes.firstIndex(of: mode) ?? 0) + 1) % modes.count]
    }
    func repeatCommand(_ mode: RepeatMode) -> String {
        self == .spotify ? "set repeating to \(mode != .off)" : "set song repeat to \(mode.rawValue)"
    }

    /// Returns {title, artist, duration (s), position (s), playing, shuffle, repeat,
    /// artwork (URL string for Spotify, raw image data for Music)}, plus the track URI for Spotify.
    private var script: String {
        switch self {
        case .spotify: return """
            tell application "Spotify"
                set t to current track
                return {name of t, artist of t, (duration of t) / 1000, player position, player state is playing, ¬
                    shuffling, repeating, artwork url of t, id of t}
            end tell
            """
        case .music: return """
            tell application "Music"
                set t to current track
                set art to missing value
                try
                    set art to raw data of artwork 1 of t
                end try
                return {name of t, artist of t, duration of t, player position, player state is playing, ¬
                    shuffle enabled, song repeat as text, art}
            end tell
            """
        }
    }

    /// Blocking: runs AppleScript (and downloads Spotify artwork and explicit flag). Call off the main thread.
    func fetch() -> Track? {
        guard let r = runScript(script), r.numberOfItems >= 8 else { return nil }
        let title = r.atIndex(1)?.stringValue ?? "", artist = r.atIndex(2)?.stringValue ?? ""
        let art = r.atIndex(8)
        // Refreshes run on every player event and hover, so the cover is only decoded and resized when the track changes.
        // The large cover is only for Full Album Art; switching that on re-reads it at the next refresh (each lock does one).
        let keepsCover = Setting.isOn(Setting.showOnLockScreen) && Setting.isOn(Setting.lockScreenArtwork)
        let key = "\(rawValue)\u{0}\(title)\u{0}\(artist)\u{0}\(keepsCover)"
        var cover = lastCover.flatMap { $0.track == key ? $0 : nil }
        // Started before the explicit lookup, so a track change waits for one round trip, not two in a row.
        let coverDownload = cover == nil && self == .spotify ? art?.stringValue.flatMap(URL.init(string:)).map(startDownload) : nil
        let explicit = self == .spotify ? r.atIndex(9)?.stringValue.map(spotifyExplicit) ?? false : false
        if cover == nil {
            let image = self == .spotify
                ? coverDownload?().flatMap(NSImage.init(data:))
                : art.flatMap { NSImage(data: $0.data) }
            cover = image.map { CoverSizes(track: key, image: $0, keepsCover: keepsCover) }
            if cover != nil { lastCover = cover } // a failed download is retried on the next refresh
        }
        return Track(
            app: self,
            title: title,
            artist: artist,
            duration: r.atIndex(3)?.doubleValue ?? 0,
            position: r.atIndex(4)?.doubleValue ?? 0,
            playing: r.atIndex(5)?.booleanValue ?? false,
            shuffling: r.atIndex(6)?.booleanValue ?? false,
            repeatMode: self == .spotify
                ? (r.atIndex(7)?.booleanValue == true ? .all : .off)
                : r.atIndex(7)?.stringValue.flatMap(RepeatMode.init(rawValue:)) ?? .off,
            explicit: explicit,
            artwork: cover?.artwork,
            thumbnail: cover?.thumbnail,
            cover: cover?.image,
            tint: cover?.tint
        )
    }
}

private let ciContext = CIContext(options: [.workingColorSpace: NSNull()])

extension NSImage {
    /// Sound-bar tint picked like the iPhone island: the whole cover's average colour, with the same
    /// amount added to every channel so it keeps its tint but shows on black (darker covers get lifted more).
    /// Fitted to iPhone captures: avg (115,93,92) → bars (178,158,156); avg (53,49,48) → bars (130,122,122).
    var barTint: NSColor? {
        guard let bitmap = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let image = CIImage(cgImage: bitmap)
        let average = CIFilter.areaAverage()
        average.inputImage = image
        average.extent = image.extent
        guard let output = average.outputImage else { return nil }
        var rgba = [Float](repeating: 0, count: 4)
        ciContext.render(output, toBitmap: &rgba, rowBytes: 16, bounds: output.extent, format: .RGBAf, colorSpace: nil)
        let lift = 0.344 - 0.21 * CGFloat(rgba[0..<3].max() ?? 0)
        let lifted = { (channel: Float) in min(CGFloat(channel) + lift, 1) }
        return NSColor(srgbRed: lifted(rgba[0]), green: lifted(rgba[1]), blue: lifted(rgba[2]), alpha: 1)
    }

    /// Lanczos-resampled copy whose shorter side is `points` at 2× (every notch Mac is Retina).
    /// Drawing a ~640px cover straight into a few dozen pixels makes the GPU alias it into grain.
    func downsampled(toPoints points: CGFloat) -> NSImage? {
        guard let bitmap = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let image = CIImage(cgImage: bitmap)
        let lanczos = CIFilter.lanczosScaleTransform()
        lanczos.inputImage = image
        lanczos.scale = Float(points * 2 / min(image.extent.width, image.extent.height))
        lanczos.aspectRatio = 1
        guard let output = lanczos.outputImage,
              let scaled = ciContext.createCGImage(output, from: output.extent.integral)
        else { return nil }
        return NSImage(cgImage: scaled, size: NSSize(width: CGFloat(scaled.width) / 2, height: CGFloat(scaled.height) / 2))
    }
}

/// The cover in the sizes the island draws. Pre-sized for the 52pt player and 16pt compact frames in IslandView.
private struct CoverSizes {
    let track: String
    /// Up to 1200px, for the lock screen; nil with Full Album Art off, so only the small copies stay in memory.
    let image: NSImage?
    let artwork: NSImage?
    let thumbnail: NSImage?
    let tint: NSColor?

    init(track: String, image: NSImage, keepsCover: Bool) {
        // Music artwork can be 3000px (~36 MB decoded); 1200px is plenty for the lock screen art and the blurred wallpaper.
        let side = image.representations.first.map { min($0.pixelsWide, $0.pixelsHigh) } ?? 0
        let cover = side > 1200 ? image.downsampled(toPoints: 600) ?? image : image
        self.track = track
        self.image = keepsCover ? cover : nil
        artwork = cover.downsampled(toPoints: 52)
        thumbnail = cover.downsampled(toPoints: 16)
        tint = cover.barTint
    }
}

/// Last track's cover. Only touched on MediaController's serial queue.
private var lastCover: CoverSizes?
/// Explicit flag of the last Spotify track, cached the same way.
private var lastExplicit: (uri: String, explicit: Bool)?

/// Downloads run on the AppleScript queue, where play, pause and skip wait behind them: https only, capped at 5 s.
/// Anything but a 200 (rate limits, server errors) counts as no answer, so it's retried rather than cached.
/// Starts the download right away; the returned closure waits for it, once.
private func startDownload(_ url: URL) -> () -> Data? {
    guard url.scheme == "https" else { return { nil } }
    let body = OSAllocatedUnfairLock<Data?>(initialState: nil)
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 5)) { data, response, _ in
        if (response as? HTTPURLResponse)?.statusCode == 200 { body.withLock { $0 = data } }
        done.signal()
    }.resume()
    return {
        done.wait()
        return body.withLock { $0 }
    }
}

/// Spotify's AppleScript has no explicit flag, but the public embed page of the track carries `"isExplicit":true`.
private func spotifyExplicit(_ uri: String) -> Bool {
    if let lastExplicit, lastExplicit.uri == uri { return lastExplicit.explicit }
    // Local files and episodes have no track embed page.
    let prefix = "spotify:track:"
    guard uri.hasPrefix(prefix), let url = URL(string: "https://open.spotify.com/embed/track/\(uri.dropFirst(prefix.count))"),
          let page = startDownload(url)() else { return false } // retried on the next refresh
    let explicit = page.range(of: Data(#""isExplicit":true"#.utf8)) != nil
    lastExplicit = (uri, explicit)
    return explicit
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
    private var screensAsleep = false
    /// When shuffle or repeat was last switched: players apply it a moment later, and reads in between show the old state.
    private var modesSwitchedAt = Date.distantPast
    /// Called on the main thread when a playing track gives way to the next one in the same player.
    var onNewTrack: ((Track) -> Void)?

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
        // Nobody sees the bars with the display off, so the tap and its FFT stop until it wakes.
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.screensAsleep = asleep
                self?.updateMeter()
            }
        }
    }

    func refresh(_ app: MediaApp) {
        // `tell application` would launch a closed player.
        guard app.isRunning, Setting.isOn(Setting.nowPlaying) else { return clear(app) }
        queue.async { [weak self] in
            let track = app.fetch()
            DispatchQueue.main.async { self?.apply(track, from: app) }
        }
    }

    /// After Now Playing is switched on or off in the Control Center.
    func refreshAll() {
        MediaApp.allCases.forEach(refresh)
    }

    func send(_ command: String, to app: MediaApp) {
        guard app.isRunning else { return }
        queue.async { _ = runScript("tell application \"\(app.rawValue)\" to \(command)") }
    }

    /// Jumps to `seconds`; the model updates immediately so the bar doesn't snap back while the player catches up.
    func seek(to seconds: Double, in app: MediaApp) {
        model.track?.position = seconds
        model.track?.fetchedAt = Date()
        send("set player position to \(String(format: "%.2f", seconds))", to: app)
    }

    func toggleShuffle() {
        guard var track = model.track else { return }
        track.shuffling.toggle()
        switchModes(of: track, command: track.app.shuffleCommand(enabled: track.shuffling))
    }

    func toggleRepeat() {
        guard var track = model.track else { return }
        track.repeatMode = track.app.repeatMode(after: track.repeatMode)
        switchModes(of: track, command: track.app.repeatCommand(track.repeatMode))
    }

    private func switchModes(of track: Track, command: String) {
        model.track = track
        modesSwitchedAt = Date()
        send(command, to: track.app)
    }

    private func apply(_ track: Track?, from app: MediaApp) {
        guard var track, Setting.isOn(Setting.nowPlaying) else { return clear(app) }
        // A paused player must not steal the island from one that is playing.
        if let current = model.track, current.app != app, current.playing, !track.playing { return }
        if let current = model.track, current.app == app, Date().timeIntervalSince(modesSwitchedAt) < 2 {
            (track.shuffling, track.repeatMode) = (current.shuffling, current.repeatMode)
        }
        let previous = model.track
        model.track = track
        if let previous, previous.app == app, track.playing, (previous.title, previous.artist) != (track.title, track.artist) {
            onNewTrack?(track)
        }
        updateMeter()
    }

    private func clear(_ app: MediaApp) {
        if model.track?.app == app { model.track = nil }
        updateMeter()
    }

    private func updateMeter() {
        meter.setAllowed(model.track?.playing == true && !screensAsleep)
    }
}
