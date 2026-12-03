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

    /// Sets `cover` as the desktop picture on every screen, saving the user's wallpaper first.
    static func show(_ cover: NSImage) {
        let files = Files.system
        do {
            try backUp(files)
            guard let png = softened(cover) else { return }
            removeCovers(in: files.folder)
            // A new name per cover: the same URL would be taken as unchanged.
            let file = files.folder.appending(path: "Lock Screen Cover \(UUID().uuidString).png")
            try png.write(to: file)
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
        let files = Files.system
        guard FileManager.default.fileExists(atPath: files.backup.path) else { return }
        run("/usr/bin/killall", "-STOP", "WallpaperAgent")
        do {
            try putBack(files)
        } catch {
            NSLog("DynamicNotch: restoring the wallpaper failed, backup kept for the next launch: \(error)")
        }
        run("/usr/bin/killall", "-KILL", "WallpaperAgent")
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
        removeCovers(in: files.folder)
    }

    /// The cover blurred and dimmed a little, so it stays a backdrop behind the clock and the sharp cover above the player.
    private static func softened(_ cover: NSImage) -> Data? {
        guard let source = cover.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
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

    private static func removeCovers(in folder: URL) {
        let covers = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in covers where file.lastPathComponent.hasPrefix("Lock Screen Cover") { try? FileManager.default.removeItem(at: file) }
    }

    private static func run(_ path: String, _ arguments: String...) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try? process.run()
        process.waitUntilExit()
    }
}
