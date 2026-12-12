import AppKit
import SwiftUI
import WakeyCore

/// The panel that opens from the menu bar icon (design E).
struct MenuPanel: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var showAdvanced: Bool

    init(showAdvanced: Bool = false) {
        _showAdvanced = State(initialValue: showAdvanced)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            hero
            lidCard
            timerSection
            stepAwayButton
            Divider()
            statusSection
            optionToggles
            Divider()
            advancedSection
            Divider()
            footer
        }
        .padding(12)
        .frame(width: 340)
        .tint(Brand.accent)
        .environment(\.locale, Locale(identifier: model.language.rawValue))
        // A switch under Advanced that is on doesn't hide behind a closed header.
        .onAppear { if model.manualSwitchCount > 0 { showAdvanced = true } }
    }

    private func t(_ key: L10nKey) -> String { model.t(key) }

    // MARK: Hero: the one switch

    private var hero: some View {
        let on = model.autoEffective
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AppIconView(size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    // The switch says the same words to VoiceOver.
                    Text(t(.title))
                        .font(.system(size: 13, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true)
                    Text(model.heroLine)
                        .font(.system(size: 11.5))
                        .opacity(0.9)
                }
                Spacer(minLength: 8)
                Toggle(t(.title), isOn: Binding(get: { model.autoEffective }, set: { model.setAuto($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(on ? Brand.lavender : Brand.accent)
            }
            Rectangle()
                .fill(on ? Color.white.opacity(0.25) : Color.primary.opacity(0.1))
                .frame(height: 1)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(t(.activeNow)) \(model.holdText)")
                    .font(.system(size: 12, weight: .semibold))
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if model.reasonWarns {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                    }
                    Text(model.reasonText)
                        .opacity(0.9)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 11.5))
                if model.canOfferKeepOnBattery {
                    Button(t(.keepOnBatteryAction)) { model.keepOnBattery = true }
                        .buttonStyle(HeroButtonStyle(onNavy: on))
                        .padding(.top, 5)
                }
            }
        }
        .padding(14)
        .foregroundStyle(on ? Color.white : Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(on ? Brand.hero(colorScheme) : Color(nsColor: .controlBackgroundColor))
        )
    }

    // MARK: Lid

    @ViewBuilder private var lidCard: some View {
        if model.system.hasLid {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(t(.lidSection))
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(model.situationText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .overlay(PillOutline().stroke(Color.secondary.opacity(0.4), lineWidth: 1))
                }
                SwitchRow(title: t(.lidAwayTitle), subtitle: t(.lidAwaySubtitle), isOn: $model.lidAway)
                lidIssueRow
            }
            .padding(12)
            .background(cardBackground)
        } else {
            // Without a lid only sleep left disabled can be an issue, and that still needs saying.
            lidIssueRow
        }
    }

    @ViewBuilder private var lidIssueRow: some View {
        if let issue = model.lidIssue {
            WarningRow(text: model.lidIssueText(issue), action: lidIssueAction(issue))
        }
    }

    private func lidIssueAction(_ issue: LidIssue) -> WarningRow.Action? {
        switch issue {
        case .needsInstall: return WarningRow.Action(title: t(.helperInstall)) { model.installHelper() }
        case .needsApproval: return WarningRow.Action(title: t(.helperOpenLoginItems)) { model.lid.openLoginItems() }
        case .unavailable, .failed, .tooHot, .onBattery, .sleepStuck, .offFailed: return nil
        }
    }

    // MARK: Timer and step away

    private var timerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.timerHeader)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(TimerChoice.allCases) { choice in
                    Button(t(choice.labelKey)) { model.setTimer(choice) }
                        .buttonStyle(ChipButtonStyle(selected: model.timer == choice))
                        .accessibilityAddTraits(model.timer == choice ? .isSelected : [])
                }
            }
            .disabled(!model.canSetTimer)
            .opacity(model.canSetTimer ? 1 : 0.5)
        }
        .padding(.horizontal, 4)
    }

    private var stepAwayButton: some View {
        Button {
            model.stepAway()
        } label: {
            Label(t(.stepAway), systemImage: "lock.display")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .padding(.horizontal, 4)
    }

    // MARK: Status

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.system.hasBattery {
                StatusLine(symbol: model.system.onBattery ? "battery.75" : "powerplug", text: model.powerText)
            }
            // While Wakey is on, the hero already names who is working.
            if !model.autoEffective {
                StatusLine(symbol: "sparkles", text: model.detectedText)
            }
            StatusLine(symbol: "moon.zzz", text: model.blockingText)
            // Only while the sessions are looked for, so it never shows a value that isn't measured.
            if model.watchesRemoteSessions {
                StatusLine(symbol: "network", text: model.remoteText)
            }
        }
        // 2 pt further out than the checkboxes: the icons are wider than a checkbox, and the text
        // still starts where the checkbox labels do (37 pt from the panel's edge).
        .padding(.leading, 4)
        .padding(.trailing, 6)
    }

    private var optionToggles: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.system.hasBattery {
                Toggle(model.f(.keepOnBatteryFormat, model.batteryFloor), isOn: $model.keepOnBattery)
            }
            Toggle(t(.remoteStandbySettings), isOn: $model.remoteStandby)
        }
        .toggleStyle(.checkbox)
        .font(.system(size: 12))
        .padding(.horizontal, 6)
    }

    // MARK: Advanced

    /// A header button of its own: the whole row toggles, and it says how many switches are on.
    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                showAdvanced.toggle()
            } label: {
                // The title starts where the checkbox labels above do.
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showAdvanced ? 90 : 0))
                        .frame(width: 13)
                        .accessibilityHidden(true)
                    Text(t(.advanced))
                        .font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 8)
                    if model.manualSwitchCount > 0 {
                        Text(model.f(.advancedOnFormat, model.manualSwitchCount))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Brand.accent))
                    }
                }
                .frame(minHeight: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(t(showAdvanced ? .expanded : .collapsed))
            if showAdvanced {
                VStack(alignment: .leading, spacing: 8) {
                    Text(t(.advancedNote))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    SwitchRow(title: t(.manualIdle), subtitle: t(.manualIdleSubtitle), isOn: $model.manualIdle)
                    SwitchRow(title: t(.manualDisplay), subtitle: t(.manualDisplaySubtitle), isOn: $model.manualDisplay)
                    if model.system.hasLid {
                        SwitchRow(title: t(.manualLid), subtitle: t(.manualLidSubtitle), isOn: $model.manualLid)
                    }
                }
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 6)
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 0) {
            MenuRow(title: t(.openSettings), shortcut: "⌘,") { model.openSettings() }
                .keyboardShortcut(",", modifiers: .command)
            MenuRow(title: t(.quit), shortcut: "⌘Q") { NSApp.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor))
    }
}

// MARK: - Small building blocks

struct SwitchRow: View {
    @EnvironmentObject private var model: AppModel
    var title: String
    var subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // The switch reads the title and the caution in one stop, without relying on hints.
            .accessibilityHidden(true)
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .accessibilityLabel(subtitle.map { title + model.t(.listSeparator) + $0 } ?? title)
        }
    }
}

/// A warning on a light orange box: the words in the primary color (orange text on white is 2.3:1),
/// and a small button on the right when there is something to do about it.
struct WarningRow: View {
    struct Action {
        var title: String
        var run: () -> Void
    }

    var text: String
    var action: Action?

    var body: some View {
        Group {
            if let action {
                // Beside the text when both fit on one line, under it otherwise.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        icon
                        Text(text).fixedSize()
                        Spacer(minLength: 8)
                        button(action)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        icon
                        VStack(alignment: .leading, spacing: 6) {
                            message
                            button(action)
                        }
                    }
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    icon
                    message
                }
            }
        }
        .font(.system(size: 11))
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.orange.opacity(0.14)))
    }

    private var icon: some View {
        Image(systemName: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
            .accessibilityHidden(true)
    }

    private var message: some View {
        Text(text).fixedSize(horizontal: false, vertical: true)
    }

    private func button(_ action: Action) -> some View {
        Button(action.title, action: action.run)
            .buttonStyle(.bordered)
            .controlSize(.small)
    }
}

/// A capsule outline built from arcs. SwiftUI's own Capsule draws a stray bar at each end when the
/// panel is rendered offscreen (snapshots); strokeBorder doesn't help.
struct PillOutline: Shape {
    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: 0.5, dy: 0.5)
        let radius = min(rect.width, rect.height) / 2
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addArc(center: CGPoint(x: rect.maxX - radius, y: rect.midY), radius: radius,
                    startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addArc(center: CGPoint(x: rect.minX + radius, y: rect.midY), radius: radius,
                    startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
        return path
    }
}

struct StatusLine: View {
    var symbol: String
    var text: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .frame(width: 16)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12))
    }
}

struct ChipButtonStyle: ButtonStyle {
    var selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 28)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selected ? Brand.accent : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(selected ? Brand.accent : Color.secondary.opacity(0.35))
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

/// A small button on the hero card that reads on navy and on the plain card alike.
struct HeroButtonStyle: ButtonStyle {
    var onNavy: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(minHeight: 22)
            .foregroundStyle(onNavy ? Brand.navy : Color.white)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(onNavy ? Color.white : Brand.accent)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

/// A full-width row that highlights on hover, like a menu item.
struct MenuRow: View {
    var title: String
    var shortcut: String
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Text(shortcut).foregroundStyle(.secondary)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 8)
            .frame(height: 28)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.08) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
