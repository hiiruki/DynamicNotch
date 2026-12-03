import AppKit
import ServiceManagement
import SwiftUI

/// UserDefaults keys behind the Control Center; `defaults` is registered at launch.
enum Setting {
    static let nowPlaying = "nowPlaying"
    static let batteryAlerts = "batteryAlerts"
    static let headphonesAlerts = "headphonesAlerts"
    static let outputAlerts = "outputAlerts"
    static let showOnLockScreen = "showOnLockScreen"
    static let lockScreenWeather = "lockScreenWeather"
    static let lockScreenArtwork = "lockScreenArtwork"
    static let glassStyle = "glassStyle"
    static let glassTint = "glassTint"
    /// Sparkle's own key, so the toggle and Sparkle agree.
    static let automaticUpdates = "SUEnableAutomaticChecks"

    static let defaults: [String: Any] = [
        nowPlaying: true, batteryAlerts: true, headphonesAlerts: true, outputAlerts: true,
        showOnLockScreen: true, lockScreenWeather: true, lockScreenArtwork: true,
        glassStyle: GlassStyle.regular.rawValue, glassTint: 0.1
    ]

    static func isOn(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }
}

enum GlassStyle: String, CaseIterable, Identifiable {
    case regular, clear, frosted

    var id: Self { self }
    var title: String { rawValue.capitalized }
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
    case general, media, battery, accessories, lockScreen, appearance

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .media: "Media"
        case .battery: "Battery"
        case .accessories: "Accessories"
        case .lockScreen: "Lock Screen"
        case .appearance: "Appearance"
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

/// A switch with a caption under its label.
private struct SettingToggle: View {
    let title: String
    let detail: String
    let isOn: Binding<Bool>

    var body: some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.switch)
    }
}

private struct GeneralPane: View {
    let context: ControlCenterContext
    @AppStorage(Setting.automaticUpdates) private var automaticUpdates = true

    var body: some View {
        let login = context.launchAtLogin
        Form {
            Section("Startup") {
                SettingToggle(
                    title: "Launch at Login", detail: "Start Dynamic Notch when you log in.",
                    isOn: Binding(get: { login.isEnabled }, set: { login.set($0) })
                )
            }
            Section("Updates") {
                SettingToggle(title: "Check Automatically", detail: "Look for a new version once a day.", isOn: $automaticUpdates)
                    .onChange(of: automaticUpdates) { _, enabled in context.updater.automaticallyChecks = enabled }
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                Button("Check for Updates…") { context.updater.checkForUpdates() }
            }
        }
    }
}

private struct MediaPane: View {
    let media: MediaController
    @AppStorage(Setting.nowPlaying) private var nowPlaying = true

    var body: some View {
        Form {
            Section {
                SettingToggle(
                    title: "Now Playing",
                    detail: "Spotify or Music beside the notch, and the player when you hover. Off also stops the sound bars' audio tap.",
                    isOn: $nowPlaying
                )
                .onChange(of: nowPlaying) { media.refreshAll() }
            }
        }
    }
}

private struct BatteryPane: View {
    @AppStorage(Setting.batteryAlerts) private var batteryAlerts = true

    var body: some View {
        Form {
            Section {
                SettingToggle(
                    title: "Charging and Low Battery",
                    detail: "Show the charge when you plug in or unplug, and a warning at 20% and 10%.",
                    isOn: $batteryAlerts
                )
            }
        }
    }
}

private struct AccessoriesPane: View {
    @AppStorage(Setting.headphonesAlerts) private var headphonesAlerts = true
    @AppStorage(Setting.outputAlerts) private var outputAlerts = true

    var body: some View {
        Form {
            Section {
                SettingToggle(
                    title: "Headphones Battery", detail: "Show the battery when AirPods or other Bluetooth headphones connect.",
                    isOn: $headphonesAlerts
                )
                SettingToggle(
                    title: "Audio Output", detail: "Show which device is playing when the output switches.", isOn: $outputAlerts
                )
            }
        }
    }
}

private struct LockScreenPane: View {
    let lockScreen: LockScreen
    @AppStorage(Setting.showOnLockScreen) private var enabled = true
    @AppStorage(Setting.lockScreenWeather) private var weather = true
    @AppStorage(Setting.lockScreenArtwork) private var artwork = true

    var body: some View {
        Form {
            Section {
                SettingToggle(
                    title: "Show on Lock Screen", detail: "Battery under the clock, and the player above the password field.",
                    isOn: $enabled
                )
                SettingToggle(title: "Weather", detail: "Current weather at your location, from Open-Meteo.", isOn: $weather)
                    .disabled(!enabled)
                SettingToggle(
                    title: "Full Album Art",
                    detail: "While music plays, the cover becomes the lock screen wallpaper and sits large above the player. "
                        + "Your wallpaper is back when you unlock.",
                    isOn: $artwork
                )
                .disabled(!enabled)
            }
            .onChange(of: enabled) { lockScreen.refreshWeather() }
            .onChange(of: weather) { lockScreen.refreshWeather() }
        }
    }
}

private struct AppearancePane: View {
    @AppStorage(Setting.glassStyle) private var style = GlassStyle.regular
    @AppStorage(Setting.glassTint) private var tint = 0.1

    var body: some View {
        Form {
            Section {
                Picker("Style", selection: $style) {
                    ForEach(GlassStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Tint") {
                    HStack(spacing: 12) {
                        Slider(value: $tint, in: 0...0.6).frame(width: 180)
                        Text(tint, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                }
                GlassPreview(style: style, tint: tint)
            } header: {
                Text("Liquid Glass")
            } footer: {
                Text("Used by this window and the lock screen player. Frosted is the look before macOS 26.")
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// The player card's glass over a colourful backdrop, so style and tint changes show without locking the Mac.
private struct GlassPreview: View {
    let style: GlassStyle
    let tint: Double

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        ZStack {
            LinearGradient(colors: [.orange, .pink, .purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: 10) {
                Image(systemName: "music.note").font(.system(size: 20))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Song Title").font(.system(size: 13, weight: .semibold))
                    Text("Artist").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                Image(systemName: "pause.fill")
            }
            .foregroundStyle(.white)
            .padding(16)
            .frame(width: 260)
            .liquidGlass(style, tint: tint, in: shape)
        }
        .frame(height: 130)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
