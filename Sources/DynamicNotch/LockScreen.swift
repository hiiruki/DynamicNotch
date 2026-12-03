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
/// and optionally the album art filling the screen.
@Observable final class LockScreen {
    /// Battery of connected Bluetooth headphones, read each time the screen locks.
    private(set) var headphones: (name: String, battery: Int)?
    @ObservationIgnored let weather = WeatherMonitor()
    @ObservationIgnored private let model: NotchModel
    @ObservationIgnored private let media: MediaController
    @ObservationIgnored private let space = LockScreenSpace()
    @ObservationIgnored private let window = NSPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
    )

    /// Weather only when it's shown, and only while unlocked: the location prompt can't be answered on the lock screen.
    func refreshWeather() {
        if Setting.isOn(Setting.showOnLockScreen) && Setting.isOn(Setting.lockScreenWeather) { weather.refresh() }
    }

    init(model: NotchModel, media: MediaController, power: PowerMonitor) {
        self.model = model
        self.media = media
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.collectionBehavior = [.stationary, .ignoresCycle]
        window.contentView = FirstMouseHostingView(rootView: LockScreenView(lock: self, model: model, media: media, power: power))
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.locked() }
        center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.window.orderOut(nil)
        }
        refreshWeather()
    }

    private func locked() {
        guard Setting.isOn(Setting.showOnLockScreen), let space, let screen = NSScreen.builtIn else { return }
        window.setFrame(screen.frame, display: true)
        space.add(window)
        window.orderFrontRegardless()
        refreshWeather()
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

struct LockScreenView: View {
    let lock: LockScreen
    let model: NotchModel
    let media: MediaController
    let power: PowerMonitor

    @AppStorage(Setting.lockScreenWeather) private var showsWeather = true
    @AppStorage(Setting.lockScreenArtwork) private var artworkMode = true
    @AppStorage(Setting.glassStyle) private var glassStyle = GlassStyle.regular
    @AppStorage(Setting.glassTint) private var glassTint = 0.1

    var body: some View {
        let cover = artworkMode ? model.track?.cover : nil
        ZStack {
            if let cover { Backdrop(cover: cover) }
            VStack(spacing: 0) {
                if let cover {
                    // The backdrop hides the system clock, so it's drawn here in the same place.
                    LockClock().padding(.top, 82)
                    status.padding(.top, 14)
                    Artwork(image: cover, corner: 14)
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 300)
                        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
                        .padding(.vertical, 24)
                } else {
                    status.padding(.top, 262) // just under the system clock
                    Spacer()
                }
                if let track = model.track {
                    Player(track: track, model: model, media: media, showsArtwork: cover == nil)
                        .padding(EdgeInsets(top: 20, leading: 22, bottom: 16, trailing: 22))
                        .frame(width: 420)
                        .liquidGlass(glassStyle, tint: glassTint, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .padding(.bottom, cover == nil ? 250 : 200) // clear of the account picture and password field
                }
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

/// The cover stretched over the lock screen, softened just enough that a 640 px image doesn't show its pixels.
/// Nothing can sit under the system's lock screen UI, so a feathered opening at the bottom lets the real
/// account picture, Touch ID prompt and password field show through.
private struct Backdrop: View {
    let cover: NSImage

    var body: some View {
        // Color.clear takes exactly the screen size. The cover overflows it by the blur's reach before blurring,
        // so the screen edges sample the image rather than fading to the light edge blur leaves.
        Color.clear
            .overlay { Image(nsImage: cover).resizable().scaledToFill().padding(-36).blur(radius: 12, opaque: true) }
            .clipped()
            .overlay(.black.opacity(0.15))
            .mask {
                // Centred where macOS puts the account picture, name and password field (~110 pt above the bottom),
                // and only as large as they are, so little of the real wallpaper shows.
                Rectangle()
                    .overlay(alignment: .bottom) {
                        Ellipse().frame(width: 340, height: 220).blur(radius: 30).blendMode(.destinationOut)
                    }
                    .compositingGroup()
            }
    }
}

/// Date and time in the system lock screen's place and style, for when the backdrop covers them.
private struct LockClock: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 0) {
                Text(context.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    .font(.system(size: 24, weight: .semibold))
                Text(context.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                    .font(.system(size: 120, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(.white.opacity(0.85))
            .shadow(color: .black.opacity(0.2), radius: 8)
        }
    }
}
