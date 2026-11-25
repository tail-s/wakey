import AppKit
import UserNotifications
import WakeyCore

/// Posts the "Wakey let go" notifications. Does nothing outside an app bundle
/// (`swift run`), where the notification center isn't available.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    /// The same notice is posted at most once in this many seconds.
    private let quietPeriod: TimeInterval = 10 * 60
    private var lastPosted: [SleepNotice: Date] = [:]
    private var available: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    func requestPermission() {
        guard available else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert]) { _, _ in }
    }

    func post(_ notice: SleepNotice, title: String, body: String) {
        guard available else { return }
        let now = Date()
        if let last = lastPosted[notice], now.timeIntervalSince(last) < quietPeriod { return }
        lastPosted[notice] = now
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: "wakey.\(notice.rawValue)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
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
