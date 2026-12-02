import AppKit
import Sparkle
import UserNotifications

/// Sparkle updates for a menu bar app. Sparkle keeps a background app's scheduled update alert behind other windows,
/// so while one is up the app shows in the Dock, and a notification says an update is ready (Sparkle's gentle reminders).
final class Updater: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate, UNUserNotificationCenterDelegate {
    private static let notificationID = "update-available"
    private lazy var controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)

    var automaticallyChecks: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    /// Call from applicationWillFinishLaunching, so a click on the notification that launched the app is delivered.
    func start() {
        UNUserNotificationCenter.current().delegate = self
        _ = controller
    }

    @objc func checkForUpdates() {
        NSApp.activate()
        controller.checkForUpdates(nil)
    }

    // MARK: Sparkle

    func updater(_ updater: SPUUpdater, willScheduleUpdateCheckAfterDelay delay: TimeInterval) {
        // Automatic checks are on, so this is the first moment a notification may be needed; macOS asks only once.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        NSApp.setActivationPolicy(.regular)
        guard !state.userInitiated else { return }
        let content = UNMutableNotificationContent()
        content.title = "Dynamic Notch \(update.displayVersionString) is available"
        content.body = "Click to see what's new and install it."
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: nil))
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.notificationID])
    }

    func standardUserDriverWillFinishUpdateSession() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.notificationID])
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: Notifications

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.notification.request.identifier == Self.notificationID {
            DispatchQueue.main.async { self.checkForUpdates() } // brings the waiting update alert to the front
        }
        completionHandler()
    }
}
