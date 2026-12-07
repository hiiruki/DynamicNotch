import AppKit
import CoreImage.CIFilterBuiltins

/// Full Album Art: the lock screen shows the desktop picture, and nothing can be drawn between that picture and the
/// account picture / password field, so the cover becomes the desktop picture while the Mac is locked.
/// macOS can't hand back its own wallpaper choice (the default, aerials, dynamic, shuffles) through the public API,
/// so its wallpaper store is copied before the swap and put back byte for byte on unlock.
enum LockWallpaper {
    /// Where the wallpaper store and the app's copies live; tests point it at a temporary folder.
    struct Files {
        var store: URL
        var folder: URL
        /// On disk rather than in memory, so a crash or quit while locked is undone at the next launch.
        var backup: URL { folder.appending(path: "Wallpaper Store Backup.plist") }

        static let system = Self(
            store: FileManager.default.homeDirectoryForCurrentUser
                .appending(path: "Library/Application Support/com.apple.wallpaper/Store/Index.plist"),
            folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "DynamicNotch")
        )
    }

    /// Made once: a CIContext is expensive, and a cover is softened on every track change while locked.
    private static let context = CIContext()
    /// Blurring and encoding a cover takes up to ~150 ms (the first time), so it runs off the main thread.
    private static let queue = DispatchQueue(label: "DynamicNotch.wallpaper", qos: .userInitiated)
    /// Bumped on the main thread by every show and restore, so a cover still being softened in the background
    /// is dropped if the Mac was unlocked, or the track changed again, in the meantime.
    private static var generation = 0

    /// Sets `cover` as the desktop picture on every screen, saving the user's wallpaper first. Call on the main thread.
    static func show(_ cover: NSImage) {
        generation += 1
        guard let source = cover.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let current = generation, folder = Files.system.folder
        queue.async {
            guard let png = softened(source) else { return }
            // A new name per cover: the same URL would be taken as unchanged.
            let file = folder.appending(path: "Lock Screen Cover \(UUID().uuidString).png")
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try png.write(to: file)
            } catch {
                return NSLog("DynamicNotch: lock screen cover failed: \(error)")
            }
            DispatchQueue.main.async { apply(file, generation: current) }
        }
    }

    private static func apply(_ file: URL, generation current: Int) {
        guard current == generation else {
            try? FileManager.default.removeItem(at: file) // superseded while it was being softened
            return
        }
        let files = Files.system
        do {
            try backUp(files)
            removeCovers(in: files.folder, except: file)
            let fill: [NSWorkspace.DesktopImageOptionKey: Any] = [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true
            ]
            for screen in NSScreen.screens { try NSWorkspace.shared.setDesktopImageURL(file, for: screen, options: fill) }
        } catch {
            NSLog("DynamicNotch: lock screen cover failed: \(error)")
            restore()
        }
    }

    /// Puts the saved wallpaper store back and restarts WallpaperAgent so it reads it. Does nothing if nothing was swapped.
    /// The agent rewrites the store from memory (at every lock and unlock) and launchd relaunches it the moment it dies,
    /// so killing it first let the new agent load the cover before the store was back, then write the cover over it.
    /// Frozen, it can neither write nor be replaced; killed outright, it can't flush on the way out.
    static func restore() {
        generation += 1
        let files = Files.system
        guard FileManager.default.fileExists(atPath: files.backup.path) else { return }
        signalAgent(SIGSTOP)
        do {
            try putBack(files)
        } catch {
            NSLog("DynamicNotch: restoring the wallpaper failed, backup kept for the next launch: \(error)")
        }
        signalAgent(SIGKILL)
    }

    /// At launch, a backup means the app died while locked. It's put back only while a cover is still the wallpaper:
    /// if the wallpaper was changed since, the backup is stale and putting it back would undo that choice.
    static func recoverAtLaunch() {
        signalAgent(SIGCONT) // dying between restore's SIGSTOP and SIGKILL leaves it frozen
        let files = Files.system
        guard FileManager.default.fileExists(atPath: files.backup.path) else { return }
        let wallpapers = NSScreen.screens.compactMap { NSWorkspace.shared.desktopImageURL(for: $0) }
        if wallpapers.isEmpty || wallpapers.contains(where: isCover) { restore() } else { discardBackup(files) }
    }

    static func isCover(_ file: URL) -> Bool { file.lastPathComponent.hasPrefix("Lock Screen Cover") }

    /// Forgets a stale backup and its covers, leaving the wallpaper store alone.
    static func discardBackup(_ files: Files) {
        try? FileManager.default.removeItem(at: files.backup)
        removeCovers(in: files.folder, except: nil)
    }

    /// Copies the store aside, unless a copy is already there: a second track while locked must keep
    /// the backup of the real wallpaper, not of the previous cover.
    static func backUp(_ files: Files) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: files.folder, withIntermediateDirectories: true)
        if !manager.fileExists(atPath: files.backup.path) { try manager.copyItem(at: files.store, to: files.backup) }
    }

    /// Moves the backup over the store and deletes the cover images.
    static func putBack(_ files: Files) throws {
        _ = try FileManager.default.replaceItemAt(files.store, withItemAt: files.backup)
        removeCovers(in: files.folder, except: nil)
    }

    /// The cover blurred and dimmed a little, so it stays a backdrop behind the clock and the sharp cover above the player.
    private static func softened(_ source: CGImage) -> Data? {
        let image = CIImage(cgImage: source)
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = image.clampedToExtent() // no fade to transparent at the edges
        blur.radius = Float(image.extent.width) * 0.015 // ~20 pt once stretched over the screen
        let dim = CIFilter.exposureAdjust()
        dim.inputImage = blur.outputImage
        dim.ev = -0.4
        guard let output = dim.outputImage, let result = context.createCGImage(output, from: image.extent) else { return nil }
        return NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:])
    }

    private static func removeCovers(in folder: URL, except kept: URL?) {
        let covers = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in covers where isCover(file) && file.lastPathComponent != kept?.lastPathComponent {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Signals WallpaperAgent directly: running `killall` took ~70 ms a time on the main thread, twice per unlock.
    /// Looked up by process name at the moment of the call, since launchd relaunches it under a new pid after each kill.
    private static func signalAgent(_ signal: Int32) {
        for pid in pids(named: "WallpaperAgent") { kill(pid, signal) } // another user's agent refuses: EPERM
    }

    static func pids(named name: String) -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: 8192)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var buffer = [CChar](repeating: 0, count: 64)
        return pids.prefix(max(count, 0)).filter { pid in
            proc_name(pid, &buffer, UInt32(buffer.count)) > 0 && String(cString: buffer) == name
        }
    }
}
