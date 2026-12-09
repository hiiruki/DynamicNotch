import AppKit
import ServiceManagement
import SwiftUI

/// UserDefaults keys behind the Control Center; `defaults` is registered at launch.
enum Setting {
    static let nowPlaying = "nowPlaying"
    /// Real levels in the compact island too; off, only the open player and the lock screen run the audio tap.
    static let liveSoundBars = "liveSoundBars"
    /// Off by default: a status item costs ~1.5% CPU while idle, as AppKit reprocesses it whenever anything in the
    /// menu bar changes, and the Dock icon and main menu already open the app.
    static let showInMenuBar = "showInMenuBar"
    static let songChangeAlerts = "songChangeAlerts"
    static let privacyIndicators = "privacyIndicators"
    static let batteryAlerts = "batteryAlerts"
    static let headphonesAlerts = "headphonesAlerts"
    static let outputAlerts = "outputAlerts"
    static let showOnLockScreen = "showOnLockScreen"
    static let lockScreenWeather = "lockScreenWeather"
    static let lockScreenArtwork = "lockScreenArtwork"
    /// Seconds the lock screen keeps the player and album art while paused; 0 keeps them until unlock.
    static let lockScreenArtworkPaused = "lockScreenArtworkPaused"
    static let glassStyle = "glassStyle"
    static let glassTint = "glassTint"
    /// Sparkle's own key, so the toggle and Sparkle agree.
    static let automaticUpdates = "SUEnableAutomaticChecks"

    static let defaults: [String: Any] = [
        nowPlaying: true, liveSoundBars: false, showInMenuBar: false, batteryAlerts: true, headphonesAlerts: true, outputAlerts: true,
        songChangeAlerts: true, privacyIndicators: true,
        showOnLockScreen: true, lockScreenWeather: true, lockScreenArtwork: true, lockScreenArtworkPaused: 60.0,
        glassStyle: GlassStyle.regular.rawValue, glassTint: 0.1
    ]

    static func isOn(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }
}

enum GlassStyle: String, CaseIterable, Identifiable {
    case regular, clear, frosted

    var id: Self { self }
    var title: String { rawValue.capitalized }
}

/// The system lock screen clock's font, as in System Settings › Wallpaper › Clock; loginwindow keeps it in its preferences.
enum ClockFont: String, CaseIterable, Identifiable {
    case soft, rounded, rail, stencil, newYork, slab

    static let preferences = UserDefaults(suiteName: "com.apple.loginwindow")
    static let key = "ClockFontIdentifier"

    var id: Self { self }

    var title: String {
        switch self {
        case .soft: "Default"
        case .rounded: "Rounded"
        case .rail: "Rail"
        case .stencil: "Stencil"
        case .newYork: "New York (Serif)"
        case .slab: "Slab"
        }
    }

    /// Thickness range System Settings offers for each font (Rail has one weight); macOS's default is 640.
    var weights: ClosedRange<Double>? {
        switch self {
        case .rail: nil
        case .newYork, .slab: 300...860
        case .soft, .rounded, .stencil: 110...860
        }
    }

    static let weightKey = "ClockFontWeight"

    /// Each font has its own weight range, so a new font starts at its default weight.
    static func clearWeight() {
        preferences?.removeObject(forKey: weightKey)
    }

    static func reset() {
        preferences?.removeObject(forKey: key)
        clearWeight()
    }
}

extension View {
    /// The app's glass, used by the lock screen player and the Control Center window: Liquid Glass (regular or clear)
    /// on macOS 26+, frosted material otherwise. `tint` darkens it so white text stays readable on bright backdrops.
    @ViewBuilder func liquidGlass(_ style: GlassStyle, tint: Double, in shape: some Shape) -> some View {
        if #available(macOS 26, *), style != .frosted {
            glassEffect((style == .clear ? Glass.clear : .regular).tint(.black.opacity(tint)), in: shape)
        } else {
            background(.black.opacity(tint), in: shape).background(.ultraThinMaterial, in: shape)
        }
    }
}

/// Login item state. Also changeable in System Settings › General › Login Items, so it's re-read when the window opens.
@Observable final class LaunchAtLogin {
    private(set) var isEnabled = SMAppService.mainApp.status == .enabled

    func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("DynamicNotch: launch at login \(enabled ? "enable" : "disable") failed: \(error)")
        }
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        refresh()
    }

    func refresh() {
        isEnabled = SMAppService.mainApp.status == .enabled
    }
}

/// What the panes act on besides UserDefaults.
struct ControlCenterContext {
    let launchAtLogin: LaunchAtLogin
    let updater: Updater
    let media: MediaController
    let lockScreen: LockScreen

    /// Back to how Dynamic Notch starts out: every Control Center setting, updates and launch at login on,
    /// and macOS's own lock screen clock font.
    func resetToDefaults() {
        for key in Setting.defaults.keys { UserDefaults.standard.removeObject(forKey: key) }
        updater.automaticallyChecks = true
        launchAtLogin.set(true)
        ClockFont.reset()
        media.refreshAll()
        lockScreen.refreshWeather()
    }
}

/// The app's window: an AppKit window so `.fullSizeContentView` gives it the Liquid Glass chrome on macOS 26.
final class ControlCenterWindowController: NSWindowController {
    private let context: ControlCenterContext

    init(context: ControlCenterContext) {
        self.context = context
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 540),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Dynamic Notch"
        // One sheet of glass: no title bar band, and see-through so the glass chosen in Appearance shows the desktop.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isOpaque = false
        window.backgroundColor = .clear
        window.minSize = NSSize(width: 640, height: 460)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: ControlCenterView(context: context))
        window.setFrameAutosaveName("ControlCenter")
        if !window.setFrameUsingName("ControlCenter") { window.center() }
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show() {
        context.launchAtLogin.refresh()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}

private enum Pane: String, CaseIterable, Identifiable {
    case general, media, battery, accessories, lockScreen, appearance, about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .media: "Media"
        case .battery: "Battery"
        case .accessories: "Accessories"
        case .lockScreen: "Lock Screen"
        case .appearance: "Appearance"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .media: "play.fill"
        case .battery: "bolt.fill"
        case .accessories: "airpods"
        case .lockScreen: "lock.fill"
        case .appearance: "drop.halffull"
        case .about: "info.circle"
        }
    }
}

/// Sidebar selection; a class because `@State` isn't available to this build (see IntroView).
@Observable private final class Navigation {
    var pane: Pane? = .general
}

private struct ControlCenterView: View {
    let context: ControlCenterContext
    private let navigation = Navigation()

    var body: some View {
        // A plain split rather than NavigationSplitView, whose sidebar draws its own opaque material over the glass.
        HStack(spacing: 0) {
            List(selection: Bindable(navigation).pane) {
                ForEach(Pane.allCases) { pane in
                    Label(pane.title, systemImage: pane.symbol).tag(pane)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .padding(.top, 36) // under the traffic lights
            .frame(width: 200)
            Divider()
            let pane = navigation.pane ?? .general
            VStack(alignment: .leading, spacing: 0) {
                Label(pane.title, systemImage: pane.symbol)
                    .font(.system(size: 22, weight: .bold))
                    .padding(.horizontal, 28)
                    .padding(.top, 40)
                Group {
                    switch pane {
                    case .general: GeneralPane(context: context)
                    case .media: MediaPane(media: context.media)
                    case .battery: BatteryPane()
                    case .accessories: AccessoriesPane()
                    case .lockScreen: LockScreenPane(lockScreen: context.lockScreen)
                    case .appearance: AppearancePane()
                    case .about: AboutPane()
                    }
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle(pane.title)
        }
        .ignoresSafeArea(.container, edges: .top) // content runs under the transparent title bar
        .background { WindowGlass().ignoresSafeArea() }
    }
}

/// The window's backdrop, in the glass style and tint chosen in Appearance.
private struct WindowGlass: View {
    @AppStorage(Setting.glassStyle) private var style = GlassStyle.regular
    @AppStorage(Setting.glassTint) private var tint = 0.1

    var body: some View {
        Color.clear.liquidGlass(style, tint: tint, in: Rectangle())
    }
}
