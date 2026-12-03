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

/// Weather, battery and the player on the lock screen: a status line under the clock, the player above the password.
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

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "showOnLockScreen") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "showOnLockScreen")
            if newValue { weather.refresh() }
        }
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
        if enabled { weather.refresh() } // asks for location now: the prompt can't be answered on the lock screen
    }

    private func locked() {
        guard enabled, let space, let screen = NSScreen.builtIn else { return }
        window.setFrame(screen.frame, display: true)
        space.add(window)
        window.orderFrontRegardless()
        weather.refresh()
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

    var body: some View {
        VStack(spacing: 0) {
            status.padding(.top, 262) // just under the system clock
            Spacer()
            if let track = model.track {
                let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
                let player = Player(track: track, model: model, media: media)
                    .padding(EdgeInsets(top: 20, leading: 22, bottom: 16, trailing: 22))
                    .frame(width: 420)
                Group {
                    if #available(macOS 26, *) {
                        player.glassEffect(.regular, in: shape)
                    } else {
                        player.background(.ultraThinMaterial, in: shape)
                    }
                }
                .padding(.bottom, 250) // clear of the account picture and password field
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var status: some View {
        HStack(spacing: 20) {
            if let weather = lock.weather.current {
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
