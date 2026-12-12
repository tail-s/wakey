import AppKit
import UserNotifications
import WakeyCore

/// Whether macOS lets Wakey post notifications.
enum NotificationPermission: String {
    case notAsked, allowed, denied
}

/// Posts the "Wakey let go" notifications. Does nothing outside an app bundle
/// (`swift run`), where the notification center isn't available.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    /// The same notice is posted at most once in this many seconds.
    private let quietPeriod: TimeInterval = 10 * 60
    private var lastPosted: [SleepNotice: Date] = [:]
    private var available: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    /// Lets banners show while Wakey counts as the active app. Needed at every start, whether or not
    /// permission is asked then.
    func activate() {
        guard available else { return }
        UNUserNotificationCenter.current().delegate = self
    }

    /// Asks macOS once; later calls are answered without a prompt.
    /// - Parameter done: runs once the request is answered.
    func requestPermission(then done: @escaping @MainActor @Sendable () -> Void) {
        guard available else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in
            Task { @MainActor in done() }
        }
    }

    func readPermission(_ done: @escaping @MainActor @Sendable (NotificationPermission) -> Void) {
        guard available else { return }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let permission: NotificationPermission
            switch settings.authorizationStatus {
            case .notDetermined: permission = .notAsked
            case .denied: permission = .denied
            default: permission = .allowed
            }
            Task { @MainActor in done(permission) }
        }
    }

    /// The Notifications pane of System Settings, on Wakey's entry where macOS supports it.
    func openSettings() {
        let pane = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        let entry = Bundle.main.bundleIdentifier.map { "\(pane)?id=\($0)" } ?? pane
        for address in [entry, pane] {
            if let url = URL(string: address), NSWorkspace.shared.open(url) { return }
        }
    }

    /// Returns whether the notice went out: not outside an app bundle, and not within its quiet period.
    func post(_ notice: SleepNotice, title: String, body: String) -> Bool {
        guard available else { return false }
        let now = Date()
        if let last = lastPosted[notice], WallClock.isWithin(quietPeriod, since: last, now: now) { return false }
        lastPosted[notice] = now
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: "wakey.\(notice.rawValue)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
        return true
    }

    // Wakey is a menu bar app and counts as active, so ask macOS to show banners anyway.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }
}
