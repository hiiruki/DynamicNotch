import AppKit
import SwiftUI

/// A window-server space above the lock screen, at the level macOS gives Notification Center there.
/// There is no public API for this; if a macOS update drops these SkyLight calls, `init` fails and nothing shows.
private struct LockScreenSpace {
    private typealias MainConnectionID = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SpaceSetAbsoluteLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private let connection: Int32
    private let space: Int32
    private let addWindows: AddWindows

    init?() {
        let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW)
        func load<T>(_ name: String, as _: T.Type) -> T? { dlsym(skyLight, name).map { unsafeBitCast($0, to: T.self) } }
        guard let mainConnectionID = load("SLSMainConnectionID", as: MainConnectionID.self),
              let spaceCreate = load("SLSSpaceCreate", as: SpaceCreate.self),
              let setLevel = load("SLSSpaceSetAbsoluteLevel", as: SpaceSetAbsoluteLevel.self),
              let showSpaces = load("SLSShowSpaces", as: ShowSpaces.self),
              let addWindows = load("SLSSpaceAddWindowsAndRemoveFromSpaces", as: AddWindows.self)
        else { return nil }
        connection = mainConnectionID()
        space = spaceCreate(connection, 1, 0)
        _ = setLevel(connection, space, 400) // kSLSSpaceAbsoluteLevelNotificationCenterAtScreenLock
        _ = showSpaces(connection, [space] as CFArray)
        self.addWindows = addWindows
    }

    func add(_ window: NSWindow) {
        _ = addWindows(connection, space, [window.windowNumber] as CFArray, 7)
    }
}

/// Weather, battery and the player on the lock screen: a status line under the clock, the player above the password,
/// and optionally the album art as the lock screen wallpaper.
@Observable final class LockScreen {
    /// Battery of connected Bluetooth headphones, read each time the screen locks.
    private(set) var headphones: (name: String, battery: Int)?
    /// Whether the cover is the wallpaper now, so the overlay shows it large too.
    private(set) var showsArt = false
    @ObservationIgnored let weather = WeatherMonitor()
    @ObservationIgnored private let model: NotchModel
    @ObservationIgnored private let media: MediaController
    @ObservationIgnored private let power: PowerMonitor
    @ObservationIgnored private let space = LockScreenSpace()
    @ObservationIgnored private let window = NSPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
    )
    @ObservationIgnored private var isLocked = false
    /// The track whose cover is the wallpaper now, so play/pause refreshes don't set it again.
    @ObservationIgnored private var coverTrack: String?
    /// Once the music has been paused past the Control Center limit, the player and album art leave the lock screen.
    @ObservationIgnored private var countdown = PauseCountdown()
    @ObservationIgnored private var recheck: DispatchWorkItem?
    private(set) var pausedTooLong = false

    /// Weather only when it's shown, and only while unlocked: the location prompt can't be answered on the lock screen.
    func refreshWeather() {
        if Setting.isOn(Setting.showOnLockScreen) && Setting.isOn(Setting.lockScreenWeather) { weather.refresh() }
    }

    init(model: NotchModel, media: MediaController, power: PowerMonitor) {
        self.model = model
        self.media = media
        self.power = power
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.collectionBehavior = [.stationary, .ignoresCycle]
        // The content is only built while locked (see locked()): left in the hidden window, its sound bars and seek bar
        // kept redrawing all the time music played.
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.locked() }
        center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.unlocked()
        }
        // Quitting while locked (an update relaunch) must not leave the cover as the wallpaper.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            LockWallpaper.restore()
        }
        LockWallpaper.recoverAtLaunch()
        refreshWeather()
        watchTrack()
    }

    /// Leaves the pause countdown alone: restoring the wallpaper restarts WallpaperAgent, after which macOS
    /// posts an unlock and a lock again, and a reset here put the cover straight back.
    private func unlocked() {
        isLocked = false
        hideCover()
        window.orderOut(nil)
        window.contentView = nil
    }

    /// Follows the track for good, unlocked too, so a pause is counted from when it happened.
    private func watchTrack() {
        withObservationTracking { _ = model.track } onChange: { [weak self] in
            DispatchQueue.main.async { self?.watchTrack() }
        }
        followCover()
    }

    /// Keeps the wallpaper on the current track's cover while locked, and puts the real one back when music stops
    /// or has been paused longer than the Control Center setting.
    private func followCover() {
        let track = model.track, now = Date()
        if track?.playing == true { countdown.played() } else if track != nil { countdown.paused(at: now) } // no track: as is
        let limit = UserDefaults.standard.double(forKey: Setting.lockScreenArtworkPaused)
        let over = countdown.isOver(limit: limit, at: now)
        if pausedTooLong != over { pausedTooLong = over }
        recheck?.cancel()
        if let end = countdown.end(limit: limit), !over {
            let item = DispatchWorkItem { [weak self] in self?.followCover() }
            recheck = item
            DispatchQueue.main.asyncAfter(deadline: .now() + end.timeIntervalSince(now), execute: item)
        }
        guard isLocked else { return }
        guard Setting.isOn(Setting.lockScreenArtwork), !pausedTooLong, let track, let cover = track.cover else { return hideCover() }
        showsArt = true
        let key = "\(track.app.rawValue)\u{0}\(track.title)\u{0}\(track.artist)"
        guard key != coverTrack else { return }
        coverTrack = key
        LockWallpaper.show(cover)
    }

    private func hideCover() {
        showsArt = false
        coverTrack = nil
        LockWallpaper.restore()
    }

    private func locked() {
        guard Setting.isOn(Setting.showOnLockScreen), let space, let screen = NSScreen.builtIn else { return }
        window.setFrame(screen.frame, display: true)
        space.add(window)
        window.contentView = FirstMouseHostingView(rootView: LockScreenView(lock: self, model: model, media: media, power: power))
        window.orderFrontRegardless()
        refreshWeather()
        isLocked = true
        followCover()
        if let app = model.track?.app { media.refresh(app) } // resync the progress bar
        let devices = HeadphonesMonitor.connectedAudioDevices()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let headphones = devices.lazy.compactMap { device in
                HeadphonesMonitor.battery(ofDeviceAt: device.address).map { (name: device.name, battery: $0) }
            }.first
            DispatchQueue.main.async { self?.headphones = headphones }
        }
    }
}

/// Only used on the main thread; observation's `onChange` hops back to it before touching anything.
extension LockScreen: @unchecked Sendable {}

/// How long the music has been paused, for the lock screen's "hide music after pausing" limit.
struct PauseCountdown {
    private(set) var pausedSince: Date?

    mutating func played() { pausedSince = nil }

    /// Starts once: later paused refreshes, and the unlock and lock macOS posts after WallpaperAgent restarts,
    /// keep the start, so a pause before locking counts too.
    mutating func paused(at now: Date) { if pausedSince == nil { pausedSince = now } }

    /// When the limit runs out; nil while playing, or with no limit (0 means never).
    func end(limit: TimeInterval) -> Date? { limit > 0 ? pausedSince?.addingTimeInterval(limit) : nil }

    func isOver(limit: TimeInterval, at now: Date) -> Bool { end(limit: limit).map { $0 <= now } ?? false }
}

struct LockScreenView: View {
    let lock: LockScreen
    let model: NotchModel
    let media: MediaController
    let power: PowerMonitor

    @AppStorage(Setting.lockScreenWeather) private var showsWeather = true
    @AppStorage(Setting.glassStyle) private var glassStyle = GlassStyle.regular
    @AppStorage(Setting.glassTint) private var glassTint = 0.1

    var body: some View {
        let cover = lock.showsArt ? model.track?.cover : nil
        VStack(spacing: 0) {
            status.padding(.top, 262) // just under the system clock
            if let cover {
                // The cover is also the wallpaper behind the system clock and password field (LockWallpaper).
                Artwork(image: cover, corner: 14)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 300)
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
                    .padding(.vertical, 24)
            } else {
                Spacer()
            }
            if let track = model.track, !lock.pausedTooLong {
                Player(track: track, model: model, media: media, showsArtwork: cover == nil)
                    .padding(EdgeInsets(top: 20, leading: 22, bottom: 16, trailing: 22))
                    .frame(width: 420)
                    .liquidGlass(glassStyle, tint: glassTint, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .padding(.bottom, 250) // clear of the account picture and password field
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var status: some View {
        HStack(spacing: 20) {
            if showsWeather, let weather = lock.weather.current {
                Label(weather.temperature, systemImage: weather.symbol)
            }
            Label("\(power.state.percent)%", systemImage: power.state.onAC ? "bolt.fill" : batterySymbol(power.state.percent))
            if let headphones = lock.headphones {
                Label("\(headphones.battery)%", systemImage: audioDeviceSymbol(name: headphones.name))
            }
        }
        .font(.system(size: 17, weight: .semibold).monospacedDigit())
        .foregroundStyle(.white.opacity(0.85))
        .shadow(color: .black.opacity(0.25), radius: 4)
    }
}
