import AppKit
import SwiftUI

/// Lets the media buttons react to the first click even though the panel never becomes key.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    required init(rootView: Content) {
        super.init(rootView: rootView)
        // The panels keep fixed frames, so skip re-measuring the SwiftUI tree for Auto Layout on every frame the sound bars draw.
        sizingOptions = []
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unused") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Calls `entered` when the cursor comes onto it, whichever app is active.
final class HoverZoneView: NSView {
    var entered: () -> Void = {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { entered() }
}

extension NSScreen {
    /// The screen with the notch, else the main one.
    static var builtIn: NSScreen? { screens.first { $0.safeAreaInsets.top > 0 } ?? main }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = NotchModel()
    private lazy var media = MediaController(model: model)
    private var power: PowerMonitor?
    private var lockScreen: LockScreen?
    private var headphones: HeadphonesMonitor?
    private var output: AudioOutputMonitor?
    private var privacy: PrivacyMonitor?
    /// What the privacy monitor last reported, kept so the Control Center toggle can show or hide it at once.
    private var privacyInUse: PrivacyIndicator?
    private var statusItem: NSStatusItem?
    private var hoverTimer: Timer?
    private var screen: NSScreen?
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    /// Invisible window under the island that reports the cursor arriving. A global mouse-moved monitor woke the app
    /// on every mouse move anywhere (~3.5% CPU while the mouse moved), and got nothing while Dynamic Notch was frontmost.
    private let hoverZone = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let launchAtLogin = LaunchAtLogin()
    private var controlCenter: ControlCenterWindowController?
    private let updater = Updater()

    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: Setting.defaults)
        NSApp.mainMenu = makeMainMenu()
        updater.start()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3) // above the menu bar
        panel.collectionBehavior = [.stationary, .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = FirstMouseHostingView(rootView: IslandView(model: model, media: media))
        layout()
        hoverZone.isOpaque = false
        hoverZone.backgroundColor = .black.withAlphaComponent(0.01) // fully clear pixels would let the mouse through
        hoverZone.hasShadow = false
        hoverZone.hidesOnDeactivate = false
        hoverZone.sharingType = .none
        hoverZone.level = panel.level
        hoverZone.collectionBehavior = panel.collectionBehavior
        let zone = HoverZoneView()
        zone.entered = { [weak self] in self?.updateHover() }
        hoverZone.contentView = zone
        hoverZone.orderFrontRegardless()
        panel.orderFrontRegardless() // above the hover zone, so the open player gets the clicks
        followIsland()

        let screensChanged = NSApplication.didChangeScreenParametersNotification
        NotificationCenter.default.addObserver(forName: screensChanged, object: nil, queue: .main) { [weak self] _ in
            self?.layout()
        }

        let power = PowerMonitor { [weak self] activity in
            if Setting.isOn(Setting.batteryAlerts) { self?.show(activity) }
        }
        self.power = power
        let lockScreen = LockScreen(model: model, media: media, power: power)
        self.lockScreen = lockScreen
        startAlerts()
        enableLaunchAtLoginOnFirstRun()
        showIntroIfNew()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.menuBarIcon
        item.menu = makeStatusMenu()
        statusItem = item
        showStatusItemIfOn()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.showStatusItemIfOn()
            self?.showPrivacyIfOn()
        }
        controlCenter = ControlCenterWindowController(
            context: ControlCenterContext(launchAtLogin: launchAtLogin, updater: updater, media: media, lockScreen: lockScreen)
        )
        if !launchedAtLogin { showControlCenter() }
    }

    /// Headphones, audio output, camera and microphone, song changes and Low Power Mode.
    private func startAlerts() {
        headphones = HeadphonesMonitor { [weak self] name, battery in
            if Setting.isOn(Setting.headphonesAlerts) { self?.show(.headphones(name: name, battery: battery)) }
        }
        output = AudioOutputMonitor { [weak self] device in self?.outputChanged(device) }
        privacy = PrivacyMonitor { [weak self] indicator in
            self?.privacyInUse = indicator
            self?.showPrivacyIfOn()
        }
        media.onNewTrack = { [weak self] track in
            if Setting.isOn(Setting.songChangeAlerts) { self?.show(.trackChanged(title: track.title, artist: track.artist)) }
        }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            if Setting.isOn(Setting.batteryAlerts) { self?.show(.lowPowerMode(enabled: ProcessInfo.processInfo.isLowPowerModeEnabled)) }
        }
    }

    /// Like the iPhone, screenshots and recordings leave the island out unless it's showing something:
    /// idle, it's only a black stand-in for the notch. The hover zone keeps to the island's size.
    private func followIsland() {
        let (idle, size) = withObservationTracking {
            (model.mode == .idle && model.privacy == nil, model.size) // the camera/microphone dot is something to show
        } onChange: { [weak self] in
            DispatchQueue.main.async { self?.followIsland() }
        }
        panel.sharingType = idle ? .none : .readOnly
        guard let screen else { return }
        hoverZone.setFrame(topCentered(size, on: screen).insetBy(dx: -4, dy: -4), display: false)
        // A cursor already resting there when the island appears or grows never "enters" it.
        if hoverZone.frame.contains(NSEvent.mouseLocation) { updateHover() }
    }

    /// Login items start in the background; opening the app any other way (Finder, Dock, Spotlight) shows the window.
    private var launchedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    /// Clicking the Dock icon while no window is open.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showControlCenter()
        return true
    }

    @objc private func showControlCenter() {
        controlCenter?.show()
    }

    /// The hello intro, once after an install and once after each update.
    private func showIntroIfNew() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let seen = UserDefaults.standard.string(forKey: "introSeenVersion")
        guard seen != version else { return }
        // Marked seen now, so quitting without clicking Get Started doesn't show it again.
        UserDefaults.standard.set(version, forKey: "introSeenVersion")
        let subtitle = seen == nil ? "Welcome to Dynamic Notch" : "Updated to version \(version)"
        // A beat after launch, so the island visibly springs open.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.model.intro = subtitle }
    }

    private func showPrivacyIfOn() {
        let shown = Setting.isOn(Setting.privacyIndicators) ? privacyInUse : nil
        if model.privacy != shown { model.privacy = shown }
    }

    private func showStatusItemIfOn() {
        let shown = Setting.isOn(Setting.showInMenuBar)
        if statusItem?.isVisible != shown { statusItem?.isVisible = shown }
    }

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Dynamic Notch…", action: #selector(showControlCenter), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "About Dynamic Notch", action: #selector(showAbout), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Check for Updates…", action: #selector(Updater.checkForUpdates), keyEquivalent: "").target = updater
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Dynamic Notch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    /// The menu bar's app and Window menus, now that the app is a regular one with a window.
    private func makeMainMenu() -> NSMenu {
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Dynamic Notch", action: #selector(showAbout), keyEquivalent: "").target = self
        appMenu.addItem(withTitle: "Check for Updates…", action: #selector(Updater.checkForUpdates), keyEquivalent: "").target = updater
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(showControlCenter), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Dynamic Notch", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Dynamic Notch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = windowMenu
        let main = NSMenu()
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = appMenu
        main.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = windowMenu
        return main
    }

    @objc private func showAbout() {
        NSApp.activate() // opened from the status menu, the app may not be active and the panel would open behind
        NSApp.orderFrontStandardAboutPanel(options: [.credits: Self.aboutCredits])
    }

    /// Links under the About panel's copyright line (which comes from NSHumanReadableCopyright).
    private static let aboutCredits: NSAttributedString = {
        let text = "hiiruki.moe\ngithub.com/hiiruki/DynamicNotch"
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        let credits = NSMutableAttributedString(
            string: text, attributes: [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .paragraphStyle: centered]
        )
        for host in text.split(separator: "\n") {
            credits.addAttribute(.link, value: "https://\(host)", range: (text as NSString).range(of: String(host)))
        }
        return credits
    }()

    /// Menu bar glyph: a display outline with the notch. A template image, so it follows light and dark menu bars.
    private static let menuBarIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let display = NSBezierPath(roundedRect: NSRect(x: 1.75, y: 3.75, width: 14.5, height: 10.5), xRadius: 2.5, yRadius: 2.5)
            display.lineWidth = 1.5
            display.stroke()
            NSBezierPath(roundedRect: NSRect(x: 6.5, y: 10.5, width: 5, height: 4), xRadius: 1.2, yRadius: 1.2).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Dynamic Notch"
        return image
    }()

    private func outputChanged(_ device: AudioOutputMonitor.Device) {
        media.meter.outputChanged()
        guard Setting.isOn(Setting.outputAlerts) else { return }
        // The banner usually comes first; the battery alert for the same device follows ~2 s later and replaces it.
        // If that battery alert is already up, keep it rather than covering it with the name.
        if case .headphones(let name, _) = model.activity, name == device.name { return }
        show(.outputDevice(name: device.name, symbol: audioDeviceSymbol(name: device.name, transport: device.transport)))
    }

    /// Shows a live activity for a few seconds; a newer one replaces it, and only the latest clears itself.
    private func show(_ activity: LiveActivity) {
        model.activity = activity
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            if self?.model.activity == activity { self?.model.activity = nil }
        }
    }

    /// On by default, but only once: afterwards the Control Center toggle (or System Settings) decides.
    private func enableLaunchAtLoginOnFirstRun() {
        let key = "didSetUpLaunchAtLogin"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        launchAtLogin.set(true)
    }

    private func layout() {
        guard let screen = NSScreen.builtIn else { return }
        self.screen = screen
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            model.notchSize = CGSize(width: screen.frame.width - left.width - right.width, height: screen.safeAreaInsets.top)
        } else {
            // shortcut: no hardware notch (clamshell / external only) draws a fake notch in the menu bar; add a non-notch layout if that matters.
            model.notchSize = CGSize(width: 185, height: NSStatusBar.system.thickness)
        }
        // Fixed panel big enough for the expanded island or the intro plus shadow; SwiftUI animates the island inside it.
        let size = CGSize(width: 560, height: model.notchSize.height + 200)
        panel.setFrame(topCentered(size, on: screen), display: true)
    }

    /// Rect of `size`, centered horizontally and flush with the top edge of `screen`.
    private func topCentered(_ size: CGSize, on screen: NSScreen) -> CGRect {
        CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height)
    }

    private func updateHover() {
        guard let screen else { return }
        let island = topCentered(model.size, on: screen)
        let inside = island.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation)
        guard inside != model.hovering else { return }
        model.hovering = inside
        panel.ignoresMouseEvents = !inside
        hoverTimer?.invalidate()
        if inside {
            // While the panel takes the mouse, poll until the cursor leaves.
            hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.updateHover() }
            hoverTimer?.tolerance = 0.05 // lets macOS batch the wake-ups
            // Resync the progress bar only when it may have drifted: each read is a ~150 ms round trip that wakes the player.
            if let track = model.track, Date().timeIntervalSince(track.fetchedAt) > 30 { media.refresh(track.app) }
        } else {
            model.scrubbing = nil // the player collapsed mid-drag, so the gesture never ended
        }
    }
}

/// Only used on the main thread; observation's `onChange` hops back to it before touching anything.
extension AppDelegate: @unchecked Sendable {}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
