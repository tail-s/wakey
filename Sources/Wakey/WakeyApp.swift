import AppKit
import SwiftUI
import WakeyCore

@main
enum Main {
    @MainActor
    static func main() {
        switch LaunchCommand.parse(Array(CommandLine.arguments.dropFirst())) {
        case .help:
            print(LaunchCommand.usage)
        case .version:
            print("Wakey \(AppModel.version) (build \(AppModel.build))")
        case .invalid(let problem):
            FileHandle.standardError.write(Data("Wakey: \(problem)\n\n\(LaunchCommand.usage)\n".utf8))
            exit(2)
        case .status:
            // Prints what Wakey detects and decides, without changing anything.
            _ = NSApplication.shared
            let model = AppModel(applyEffects: false)
            model.sampleNow()
            print(model.statusReport)
        case .snapshot(let directory):
            Snapshot.run(directory: directory)
        case .app:
            // Another copy runs already (one on a disk image, say): it stays in charge, and this one
            // leaves before it touches power settings or lid mode, unless that copy goes away.
            if let other = OtherInstances.running().first, !OtherInstances.makesWay(other) { return }
            WakeyApp.main()
        }
    }
}

/// Other Wakey apps of this user that are up: not this process, not one that has quit, and not a
/// `--status` or `--snapshot` run, which never finish launching. When in doubt, Wakey starts.
enum OtherInstances {
    /// This copy started in place of one that was running: an existing install, even with nothing saved.
    @MainActor private(set) static var tookOver = false

    @MainActor
    static func running() -> [NSRunningApplication] {
        guard let identifier = Bundle.main.bundleIdentifier else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier).filter {
            $0.processIdentifier != me && !$0.isTerminated && $0.isFinishedLaunching
        }
    }

    /// Whether `app` goes away, so that this copy may start after all: it was quitting anyway, or it
    /// is an older version (see `RunningCopy`) that the user chose to replace. Otherwise it is opened
    /// again and stays in charge. When it had quit before macOS could open it again, macOS starts a
    /// new copy for that request, and the new copy is in charge.
    @MainActor
    static func makesWay(_ app: NSRunningApplication) -> Bool {
        let gone: Bool
        if isOlder(app) {
            gone = replace(app)
        } else {
            let opened = reopen(app)
            let own = ProcessInfo.processInfo.processIdentifier
            if RunningCopy.anotherCopyOpened(opened: opened, running: app.processIdentifier, own: own) { return false }
            // A copy that is quitting (turning lid mode off can take two seconds) ignores the reopen.
            gone = waitForExit(app, timeout: 3)
        }
        tookOver = gone
        return gone
    }

    private static func isOlder(_ app: NSRunningApplication) -> Bool {
        let info = app.bundleURL.flatMap { NSDictionary(contentsOf: $0.appendingPathComponent("Contents/Info.plist")) }
        return RunningCopy.isOlder(
            build: info?["CFBundleVersion"] as? String,
            ownBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
            executableChanged: app.executableURL.flatMap(statusChangeTime),
            launched: app.launchDate
        )
    }

    /// When the file was last written or replaced. Unlike its modification date, a copy can't carry it over.
    private static func statusChangeTime(_ url: URL) -> Date? {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        let time = info.st_ctimespec
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000)
    }

    /// Asks whether to quit the other version and open this one, and quits it only when the user says
    /// so. The alert is shown by macOS, since AppKit doesn't run in this process yet. This copy also
    /// starts when the user quits the other one from its menu instead.
    @MainActor
    private static func replace(_ app: NSRunningApplication) -> Bool {
        let language = AppModel.savedLanguage
        var content: [String: Any] = [
            kCFUserNotificationAlertHeaderKey as String: L10n.string(.otherVersionTitle, language),
            kCFUserNotificationAlertMessageKey as String: L10n.string(.otherVersionMessage, language),
            kCFUserNotificationDefaultButtonTitleKey as String: L10n.string(.otherVersionReplace, language),
            kCFUserNotificationAlternateButtonTitleKey as String: L10n.string(.cancel, language)
        ]
        if let icon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") {
            content[kCFUserNotificationIconURLKey as String] = icon
        }
        var error: Int32 = 0
        guard let alert = CFUserNotificationCreate(nil, 0, kCFUserNotificationNoteAlertLevel, &error, content as CFDictionary) else {
            return false
        }
        defer { CFUserNotificationCancel(alert) }
        var response: CFOptionFlags = 0
        while true {
            let result = CFUserNotificationReceiveResponse(alert, 0.25, &response)
            if result == 0 { break }
            guard result == MACH_RCV_TIMED_OUT else { return false }
            if hasExited(app) { return true }
        }
        guard response & 0x3 == kCFUserNotificationDefaultResponse else { return false }
        app.terminate()
        return waitForExit(app, timeout: 5)
    }

    /// Whether the app's process ended within `timeout` seconds. Asked of the process itself: an
    /// `NSRunningApplication` only learns of it on a running run loop, and none runs here yet.
    private static func waitForExit(_ app: NSRunningApplication, timeout: TimeInterval) -> Bool {
        let deadline = DispatchTime.now() + timeout
        while !hasExited(app) {
            guard DispatchTime.now() < deadline else { return false }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return true
    }

    private static func hasExited(_ app: NSRunningApplication) -> Bool {
        kill(app.processIdentifier, 0) != 0 && errno == ESRCH
    }

    /// Opens the running copy again, as Finder does, so it shows its Settings (see
    /// `applicationShouldHandleReopen`): opening Wakey must not look as if nothing happened.
    /// Waits a moment for the request to go out, since this process ends right after, and returns
    /// the process macOS opened. If the copy had quit by then, that is a new copy macOS started.
    private static func reopen(_ app: NSRunningApplication) -> pid_t? {
        guard let url = app.bundleURL else { return nil }
        let sent = DispatchSemaphore(value: 0)
        let opened = OpenedProcess()
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { running, _ in
            opened.set(running?.processIdentifier)
            sent.signal()
        }
        _ = sent.wait(timeout: .now() + 3)
        return opened.value
    }

    /// The answer of `reopen`'s request, which arrives on another thread.
    private final class OpenedProcess: @unchecked Sendable {
        private let lock = NSLock()
        private var pid: pid_t?

        var value: pid_t? { lock.withLock { pid } }
        func set(_ pid: pid_t?) { lock.withLock { self.pid = pid } }
    }
}

struct WakeyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuPanel()
                .environmentObject(model)
                .preferredColorScheme(model.colorScheme)
        } label: {
            // The description is set on the image and the view: neither is documented to reach the status item.
            Image(nsImage: MenuBarIcon.image(
                presence: model.presence, lidMode: model.decision.lidMode, text: model.menuBarText,
                description: model.menuBarAccessibilityLabel
            ))
            .accessibilityLabel(model.menuBarAccessibilityLabel)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppModel.shared.start()
    }

    /// Opening Wakey again from Finder or Spotlight shows Settings: with no Dock icon and a full
    /// menu bar, nothing else would show that Wakey runs.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppModel.shared.openSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.shutdown()
    }
}
