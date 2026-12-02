import AppKit
import ServiceManagement
import SwiftUI

/// Lets the media buttons react to the first click even though the panel never becomes key.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = NotchModel()
    private lazy var media = MediaController(model: model)
    private lazy var timers = TimerController(model: model) { [weak self] in self?.show(.timerDone) }
    /// Horizontal trackpad distance in the current gesture, and whether it already switched activity.
    private var swipe: (distance: CGFloat, done: Bool) = (0, false)
    private var power: PowerMonitor?
    private var headphones: HeadphonesMonitor?
    private var statusItem: NSStatusItem?
    private var hoverTimer: Timer?
    private var screen: NSScreen?
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let launchAtLoginItem = NSMenuItem(
        title: "Launch at Login", action: #selector(AppDelegate.toggleLaunchAtLogin), keyEquivalent: ""
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3) // above the menu bar
        panel.collectionBehavior = [.stationary, .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = FirstMouseHostingView(rootView: IslandView(model: model, media: media, timers: timers))
        layout()
        panel.orderFrontRegardless()

        let screensChanged = NSApplication.didChangeScreenParametersNotification
        NotificationCenter.default.addObserver(forName: screensChanged, object: nil, queue: .main) { [weak self] _ in
            self?.layout()
        }
        // Mouse-moved monitoring needs no permission; it only fires while the cursor is over other apps.
        NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.updateHover() }
        // Two-finger horizontal swipe on the expanded island switches ongoing activities, like the iPhone.
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.handleSwipe(event)
            return event
        }

        power = PowerMonitor { [weak self] activity in self?.show(activity) }
        headphones = HeadphonesMonitor { [weak self] name, battery in self?.show(.headphones(name: name, battery: battery)) }

        enableLaunchAtLoginOnFirstRun()
        makeStatusItem()
    }

    private func makeStatusItem() {
        let timerMenu = NSMenu()
        for minutes in [1, 3, 5, 10, 15, 25, 30, 60] {
            let item = NSMenuItem(title: "\(minutes) min", action: #selector(startTimer(_:)), keyEquivalent: "")
            item.target = self
            item.tag = minutes
            timerMenu.addItem(item)
        }
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Start Timer", action: nil, keyEquivalent: "").submenu = timerMenu
        launchAtLoginItem.target = self
        menu.addItem(launchAtLoginItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Dynamic Notch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Dynamic Notch")
        item.menu = menu
        statusItem = item
    }

    @objc private func startTimer(_ sender: NSMenuItem) {
        timers.start(minutes: sender.tag)
    }

    private func handleSwipe(_ event: NSEvent) {
        guard model.hovering, event.momentumPhase.isEmpty else { return }
        if event.phase == .began { swipe = (0, false) }
        guard !swipe.done else { return }
        swipe.distance += event.scrollingDeltaX
        if abs(swipe.distance) > 40 {
            model.showNext()
            // One switch per trackpad gesture; phase-less mouse wheels just start over.
            swipe = (0, !event.phase.isEmpty)
        }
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
