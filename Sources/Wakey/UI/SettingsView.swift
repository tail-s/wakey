import AppKit
import Combine
import SwiftUI
import WakeyCore

enum SettingsTab: Hashable {
    case general, lid, detection, about
}

/// The Settings window (design F).
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Picker(model.t(.settingsTitle), selection: Binding(get: { tab }, set: { model.settingsTab = $0 })) {
                Text(model.t(.tabGeneral)).tag(SettingsTab.general)
                if model.showsLidSettings {
                    Text(model.t(.sectionLid)).tag(SettingsTab.lid)
                }
                Text(model.t(.tabDetection)).tag(SettingsTab.detection)
                Text(model.t(.tabAbout)).tag(SettingsTab.about)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 400)
            .padding(.vertical, 12)
            Divider()
            switch tab {
            case .general: GeneralSettings()
            case .lid: LidSettings()
            case .detection: DetectionSettings()
            case .about: AboutSettings()
            }
        }
        // One size for every tab, in which nothing needs scrolling in any language, with every hint and
        // error caption a tab can show (see the snapshots' "troubled" state).
        .frame(width: 540, height: 620, alignment: .top)
        .tint(Brand.accent)
        .environment(\.locale, Locale(identifier: model.language.rawValue))
    }

    /// The tab to show: the Lid mode tab goes away on a Mac where it has nothing to offer.
    private var tab: SettingsTab {
        model.settingsTab == .lid && !model.showsLidSettings ? .general : model.settingsTab
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section(model.t(.sectionLanguage)) {
                Picker(model.t(.language), selection: $model.language) {
                    ForEach(AppLanguage.allCases) { Text($0.nativeName).tag($0) }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Picker(model.t(.appearance), selection: $model.appearance) {
                        Text(model.t(.appearanceSystem)).tag(AppearanceMode.system)
                        Text(model.t(.appearanceLight)).tag(AppearanceMode.light)
                        Text(model.t(.appearanceDark)).tag(AppearanceMode.dark)
                    }
                    .pickerStyle(.segmented)
                    Caption(model.t(.appearanceNote))
                }
            }

            Section(model.t(.sectionBehavior)) {
                Toggle(model.t(.launchAtLogin), isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                LaunchAtLoginErrorCaption()
                Toggle(isOn: $model.remoteStandby) {
                    TitleAndCaption(title: model.t(.remoteStandbySettings), caption: model.t(.remoteStandbySubtitle))
                }
                Picker(model.t(.standbyScope), selection: $model.standbyScope) {
                    ForEach(StandbyScope.allCases) { Text(model.standbyScopeText($0)).tag($0) }
                }
                .disabled(!model.remoteStandby)
                Picker(model.t(.releaseAfter), selection: $model.releaseMinutes) {
                    ForEach([1, 5, 10], id: \.self) { Text(model.f(.minutesFormat, $0)).tag($0) }
                }
                // A desktop Mac is always on its power supply.
                if model.system.hasBattery {
                    Picker(model.t(.batteryFloor), selection: $model.batteryFloor) {
                        ForEach([10, 20, 30], id: \.self) { Text("\($0)%").tag($0) }
                    }
                }
                Toggle(isOn: $model.notify) {
                    TitleAndCaption(title: model.t(.notify), caption: model.notifySubtitle)
                }
                if model.notify && model.notificationsBlocked {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Caption(model.t(.notifyBlocked), color: Brand.attentionText)
                        Spacer(minLength: 8)
                        Button(model.t(.notifyOpenSettings)) { model.openNotificationSettings() }
                            .fixedSize()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// The helper, and the two lid mode preferences that need it.
private struct LidSettings: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    HelperControls()
                } label: {
                    // The approval is said only while it is still to come.
                    let approvalAhead = model.lid.status == .notInstalled || model.lid.status == .needsApproval
                    TitleAndCaption(title: model.t(.helper), caption: approvalAhead ? model.t(.helperSubtitle) : nil)
                }
                HelperNotes()
                if let issue = model.lidIssue {
                    WarningRow(text: model.lidIssueText(issue))
                }
            }

            Section {
                Toggle(isOn: $model.clamshellAuto) {
                    TitleAndCaption(title: model.t(.clamshellAuto), caption: model.t(.clamshellAutoSubtitle))
                }
                Toggle(model.t(.thermalGuard), isOn: $model.thermalGuard)
            }
        }
        .formStyle(.grouped)
    }
}

private struct DetectionSettings: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section(model.t(.sectionApps)) {
                ForEach(AIApp.allCases) { app in
                    Toggle(isOn: Binding(get: { model.watch[app] }, set: { model.watch[app] = $0 })) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(title(of: app))
                                StatusBadge(text: model.statusText(for: app), tone: model.ai.working.contains(app) ? .good : .neutral)
                            }
                            Caption(signal(of: app))
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    TitleAndCaption(title: model.t(.customAgents), caption: model.t(.customAgentsSubtitle))
                    // A bordered field of its own: an empty one in the row's trailing edge can't be seen.
                    TextField(model.t(.customAgents), text: $model.customAgents)
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .onSubmit { model.commitCustomAgents() }
                        // These names count as terminal agents, so they follow that switch.
                        .disabled(!model.watch.terminal)
                    if !model.watch.terminal {
                        Caption(model.t(.customAgentsNeedTerminal))
                    }
                }
                .onDisappear { model.commitCustomAgents() }
            }

            Section {
                LabeledContent {
                    ClaudeHooksControls()
                } label: {
                    TitleAndCaption(title: model.t(.claudeHooks), caption: model.t(.claudeHooksSubtitle))
                }
                HooksErrorCaption()
            }

            Section {
                Caption(model.t(.detectionNote))
            }
        }
        .formStyle(.grouped)
    }

    private func title(of app: AIApp) -> String {
        switch app {
        case .claude: return model.t(.appClaude)
        case .chatGPT: return model.t(.appChatGPT)
        case .antigravity: return model.t(.appAntigravity)
        case .terminal: return model.t(.appTerminal)
        }
    }

    private func signal(of app: AIApp) -> String {
        switch app {
        case .claude: return model.t(.signalClaude)
        case .chatGPT: return model.t(.signalChatGPT)
        case .antigravity: return model.t(.signalAntigravity)
        case .terminal: return model.t(.signalTerminal)
        }
    }
}

private struct AboutSettings: View {
    @EnvironmentObject private var model: AppModel
    @State private var copied = false
    @State private var copiedReset: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 12) {
            AppIconView(size: 80)
            Text("Wakey")
                .font(.system(size: 20, weight: .bold))
            Text(model.f(.versionFormat, AppModel.version))
                .foregroundStyle(.secondary)
            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach([L10nKey.whatsNew1, .whatsNew2, .whatsNew3], id: \.self) { key in
                        Label(model.t(key), systemImage: "checkmark")
                            .font(.system(size: 12))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            } label: {
                Text(model.t(.whatsNew)).font(.system(size: 12, weight: .semibold))
            }
            .frame(maxWidth: 380)
            HStack {
                Button(model.t(.openChangelog)) { model.openRepository("blob/main/CHANGELOG.md") }
                Button(model.t(.openReadme)) { model.openRepository(model.readmePath) }
                Button(model.t(.reportIssue)) { model.openRepository("issues/new") }
            }
            VStack(spacing: 6) {
                // "Copied" appears beside the button; a hidden copy on the other side keeps the button centered.
                HStack(spacing: 8) {
                    copiedLabel.hidden()
                    Button(model.t(.copyDiagnostics)) { copyDiagnostics() }
                    copiedLabel
                        .opacity(copied ? 1 : 0)
                        .accessibilityHidden(!copied)
                }
                Caption(model.t(.diagnosticsNote))
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 8)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }

    private var copiedLabel: some View {
        Label(model.t(.diagnosticsCopied), systemImage: "checkmark")
            .font(.system(size: 12))
            .foregroundStyle(Brand.goodText)
            .fixedSize()
    }

    private func copyDiagnostics() {
        model.copyDiagnostics()
        copied = true
        copiedReset?.cancel()
        copiedReset = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}

// MARK: - Shared with the Welcome window

struct Caption: View {
    var text: String
    var color: Color = .secondary

    init(_ text: String, color: Color = .secondary) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct TitleAndCaption: View {
    var title: String
    var caption: String?
    var captionColor: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if let caption {
                Caption(caption, color: captionColor)
            }
        }
    }
}

struct StatusBadge: View {
    enum Tone {
        case neutral, good
        /// Waiting for the user, such as an approval in System Settings.
        case attention
    }

    var text: String
    var tone: Tone

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .foregroundStyle(textColor)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(tint.opacity(0.15)))
    }

    private var textColor: Color {
        switch tone {
        case .neutral: return .secondary
        case .good: return Brand.goodText
        case .attention: return Brand.attentionText
        }
    }

    private var tint: Color {
        switch tone {
        case .neutral: return .secondary
        case .good: return .green
        case .attention: return .orange
        }
    }
}

/// The helper's state and what can be done about it.
struct HelperControls: View {
    @EnvironmentObject private var model: AppModel
    /// The Welcome window only helps to set the helper up.
    var offersUninstall = true

    var body: some View {
        HStack(spacing: 8) {
            StatusBadge(text: model.helperStatusText, tone: tone)
            switch model.lid.status {
            case .ready:
                if offersUninstall {
                    Button(model.t(.helperUninstall)) { model.uninstallHelper() }
                }
            case .notInstalled:
                Button(model.t(.helperInstall)) { model.lid.install() }
            case .needsApproval:
                Button(model.t(.helperOpenLoginItems)) { model.lid.openLoginItems() }
            case .unavailable:
                EmptyView()
            }
        }
        .fixedSize()
    }

    private var tone: StatusBadge.Tone {
        switch model.lid.status {
        case .ready: return .good
        case .needsApproval: return .attention
        case .notInstalled, .unavailable: return .neutral
        }
    }
}

/// Under the helper row: which switch to turn on while approval is pending, and the last error.
struct HelperNotes: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if model.lid.status == .needsApproval {
            Caption(model.t(.helperApprovalHint))
        }
        if let error = model.lid.lastError {
            Caption(model.f(.helperFailedFormat, error), color: Brand.errorText)
        }
    }
}

struct LaunchAtLoginErrorCaption: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if model.launchAtLoginFailed {
            Caption(model.launchAtLoginFailedText, color: Brand.errorText)
        }
    }
}

struct ClaudeHooksControls: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            if model.hooksInstalled {
                StatusBadge(text: model.t(.claudeHooksOn), tone: .good)
                Button(model.t(.claudeHooksRemove)) { model.removeHooks() }
            } else {
                Button(model.t(.claudeHooksAdd)) { model.installHooks() }
            }
        }
        .fixedSize()
    }
}

struct HooksErrorCaption: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let error = model.hooksErrorText {
            Caption(error, color: Brand.errorText)
        }
    }
}

// MARK: - Windows

/// Settings and Welcome. Wakey has no menu of its own with a Close item, so Cmd-W and Esc are
/// handled here; and the setup state is read again whenever the window comes to the front, as the
/// user may be back from System Settings.
final class WakeyWindow: NSWindow {
    var onBecomeKey: (() -> Void)?

    override func becomeKey() {
        super.becomeKey()
        onBecomeKey?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Caps Lock and the like don't count, Shift and Option do (Cmd-Shift-W is not Close).
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
           event.charactersIgnoringModifiers?.lowercased() == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        performClose(nil)
    }

    /// Brings a window of an app without a Dock icon in front of the others.
    func present() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}

/// Opens the Settings window. Managed with AppKit so it never opens by itself at launch.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()

    private var window: WakeyWindow?
    private var titleUpdates: AnyCancellable?

    func show(model: AppModel) {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView().environmentObject(model))
            let window = WakeyWindow(contentViewController: host)
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.onBecomeKey = { [weak model] in model?.refreshSetupState() }
            window.center()
            titleUpdates = model.$language.sink { [weak window] language in
                window?.title = L10n.string(.settingsTitle, language)
            }
            self.window = window
        }
        window?.present()
    }
}
