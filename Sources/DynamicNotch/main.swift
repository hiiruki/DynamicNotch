import AppKit
import ServiceManagement
import Sparkle
import SwiftUI

/// Lets the media buttons react to the first click even though the panel never becomes key.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, SPUStandardUserDriverDelegate {
    private let model = NotchModel()
    private lazy var media = MediaController(model: model)
    private var power: PowerMonitor?
    private var headphones: HeadphonesMonitor?
    private var output: AudioOutputMonitor?
    private var statusItem: NSStatusItem?
    private var hoverTimer: Timer?
    private var screen: NSScreen?
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let launchAtLoginItem = NSMenuItem(
        title: "Launch at Login", action: #selector(AppDelegate.toggleLaunchAtLogin), keyEquivalent: ""
    )
    private let automaticUpdatesItem = NSMenuItem(
        title: "Automatically Check for Updates", action: #selector(AppDelegate.toggleAutomaticUpdates), keyEquivalent: ""
    )
    private lazy var updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)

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
        panel.orderFrontRegardless()

        let screensChanged = NSApplication.didChangeScreenParametersNotification
        NotificationCenter.default.addObserver(forName: screensChanged, object: nil, queue: .main) { [weak self] _ in
            self?.layout()
        }
        // Mouse-moved monitoring needs no permission; it only fires while the cursor is over other apps.
        NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.updateHover() }

        power = PowerMonitor { [weak self] activity in self?.show(activity) }
        headphones = HeadphonesMonitor { [weak self] name, battery in self?.show(.headphones(name: name, battery: battery)) }
        output = AudioOutputMonitor { [weak self] device in self?.outputChanged(device) }

        enableLaunchAtLoginOnFirstRun()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.menuBarIcon
        item.menu = makeMenu()
        statusItem = item
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        let about = menu.addItem(withTitle: "About Dynamic Notch", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        let check = menu.addItem(
            withTitle: "Check for Updates…", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: ""
        )
        check.target = updater
        menu.addItem(.separator())
        launchAtLoginItem.target = self
        menu.addItem(launchAtLoginItem)
        automaticUpdatesItem.target = self
        menu.addItem(automaticUpdatesItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Dynamic Notch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func showAbout() {
        NSApp.activate() // a menu bar app isn't active, so the panel would open behind other windows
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

    @objc private func toggleAutomaticUpdates() {
        updater.updater.automaticallyChecksForUpdates.toggle()
    }

    // Sparkle keeps a background app's scheduled update alert behind other windows; a Dock icon while it is up
    // makes it findable (Sparkle's gentle reminder for dockless apps).
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        NSApp.setActivationPolicy(.regular)
    }

    func standardUserDriverWillFinishUpdateSession() {
        NSApp.setActivationPolicy(.accessory)
    }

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

    func menuNeedsUpdate(_ menu: NSMenu) {
        // Read live: the user can also flip it in System Settings › General › Login Items.
        launchAtLoginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        automaticUpdatesItem.state = updater.updater.automaticallyChecksForUpdates ? .on : .off
    }

    /// On by default, but only once: afterwards the menu toggle (or System Settings) decides.
    private func enableLaunchAtLoginOnFirstRun() {
        let key = "didSetUpLaunchAtLogin"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        setLaunchAtLogin(true)
    }

    @objc private func toggleLaunchAtLogin() {
        setLaunchAtLogin(SMAppService.mainApp.status != .enabled)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("DynamicNotch: launch at login \(enabled ? "enable" : "disable") failed: \(error)")
        }
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    private func layout() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
        self.screen = screen
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            model.notchSize = CGSize(width: screen.frame.width - left.width - right.width, height: screen.safeAreaInsets.top)
        } else {
            // shortcut: no hardware notch (clamshell / external only) draws a fake notch in the menu bar; add a non-notch layout if that matters.
            model.notchSize = CGSize(width: 185, height: NSStatusBar.system.thickness)
        }
        // Fixed panel big enough for the expanded island plus shadow; SwiftUI animates the island inside it.
        let size = CGSize(width: 560, height: model.notchSize.height + 180)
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
            // While the panel takes the mouse, the global monitor goes quiet: poll until the cursor leaves.
            hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.updateHover() }
            if let app = model.track?.app { media.refresh(app) } // resync the progress bar
        } else {
            model.scrubbing = nil // the player collapsed mid-drag, so the gesture never ended
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
