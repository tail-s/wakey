import AppKit
import SwiftUI
import WakeyCore

/// Shown once, on the first launch of a new install: where Wakey lives, and the optional steps that
/// make it dependable. Each row uses the same controls as Settings.
struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel
    var done: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            header
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    launchAtLoginRow
                    if model.system.hasLid {
                        Divider()
                        helperRow
                    }
                    if model.claudeCodeFound {
                        Divider()
                        hooksRow
                    }
                    Divider()
                    notificationsRow
                    if model.system.hasBattery {
                        Divider()
                        batteryRow
                    }
                }
                .padding(6)
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Caption(model.t(.welcomeFooter))
                Spacer(minLength: 8)
                Button(model.t(.welcomeDone), action: done)
                    .keyboardShortcut(.defaultAction)
                    .fixedSize()
            }
        }
        .padding(24)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .tint(Brand.accent)
        .environment(\.locale, Locale(identifier: model.language.rawValue))
    }

    private func t(_ key: L10nKey) -> String { model.t(key) }

    private var header: some View {
        VStack(spacing: 8) {
            AppIconView(size: 64)
            Text(t(.welcomeTitle))
                .font(.system(size: 18, weight: .bold))
                .multilineTextAlignment(.center)
            Text(t(.welcomeSubtitle))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            // The icon as it looks in the menu bar right now, so people know what to look for.
            Image(nsImage: MenuBarIcon.image(presence: model.presence, lidMode: model.decision.lidMode))
                .renderingMode(.template)
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.08)))
                .padding(.top, 2)
                .accessibilityLabel(model.menuBarAccessibilityLabel)
        }
    }

    private var launchAtLoginRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            row(title: t(.launchAtLogin), caption: t(.welcomeLoginCaption)) {
                Toggle(t(.launchAtLogin), isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            LaunchAtLoginErrorCaption()
        }
    }

    private var helperRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Waiting for approval, the badge and its button would squeeze the caption into a narrow
            // column, so they get a line of their own.
            if model.lid.status == .needsApproval {
                TitleAndCaption(title: t(.sectionLid), caption: t(.welcomeLidCaption))
                HelperControls(offersUninstall: false)
            } else {
                row(title: t(.sectionLid), caption: t(.welcomeLidCaption)) {
                    HelperControls(offersUninstall: false)
                }
            }
            HelperNotes()
        }
    }

    private var hooksRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            row(title: t(.claudeHooks), caption: t(.claudeHooksSubtitle)) {
                ClaudeHooksControls()
            }
            HooksErrorCaption()
        }
    }

    private var notificationsRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            row(title: t(.notify), caption: model.notifySubtitle) {
                switch model.notificationPermission {
                case .notAsked:
                    Button(t(.welcomeAllow)) { model.requestNotifications() }
                case .allowed:
                    StatusBadge(text: t(.notifyAllowed), tone: .good)
                case .denied:
                    Button(t(.notifyOpenSettings)) { model.openNotificationSettings() }
                }
            }
            if model.notificationsBlocked {
                Caption(t(.notifyBlocked), color: Brand.attentionText)
            }
        }
    }

    /// On battery Wakey pauses unless this is on, which a first try unplugged would take for a failure.
    private var batteryRow: some View {
        let unheeded = model.system.onBattery && !model.keepOnBattery
        return row(
            title: model.f(.keepOnBatteryFormat, model.batteryFloor),
            caption: t(.reasonIdleOnBattery),
            captionColor: unheeded ? Brand.attentionText : .secondary
        ) {
            Toggle(model.f(.keepOnBatteryFormat, model.batteryFloor), isOn: $model.keepOnBattery)
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }

    private func row<Control: View>(
        title: String, caption: String, captionColor: Color = .secondary, @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            TitleAndCaption(title: title, caption: caption, captionColor: captionColor)
            Spacer(minLength: 8)
            control()
                .fixedSize()
        }
    }
}

/// Opens the Welcome window and asks about notifications when it closes.
@MainActor
final class WelcomeWindowController: NSObject, NSWindowDelegate {
    static let shared = WelcomeWindowController()

    private var window: WakeyWindow?
    private weak var model: AppModel?

    func show(model: AppModel) {
        self.model = model
        if window == nil {
            let host = NSHostingController(rootView: WelcomeView { [weak self] in
                self?.window?.performClose(nil)
            }.environmentObject(model))
            let window = WakeyWindow(contentViewController: host)
            window.styleMask = [.titled, .closable]
            window.title = "Wakey"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.onBecomeKey = { [weak model] in model?.refreshSetupState() }
            window.center()
            self.window = window
        }
        window?.present()
    }

    func windowWillClose(_ notification: Notification) {
        model?.welcomeClosed()
    }
}
