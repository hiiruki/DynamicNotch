import AppKit
import CoreImage.CIFilterBuiltins

/// Full Album Art: the lock screen shows the desktop picture, and nothing can be drawn between that picture and the
/// account picture / password field, so the cover becomes the desktop picture while the Mac is locked.
/// macOS can't hand back its own wallpaper choice (the default, aerials, dynamic, shuffles) through the public API,
/// so its wallpaper store is copied before the swap and put back byte for byte on unlock.
enum LockWallpaper {
    private static let store = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/com.apple.wallpaper/Store/Index.plist")
    private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appending(path: "DynamicNotch")
    /// On disk rather than in memory, so a crash or quit while locked is undone at the next launch.
    private static let backup = folder.appending(path: "Wallpaper Store Backup.plist")

    /// Sets `cover` as the desktop picture on every screen, saving the user's wallpaper first.
    static func show(_ cover: NSImage) {
        let files = FileManager.default
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            // A second track while locked keeps the backup of the real wallpaper, not of the previous cover.
            if !files.fileExists(atPath: backup.path) { try files.copyItem(at: store, to: backup) }
            guard let png = softened(cover) else { return }
            removeCovers()
            // A new name per cover: the same URL would be taken as unchanged.
            let file = folder.appending(path: "Lock Screen Cover \(UUID().uuidString).png")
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
        guard let output = dim.outputImage, let result = CIContext().createCGImage(output, from: image.extent) else { return nil }
        return NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:])
    }

    /// Puts the saved wallpaper store back and restarts WallpaperAgent so it reads it. Does nothing if nothing was swapped.
    static func restore() {
        let files = FileManager.default
        guard files.fileExists(atPath: backup.path) else { return }
        run("/usr/bin/killall", "WallpaperAgent") // launchd starts it again; it then loads the restored store
        do {
            _ = try files.replaceItemAt(store, withItemAt: backup)
            removeCovers()
        } catch {
            NSLog("DynamicNotch: restoring the wallpaper failed, backup kept for the next launch: \(error)")
        }
    }

    private static func removeCovers() {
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
