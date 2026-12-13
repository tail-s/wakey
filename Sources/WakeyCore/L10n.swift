import Foundation

/// Languages Wakey can show, picked in Settings independently of macOS.
public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case korean = "ko"
    case japanese = "ja"

    public var id: String { rawValue }

    /// Shown in the language picker in its own language.
    public var nativeName: String {
        switch self {
        case .english: return "English"
        case .korean: return "한국어"
        case .japanese: return "日本語"
        }
    }

    /// The language for someone who never picked one: the first of the Mac's preferred languages
    /// that Wakey speaks, else English.
    public static func preferred(from languages: [String] = Locale.preferredLanguages) -> AppLanguage {
        for identifier in languages {
            let code = identifier.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map { $0.lowercased() }
            if let code, let language = AppLanguage(rawValue: code) { return language }
        }
        return .english
    }
}

public enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    public var id: String { rawValue }
}

public enum L10nKey: String, CaseIterable, Sendable {
    // Menu panel
    case title, heroOff, heroIdle, heroRemote, heroWorkingFormat
    case activeNow, nothing, holdIdle, holdDisplay, holdLid
    case reasonAutoOff, reasonIdle, reasonPausedOnBattery, reasonBatteryFloor
    case reasonRemoteStandby, reasonClamshell, reasonLidAway, reasonNormal
    case lidNeedsHelper, lidTooHot
    case lidSection, situationLidOpen, situationLidOpenExternal, situationClamshell, situationLidClosedNoDisplay
    case lidAwayTitle, lidAwaySubtitle
    case timer, timer30, timer60, timer120, timerAlways, timerLeftFormat
    case stepAway
    case powerACBatteryFormat, powerBatteryFormat
    case detectedWorkingFormat, detectedNone, blockingFormat
    case keepOnBatteryFormat
    case advanced, advancedNote
    case manualIdle, manualIdleSubtitle, manualDisplay, manualDisplaySubtitle, manualLid, manualLidSubtitle
    case openSettings, quit

    // Settings window
    case settingsTitle, tabGeneral, tabDetection, tabAbout
    case sectionLanguage, language, appearance, appearanceSystem, appearanceLight, appearanceDark, appearanceNote
    case sectionBehavior, launchAtLogin, launchAtLoginFailed
    case remoteStandbySettings, remoteStandbySubtitle, releaseAfter, minutesFormat, batteryFloor
    case sectionLid, helper, helperSubtitle, helperReady, helperNotInstalled, helperNeedsApproval, helperUnavailable
    case helperInstall, helperUninstall, helperOpenLoginItems
    case clamshellAuto, clamshellAutoSubtitle, thermalGuard
    case sectionApps, appClaude, appChatGPT, appAntigravity, appTerminal
    case signalClaude, signalChatGPT, signalAntigravity, signalTerminal
    case statusWorking, statusIdle, statusNotRunning
    case claudeHooks, claudeHooksSubtitle, claudeHooksOn, claudeHooksAdd, claudeHooksRemove
    case detectionNote
    case versionFormat, whatsNew, whatsNew1, whatsNew2, whatsNew3, openChangelog, openReadme
    case terminalAgentName

    // Added in 0.2.0: standby scope, remote sessions, notifications
    case standbyScope, standbyAlways, standbyWhileConnected, standbyUpTo1Hour, standbyUpTo3Hours
    case heroRemoteSession, reasonRemoteSession, screenSharing, remoteNone, remoteConnectedFormat
    case notify, notifySubtitle
    case noticeBatteryFloorTitle, noticeBatteryFloorBodyFormat, noticeOnBatteryTitle, noticeOnBatteryBody
    case noticeHotTitle, noticeHotBody, noticeTimerTitle, noticeTimerBody
    case reasonClamshellWithoutLidMode, reasonLidAwayWithoutLidMode

    // Added in 0.3.0: the timer's pause, holds by hand, the release wait, battery and other apps
    case timerHeaderFormat, heroTimerEnded, reasonTimerEnded, noticeTimerBodyAutoOff
    case heroGraceFormat, reasonGrace, heroOffManual, reasonManual, reasonAway
    case reasonIdleOnBattery, reasonOthersBlockFormat, reasonTimerEndedOthersBlockFormat

    // Added in 0.3.0: other terminal agents, Claude Code signal errors
    case customAgents, customAgentsSubtitle, hooksInvalidSettings, hooksFailedFormat
    case hooksUnexpectedSettings, customAgentsNeedTerminal

    // Added in 0.3.0: what keeps lid mode from working, helper errors
    case lidNeedsApproval, lidUnavailable, lidFailed, lidOnBattery, lidSleepStuck, lidOffFailed
    case helperApprovalHint, helperFailedFormat

    // Added in 0.3.0: the menu's battery button, the Advanced header, the menu bar icon's states
    case keepOnBatteryAction, advancedOnFormat, expanded, collapsed
    case iconOff, iconArmed, iconHolding, iconAttention, listSeparator

    // Added in 0.3.0: the Welcome window, notification permission, login item errors, About links
    case welcomeTitle, welcomeSubtitle, welcomeLoginCaption, welcomeLidCaption, welcomeAllow, welcomeFooter, welcomeDone
    case notifyBlocked, notifyOpenSettings, notifyAllowed, launchAtLoginRefused
    case reportIssue, copyDiagnostics, diagnosticsCopied, diagnosticsNote, notifySubtitleDesktop

    // Added in 0.3.0: opening Wakey while another version of it runs
    case otherVersionTitle, otherVersionMessage, otherVersionReplace, cancel
}

public enum L10n {
    public static func string(_ key: L10nKey, _ language: AppLanguage) -> String {
        table(for: language)[key] ?? english[key] ?? key.rawValue
    }

    public static func format(_ key: L10nKey, _ language: AppLanguage, _ arguments: CVarArg...) -> String {
        String(format: string(key, language), locale: Locale(identifier: language.rawValue), arguments: arguments)
    }

    public static func table(for language: AppLanguage) -> [L10nKey: String] {
        switch language {
        case .english: return english
        case .korean: return korean
        case .japanese: return japanese
        }
    }

    static let english: [L10nKey: String] = [
        .title: "Stay awake while AI works",
        .heroOff: "Off · macOS sleeps as usual",
        .heroIdle: "Watching for AI work",
        .heroRemote: "Awake between tasks",
        .heroWorkingFormat: "%@ working",
        .activeNow: "Active now:",
        .nothing: "Nothing",
        .holdIdle: "Prevent sleep",
        .holdDisplay: "Keep screen on",
        .holdLid: "Lid mode",
        .reasonAutoOff: "Only the switches you turn on under Advanced apply.",
        .reasonIdle: "No AI is working, so Wakey isn’t blocking sleep.",
        .reasonPausedOnBattery: "Paused on battery, so the Mac may sleep.",
        .reasonBatteryFloor: "The battery is low, so Wakey let go.",
        .reasonRemoteStandby: "The screen sleeps, but the Mac stays reachable.",
        .reasonClamshell: "Clamshell detected, so lid mode is on. Turning off the display won’t sleep the Mac.",
        .reasonLidAway: "Keeps going with the lid closed. Sleeps right after the work ends.",
        .reasonNormal: "The screen may turn off and lock. Work keeps running.",
        .lidNeedsHelper: "Lid mode needs the helper.",
        .lidTooHot: "Lid mode is off because the Mac is hot.",
        .lidSection: "Lid",
        .situationLidOpen: "Open",
        .situationLidOpenExternal: "Open · external display",
        .situationClamshell: "Closed · external display",
        .situationLidClosedNoDisplay: "Closed · no display",
        .lidAwayTitle: "Keep going with the lid closed and no display",
        .lidAwaySubtitle: "Sleeps when the work ends · may get warm",
        .timer: "Turn off after",
        .timer30: "30 min",
        .timer60: "1 hr",
        .timer120: "2 hr",
        .timerAlways: "Never",
        .timerLeftFormat: "%@ left",
        .stepAway: "Turn off screen and step away",
        .powerACBatteryFormat: "Power adapter · battery %d%%",
        .powerBatteryFormat: "Battery · %d%%",
        .detectedWorkingFormat: "Detected: %@ working",
        .detectedNone: "Detected: no AI working",
        .blockingFormat: "Blocking sleep: %@",
        .keepOnBatteryFormat: "Keep on battery (down to %d%%)",
        .advanced: "Advanced",
        .advancedNote: "These stay on whether or not AI is working.",
        .manualIdle: "Prevent sleep",
        .manualIdleSubtitle: "Screen may turn off; Mac keeps running",
        .manualDisplay: "Keep screen on",
        .manualDisplaySubtitle: "Blocks the screen saver and display sleep",
        .manualLid: "Stay awake with lid closed",
        .manualLidSubtitle: "No display or power needed · may get warm",
        .openSettings: "Settings…",
        .quit: "Quit Wakey",

        .settingsTitle: "Wakey Settings",
        .tabGeneral: "General",
        .tabDetection: "Detection",
        .tabAbout: "About",
        .sectionLanguage: "Language & appearance",
        .language: "Language",
        .appearance: "Appearance",
        .appearanceSystem: "System",
        .appearanceLight: "Light",
        .appearanceDark: "Dark",
        .appearanceNote: "System follows your macOS setting.",
        .sectionBehavior: "Behavior",
        .launchAtLogin: "Launch at login",
        .launchAtLoginFailed: "Couldn’t change the login item. Move Wakey to Applications and try again.",
        .remoteStandbySettings: "Stay awake between tasks",
        .remoteStandbySubtitle: "Keeps the Mac reachable for remote access. The screen still sleeps.",
        .releaseAfter: "Release after AI finishes",
        .minutesFormat: "%d min",
        .batteryFloor: "Stop on battery below",
        .sectionLid: "Lid mode",
        .helper: "Helper",
        .helperSubtitle: "Needs your approval once in System Settings",
        .helperReady: "Installed",
        .helperNotInstalled: "Not installed",
        .helperNeedsApproval: "Waiting for approval",
        .helperUnavailable: "Not available in this build",
        .helperInstall: "Install…",
        .helperUninstall: "Uninstall",
        .helperOpenLoginItems: "Open Login Items…",
        .clamshellAuto: "Turn on automatically in clamshell",
        .clamshellAutoSubtitle: "Turning off the display won’t sleep the Mac",
        .thermalGuard: "Turn off when the Mac gets hot",
        .sectionApps: "Watch these apps",
        .appClaude: "Claude",
        .appChatGPT: "ChatGPT (Codex)",
        .appAntigravity: "Antigravity",
        .appTerminal: "Terminal agents (claude, codex)",
        .signalClaude: "Activity of Claude Code in the app. Add Claude Code signals below for exact start and finish.",
        .signalChatGPT: "Activity of Codex in the app",
        .signalAntigravity: "Estimated from activity",
        .signalTerminal: "Process activity",
        .statusWorking: "Working",
        .statusIdle: "Idle",
        .statusNotRunning: "Not running",
        .claudeHooks: "Claude Code signals",
        .claudeHooksSubtitle: "Adds start and finish hooks to ~/.claude/settings.json. A backup is kept.",
        .claudeHooksOn: "Added",
        .claudeHooksAdd: "Add",
        .claudeHooksRemove: "Remove",
        .detectionNote: "Wakey only checks app status. It never reads your prompts or code.",
        .versionFormat: "Version %@",
        .whatsNew: "What’s new",
        .whatsNew1: "Claude Code in the Claude app is detected again",
        .whatsNew2: "In clamshell, lid mode stays on when the display turns off",
        .whatsNew3: "The menu says more plainly what Wakey is doing",
        .openChangelog: "Full changelog",
        .openReadme: "README",
        .terminalAgentName: "Terminal agent",
        .standbyScope: "How long",
        .standbyAlways: "Always",
        .standbyWhileConnected: "While connected remotely (SSH, Screen Sharing)",
        .standbyUpTo1Hour: "Up to 1 hour after the last task",
        .standbyUpTo3Hours: "Up to 3 hours after the last task",
        .heroRemoteSession: "Remote session connected",
        .reasonRemoteSession: "Someone is connected remotely, so the Mac stays awake. The screen may still sleep.",
        .screenSharing: "Screen Sharing",
        .remoteNone: "Remote: no one connected",
        .remoteConnectedFormat: "Remote: %@ connected",
        .notify: "Notify when Wakey lets the Mac sleep",
        .notifySubtitle: "When the battery runs low, the Mac gets hot, the power is unplugged, or the timer ends",
        .noticeBatteryFloorTitle: "Battery low",
        .noticeBatteryFloorBodyFormat: "The battery is at %d%%, so Wakey let the Mac sleep. AI work may stop.",
        .noticeOnBatteryTitle: "Paused on battery",
        .noticeOnBatteryBody: "Wakey paused, so the Mac may sleep and AI work may stop. Turn on “Keep on battery” to keep going.",
        .noticeHotTitle: "Mac is hot",
        .noticeHotBody: "Lid mode is off until the Mac cools down. With the lid closed, the Mac may sleep.",
        .noticeTimerTitle: "Timer ended",
        .noticeTimerBody: "Wakey let go, so the Mac sleeps as usual. It turns back on the next time you wake the screen.",
        .reasonClamshellWithoutLidMode: "Clamshell detected, but lid mode is off. Turning off the display will sleep the Mac.",
        .reasonLidAwayWithoutLidMode: "Lid mode is off, so closing the lid will sleep the Mac.",
        .timerHeaderFormat: "%@ · %@",
        .heroTimerEnded: "Off · timer ended",
        .reasonTimerEnded: "The timer ended, so the Mac may sleep. Wakey turns back on when you next wake the screen, or flip the switch now.",
        .noticeTimerBodyAutoOff: "Wakey let go, so the Mac sleeps as usual.",
        .heroGraceFormat: "No activity · holding %d more min",
        .reasonGrace: "Wakey lets go a few minutes after the last activity.",
        .heroOffManual: "Off · kept on by hand",
        .reasonManual: "Kept awake by a switch under Advanced.",
        .reasonAway: "Screen off while you’re away. The Mac stays awake until the AI finishes or you come back.",
        .reasonIdleOnBattery: "On battery, Wakey won’t keep the Mac awake unless “Keep on battery” is on.",
        .reasonOthersBlockFormat: "Wakey isn’t keeping the Mac awake, but sleep is blocked by %@.",
        .reasonTimerEndedOthersBlockFormat: "The timer ended, but sleep is blocked by %@. Wakey turns back on when you next wake the screen, or flip the switch now.",
        .customAgents: "Other terminal agents",
        .customAgentsSubtitle: "Command names separated by commas, such as aider, opencode, agy. Wakey watches their activity like claude and codex.",
        .customAgentsNeedTerminal: "To watch these, turn on “Terminal agents” above.",
        .hooksInvalidSettings: "~/.claude/settings.json isn’t valid JSON, so Wakey left it unchanged.",
        .hooksUnexpectedSettings: "The hooks in ~/.claude/settings.json aren’t in Claude Code’s format, so Wakey left the file unchanged.",
        .hooksFailedFormat: "Couldn’t change Claude Code signals: %@",
        .lidNeedsApproval: "Lid mode is waiting for your approval in System Settings.",
        .lidUnavailable: "Lid mode isn’t available in this build.",
        .lidFailed: "Lid mode couldn’t turn on. Reinstall the helper in Settings.",
        .lidOnBattery: "On battery, lid mode needs “Keep on battery”.",
        .lidSleepStuck: "Sleep is turned off system-wide, and Wakey can’t turn it back on without the helper. Set up the helper in Settings, or run “sudo pmset -a disablesleep 0” in Terminal.",
        .lidOffFailed: "Sleep is turned off system-wide, and the helper couldn’t turn it back on. Reinstall the helper in Settings, or run “sudo pmset -a disablesleep 0” in Terminal.",
        .helperApprovalHint: "In System Settings, turn on Wakey in the list of apps allowed in the background. This updates by itself.",
        .helperFailedFormat: "The lid mode helper reported a problem: %@",

        .keepOnBatteryAction: "Turn on “Keep on battery”",
        .advancedOnFormat: "%d on",
        .expanded: "Expanded",
        .collapsed: "Collapsed",
        .iconOff: "Wakey, off",
        .iconArmed: "Wakey, on, waiting for AI work",
        .iconHolding: "Wakey, keeping the Mac awake",
        .iconAttention: "Wakey, needs attention",
        .listSeparator: ", ",

        .welcomeTitle: "Wakey is in your menu bar",
        .welcomeSubtitle: "It already keeps your Mac awake while AI works. These optional steps make it more dependable.",
        .welcomeLoginCaption: "Wakey starts again after a restart",
        .welcomeLidCaption: "For clamshell mode or a closed lid. Needs your approval once in System Settings.",
        .welcomeAllow: "Allow…",
        .welcomeFooter: "You can change all of this later in Settings.",
        .welcomeDone: "Done",
        .notifyBlocked: "Notifications are turned off for Wakey in System Settings.",
        .notifyOpenSettings: "Open Notification Settings…",
        .notifyAllowed: "Allowed",
        .launchAtLoginRefused: "macOS refused to change the login item.",
        .reportIssue: "Report an Issue…",
        .copyDiagnostics: "Copy Diagnostics",
        .diagnosticsCopied: "Copied",
        .diagnosticsNote: "For bug reports. Contains no prompts or code, and your home folder appears as ~.",
        .notifySubtitleDesktop: "When the timer ends",

        .otherVersionTitle: "Another version of Wakey is running",
        .otherVersionMessage: "Only one Wakey can run at a time. Quit the one that is running and open this one?",
        .otherVersionReplace: "Quit It and Open This One",
        .cancel: "Cancel"
    ]

    static let korean: [L10nKey: String] = [
        .title: "AI가 일하는 동안 깨어 있기",
        .heroOff: "꺼짐 · macOS 기본 설정대로 잠듦",
        .heroIdle: "AI 작업을 기다리는 중",
        .heroRemote: "작업 사이에도 깨어 있는 중",
        .heroWorkingFormat: "%@ 작업 중",
        .activeNow: "지금 유지 중:",
        .nothing: "없음",
        .holdIdle: "잠자기 방지",
        .holdDisplay: "화면 켜두기",
        .holdLid: "덮개 모드",
        .reasonAutoOff: "고급에서 직접 켠 것만 적용돼요.",
        .reasonIdle: "작업 중인 AI가 없어 Wakey는 잠자기를 막지 않아요.",
        .reasonPausedOnBattery: "배터리 사용 중이라 일시 정지했어요. Mac이 잠들\u{00A0}수 있어요.",
        .reasonBatteryFloor: "배터리가 부족해서 잠자기 방지를 해제했어요.",
        .reasonRemoteStandby: "화면은 꺼져도 Mac에 계속 접속할 수 있어요.",
        .reasonClamshell: "클램쉘을 감지해서 덮개 모드도 켰어요. 모니터를 꺼도 잠들지 않아요.",
        .reasonLidAway: "덮개를 닫아도 계속돼요. 작업이 끝나면 바로 잠들어요.",
        .reasonNormal: "화면은 꺼지고 잠겨도 작업은 계속돼요.",
        .lidNeedsHelper: "덮개 모드에는 도우미가 필요해요.",
        .lidTooHot: "Mac이 뜨거워서 덮개 모드를 껐어요.",
        .lidSection: "덮개",
        .situationLidOpen: "열림",
        .situationLidOpenExternal: "열림 · 외장 모니터",
        .situationClamshell: "닫힘 · 외장 모니터",
        .situationLidClosedNoDisplay: "닫힘 · 모니터 없음",
        .lidAwayTitle: "모니터 없이 덮개 닫고도 계속",
        .lidAwaySubtitle: "작업이 끝나면 잠자기 · 발열 주의",
        .timer: "자동으로 끄기",
        .timer30: "30분",
        .timer60: "1시간",
        .timer120: "2시간",
        .timerAlways: "안 함",
        .timerLeftFormat: "%@ 남음",
        .stepAway: "화면 끄고 자리 비움",
        .powerACBatteryFormat: "전원 어댑터 · 배터리 %d%%",
        .powerBatteryFormat: "배터리 · %d%%",
        .detectedWorkingFormat: "감지됨: %@ 작업 중",
        .detectedNone: "감지됨: 작업 중인 AI 없음",
        .blockingFormat: "잠자기를 막는 중: %@",
        .keepOnBatteryFormat: "배터리에서도 유지 (%d%%까지)",
        .advanced: "고급",
        .advancedNote: "켜 두면 AI 작업과 상관없이 계속 유지돼요.",
        .manualIdle: "잠자기 방지",
        .manualIdleSubtitle: "화면은 꺼져도 Mac은 계속 동작",
        .manualDisplay: "화면 켜두기",
        .manualDisplaySubtitle: "화면 보호기와 디스플레이 꺼짐 막기",
        .manualLid: "덮개 닫아도 깨어 있기",
        .manualLidSubtitle: "외장 모니터나 전원 없이도 동작 · 발열 주의",
        .openSettings: "설정…",
        .quit: "Wakey 종료",

        .settingsTitle: "Wakey 설정",
        .tabGeneral: "일반",
        .tabDetection: "감지",
        .tabAbout: "정보",
        .sectionLanguage: "언어와 화면",
        .language: "언어",
        .appearance: "화면 모드",
        .appearanceSystem: "시스템",
        .appearanceLight: "라이트",
        .appearanceDark: "다크",
        .appearanceNote: "시스템은 macOS 설정을 따라요.",
        .sectionBehavior: "동작",
        .launchAtLogin: "로그인 시 실행",
        .launchAtLoginFailed: "로그인 항목을 바꾸지 못했어요. Wakey를 응용 프로그램 폴더로 옮긴 뒤 다시 시도하세요.",
        .remoteStandbySettings: "작업 사이에도 깨어 있기",
        .remoteStandbySubtitle: "원격 접속을 위해 Mac을 깨워 둬요. 화면은 평소처럼 꺼져요.",
        .releaseAfter: "AI 작업이 끝난 뒤 해제",
        .minutesFormat: "%d분",
        .batteryFloor: "배터리가 이만큼 남으면 해제",
        .sectionLid: "덮개 모드",
        .helper: "도우미",
        .helperSubtitle: "시스템 설정에서 한 번만 허용하면 돼요",
        .helperReady: "설치됨",
        .helperNotInstalled: "설치 안 됨",
        .helperNeedsApproval: "허용 대기 중",
        .helperUnavailable: "이 빌드에서는 사용 불가",
        .helperInstall: "설치…",
        .helperUninstall: "제거",
        .helperOpenLoginItems: "로그인 항목 열기…",
        .clamshellAuto: "클램쉘이면 자동으로 켜기",
        .clamshellAutoSubtitle: "모니터를 꺼도 Mac이 잠들지 않아요",
        .thermalGuard: "Mac이 뜨거워지면 끄기",
        .sectionApps: "감지할 앱",
        .appClaude: "Claude",
        .appChatGPT: "ChatGPT (Codex)",
        .appAntigravity: "Antigravity",
        .appTerminal: "터미널 에이전트 (claude, codex)",
        .signalClaude: "앱에서 실행하는 Claude Code의 활동. 아래의 ‘Claude Code 신호’\u{2060}를 추가하면 시작·종료를 정확히 감지",
        .signalChatGPT: "앱에서 실행하는 Codex의 활동",
        .signalAntigravity: "활동으로 추정",
        .signalTerminal: "프로세스 활동",
        .statusWorking: "작업 중",
        .statusIdle: "대기",
        .statusNotRunning: "실행 안 됨",
        .claudeHooks: "Claude Code 신호",
        .claudeHooksSubtitle: "~/.claude/settings.json에 시작·종료 훅을 추가해요. 백업도 남겨요.",
        .claudeHooksOn: "추가됨",
        .claudeHooksAdd: "추가",
        .claudeHooksRemove: "제거",
        .detectionNote: "Wakey는 앱 상태만 확인해요. 프롬프트나 코드는 읽지 않아요.",
        .versionFormat: "버전 %@",
        .whatsNew: "새로운 기능",
        .whatsNew1: "Claude 앱의 Claude Code를 다시 감지해요",
        .whatsNew2: "클램쉘에서 모니터를 꺼도 덮개 모드가 유지돼요",
        .whatsNew3: "Wakey가 하는 일을 메뉴에서 더 분명히 알려 줘요",
        .openChangelog: "전체 변경 내역",
        .openReadme: "README",
        .terminalAgentName: "터미널 에이전트",
        .standbyScope: "유지 시간",
        .standbyAlways: "항상",
        .standbyWhileConnected: "원격 접속(SSH, 화면 공유) 중일 때만",
        .standbyUpTo1Hour: "마지막 작업 후 최대 1시간",
        .standbyUpTo3Hours: "마지막 작업 후 최대 3시간",
        .heroRemoteSession: "원격 접속 중",
        .reasonRemoteSession: "원격으로 접속 중이라 Mac을 깨워 둬요. 화면은 꺼질\u{00A0}수 있어요.",
        .screenSharing: "화면 공유",
        .remoteNone: "원격 접속: 없음",
        .remoteConnectedFormat: "원격 접속: %@ 연결됨",
        .notify: "Mac이 잠들 수 있게 되면 알림",
        .notifySubtitle: "배터리 부족, 과열, 전원 분리, 타이머 종료 때 알려 줘요",
        .noticeBatteryFloorTitle: "배터리 부족",
        .noticeBatteryFloorBodyFormat: "배터리가 %d%%라서 Wakey가 잠자기 방지를 해제했어요. AI 작업이 멈출 수 있어요.",
        .noticeOnBatteryTitle: "배터리 사용 중이라 일시 정지됨",
        .noticeOnBatteryBody: "Wakey가 일시 정지돼서 Mac이 잠들고 AI 작업이 멈출 수 있어요. 계속하려면 ‘배터리에서도 유지’\u{2060}를 켜세요.",
        .noticeHotTitle: "Mac이 뜨거워요",
        .noticeHotBody: "식을 때까지 덮개 모드를 껐어요. 덮개가 닫혀 있으면 Mac이 잠들 수 있어요.",
        .noticeTimerTitle: "타이머 종료",
        .noticeTimerBody: "Wakey가 잠자기 방지를 해제했어요. Mac은 평소처럼 잠들고, 다음에 화면을 깨우면 Wakey가 다시 켜져요.",
        .reasonClamshellWithoutLidMode: "클램쉘을 감지했지만 덮개 모드가 꺼져 있어요. 모니터를 끄면 Mac이 잠들어요.",
        .reasonLidAwayWithoutLidMode: "덮개 모드가 꺼져 있어서 덮개를 닫으면 Mac이 잠들어요.",
        .timerHeaderFormat: "%@ · %@",
        .heroTimerEnded: "꺼짐 · 타이머 종료",
        .reasonTimerEnded: "타이머가 끝나서 잠자기를 허용해요. 다음에 화면을 깨우면 다시 켜져요. 지금 켜려면 스위치를 켜세요.",
        .noticeTimerBodyAutoOff: "Wakey가 잠자기 방지를 해제했어요. Mac은 평소처럼 잠들어요.",
        .heroGraceFormat: "활동 없음 · %d분 더 유지",
        .reasonGrace: "마지막 활동 몇 분 뒤에 Wakey가 잠자기 방지를 해제해요.",
        .heroOffManual: "꺼짐 · 직접 켠 항목 유지 중",
        .reasonManual: "고급에서 직접 켠 항목 때문에 깨어 있어요.",
        .reasonAway: "자리 비움 중이에요. AI 작업이 끝나거나 돌아올 때까지 Mac이 깨어 있어요.",
        // U+2060 (word joiner) keeps a particle on the line of the name or quote it belongs to.
        .reasonIdleOnBattery: "배터리 사용 중에는 ‘배터리에서도 유지’\u{2060}를 켜야 Wakey\u{2060}가 Mac\u{2060}을 깨워 둬요.",
        .reasonOthersBlockFormat: "Wakey는 깨워 두지 않지만, %@ 앱이 직접 잠자기를 막고 있어요.",
        .reasonTimerEndedOthersBlockFormat: "타이머가 끝났지만 %@ 앱이 직접 잠자기를 막고 있어요. 다음에 화면을 깨우면 Wakey\u{2060}가 다시 켜져요. 지금 켜려면 스위치를 켜세요.",
        .customAgents: "다른 터미널 에이전트",
        .customAgentsSubtitle: "명령어 이름을 쉼표로 구분해 적어 주세요(예: aider, opencode, agy). claude, codex처럼 활동을 감지해요.",
        .customAgentsNeedTerminal: "감지하려면 위의 ‘터미널 에이전트’\u{2060}를 켜세요.",
        .hooksInvalidSettings: "~/.claude/settings.json이 올바른 JSON이 아니어서 그대로 두었어요.",
        .hooksUnexpectedSettings: "~/.claude/settings.json의 hooks 항목이 Claude Code 형식과 달라서 그대로 두었어요.",
        .hooksFailedFormat: "Claude Code 신호를 바꾸지 못했어요: %@",
        .lidNeedsApproval: "덮개 모드는 시스템 설정에서 허용해야 켜져요.",
        .lidUnavailable: "이 빌드에서는 덮개 모드를 쓸 수 없어요.",
        .lidFailed: "덮개 모드를 켜지 못했어요. 설정에서 도우미를 다시 설치하세요.",
        .lidOnBattery: "배터리에서는 ‘배터리에서도 유지’\u{2060}를 켜야 덮개 모드가 동작해요.",
        .lidSleepStuck: "시스템 전체에서 잠자기가 꺼져 있는데, 도우미 없이는 Wakey\u{2060}가 다시 켤 수 없어요. 설정에서 도우미를 설치하거나 허용하세요. 터미널에서 ‘sudo pmset -a disablesleep 0’\u{2060}을 실행해도 돼요.",
        .lidOffFailed: "시스템 전체에서 잠자기가 꺼져 있는데, 도우미가 다시 켜지 못했어요. 설정에서 도우미를 다시 설치하세요. 터미널에서 ‘sudo pmset -a disablesleep 0’\u{2060}을 실행해도 돼요.",
        .helperApprovalHint: "시스템 설정의 백그라운드 허용 목록에서 Wakey\u{2060}를 켜세요. 켜면 여기에 바로 반영돼요.",
        .helperFailedFormat: "덮개 모드 도우미에 문제가 생겼어요: %@",

        .keepOnBatteryAction: "‘배터리에서도 유지’ 켜기",
        .advancedOnFormat: "%d개 켜짐",
        .expanded: "펼쳐짐",
        .collapsed: "접힘",
        .iconOff: "Wakey, 꺼짐",
        .iconArmed: "Wakey, 켜짐, AI 작업 대기 중",
        .iconHolding: "Wakey, Mac을 깨워 두는 중",
        .iconAttention: "Wakey, 확인 필요",
        .listSeparator: ", ",

        .welcomeTitle: "Wakey\u{2060}는 메뉴 막대에 있어요",
        .welcomeSubtitle: "AI가 일하는 동안 이미 Mac을 깨워 두고 있어요. 아래 설정을 해 두면 더 든든해요.",
        .welcomeLoginCaption: "재시동해도 Wakey\u{2060}가 다시 켜져요",
        .welcomeLidCaption: "클램쉘이나 덮개를 닫고 쓸 때 필요해요. 시스템 설정에서 한 번만 허용하면 돼요.",
        .welcomeAllow: "허용…",
        .welcomeFooter: "모두 나중에 설정에서 바꿀 수 있어요.",
        .welcomeDone: "완료",
        .notifyBlocked: "시스템 설정에서 Wakey 알림이 꺼져 있어요.",
        .notifyOpenSettings: "알림 설정 열기…",
        .notifyAllowed: "허용됨",
        .launchAtLoginRefused: "macOS\u{2060}가 로그인 항목 변경을 거부했어요.",
        .reportIssue: "문제 신고…",
        .copyDiagnostics: "진단 정보 복사",
        .diagnosticsCopied: "복사됨",
        .diagnosticsNote: "버그 신고용이에요. 프롬프트나 코드는 들어 있지 않고, 홈 폴더는 ~\u{2060}로 표시돼요.",
        .notifySubtitleDesktop: "타이머가 끝나면 알려 줘요",

        .otherVersionTitle: "다른 버전의 Wakey\u{2060}가 실행 중이에요",
        .otherVersionMessage: "Wakey\u{2060}는 한 번에 하나만 실행할 수 있어요. 실행 중인 Wakey\u{2060}를 종료하고 이 버전을 열까요?",
        .otherVersionReplace: "종료하고 이 버전 열기",
        .cancel: "취소"
    ]

    static let japanese: [L10nKey: String] = [
        .title: "AIの作業中はスリープしない",
        .heroOff: "オフ・macOSの標準どおりスリープ",
        .heroIdle: "AIの作業を待機中",
        .heroRemote: "タスクの合間も起きています",
        .heroWorkingFormat: "%@が作業中",
        .activeNow: "作動中:",
        .nothing: "なし",
        .holdIdle: "スリープを防止",
        .holdDisplay: "画面をオンのまま",
        .holdLid: "蓋モード",
        .reasonAutoOff: "「詳細」でオンにした項目だけが適用されます。",
        .reasonIdle: "作業中のAIがないため、\(unbroken("Wakeyはスリープを防止していません。"))",
        .reasonPausedOnBattery: "バッテリー駆動のため一時停止中です。\(unbroken("Macがスリープすることがあります。"))",
        .reasonBatteryFloor: "バッテリー残量が少ないため、\(unbroken("スリープ防止を解除しました。"))",
        .reasonRemoteStandby: "画面は消えても、Macにはずっと接続できます。",
        .reasonClamshell: "クラムシェルを検出したため蓋モードもオンにしました。\(unbroken("外部ディスプレイ"))をオフにしてもスリープしません。",
        .reasonLidAway: "蓋を閉じても続きます。作業が終わるとすぐスリープします。",
        .reasonNormal: "画面が消えてロックされても、作業は続きます。",
        .lidNeedsHelper: "蓋モードにはヘルパーが必要です。",
        .lidTooHot: "Macが熱くなったため、蓋モードをオフにしました。",
        .lidSection: "蓋",
        .situationLidOpen: "開",
        .situationLidOpenExternal: "開・外部ディスプレイ",
        .situationClamshell: "閉・外部ディスプレイ",
        .situationLidClosedNoDisplay: "閉・ディスプレイなし",
        .lidAwayTitle: "ディスプレイなしで蓋を閉じても継続",
        .lidAwaySubtitle: "作業後にスリープ・発熱に注意",
        .timer: "自動でオフ",
        .timer30: "30分",
        .timer60: "1時間",
        .timer120: "2時間",
        .timerAlways: "しない",
        .timerLeftFormat: "残り%@",
        .stepAway: "画面を消して離席",
        .powerACBatteryFormat: "電源アダプタ・バッテリー%d%%",
        .powerBatteryFormat: "バッテリー・%d%%",
        .detectedWorkingFormat: "検出: %@が作業中",
        .detectedNone: "検出: 作業中のAIなし",
        .blockingFormat: "スリープを防止中: %@",
        .keepOnBatteryFormat: "バッテリーでも維持（%d%%まで）",
        .advanced: "詳細",
        .advancedNote: "オンにした項目は、AIの作業に関係なく維持されます。",
        .manualIdle: "スリープを防止",
        .manualIdleSubtitle: "画面が消えてもMacは動作を継続",
        .manualDisplay: "画面をオンのまま",
        .manualDisplaySubtitle: "スクリーンセーバーと画面オフを防止",
        .manualLid: "蓋を閉じてもスリープしない",
        .manualLidSubtitle: "ディスプレイや電源なしでも動作・発熱に注意",
        .openSettings: "設定…",
        .quit: "Wakeyを終了",

        .settingsTitle: "Wakeyの設定",
        .tabGeneral: "一般",
        .tabDetection: "検出",
        .tabAbout: "情報",
        .sectionLanguage: "言語と外観",
        .language: "言語",
        .appearance: "外観",
        .appearanceSystem: "システム",
        .appearanceLight: "ライト",
        .appearanceDark: "ダーク",
        .appearanceNote: "システムはmacOSの設定に従います。",
        .sectionBehavior: "動作",
        .launchAtLogin: "ログイン時に起動",
        .launchAtLoginFailed: "ログイン項目を変更できませんでした。Wakeyをアプリケーションフォルダに移動してから、\(unbroken("もう一度お試しください。"))",
        .remoteStandbySettings: "タスクの合間も起きておく",
        .remoteStandbySubtitle: "リモート接続できるようMacを起こしておきます。画面は消えます。",
        .releaseAfter: "AI作業の終了後に解除",
        .minutesFormat: "%d分",
        .batteryFloor: "バッテリー残量がこれ以下で解除",
        .sectionLid: "蓋モード",
        .helper: "ヘルパー",
        .helperSubtitle: "システム設定で一度だけ許可が必要です",
        .helperReady: "インストール済み",
        .helperNotInstalled: "未インストール",
        .helperNeedsApproval: "許可待ち",
        .helperUnavailable: "このビルドでは利用不可",
        .helperInstall: "インストール…",
        .helperUninstall: "アンインストール",
        .helperOpenLoginItems: "ログイン項目を開く…",
        .clamshellAuto: "クラムシェルでは自動でオン",
        .clamshellAutoSubtitle: "外部ディスプレイをオフにしてもMacはスリープしません",
        .thermalGuard: "Macが熱くなったらオフ",
        .sectionApps: "検出するアプリ",
        .appClaude: "Claude",
        .appChatGPT: "ChatGPT (Codex)",
        .appAntigravity: "Antigravity",
        .appTerminal: "ターミナルのエージェント（claude、codex）",
        .signalClaude: "アプリ内のClaude Codeの稼働状況。下の「Claude Codeの信号」を追加すると\(unbroken("開始・終了を正確に検出"))",
        .signalChatGPT: "アプリ内のCodexの稼働状況",
        .signalAntigravity: "稼働状況から推定",
        .signalTerminal: "プロセスの稼働状況",
        .statusWorking: "作業中",
        .statusIdle: "待機中",
        .statusNotRunning: "未起動",
        .claudeHooks: "Claude Codeの信号",
        .claudeHooksSubtitle: "~/.claude/settings.json に開始・終了のフックを追加します。\(unbroken("バックアップも残します。"))",
        .claudeHooksOn: "追加済み",
        .claudeHooksAdd: "追加",
        .claudeHooksRemove: "削除",
        .detectionNote: "Wakeyはアプリの状態だけを確認します。プロンプトやコードは読みません。",
        .versionFormat: "バージョン %@",
        .whatsNew: "新機能",
        .whatsNew1: "ClaudeアプリのClaude Codeを再び検出できます",
        .whatsNew2: "クラムシェルで外部ディスプレイをオフにしても蓋モードが続きます",
        .whatsNew3: "Wakeyが何をしているか、メニューでわかりやすく伝えます",
        .openChangelog: "すべての変更履歴",
        .openReadme: "README",
        .terminalAgentName: "ターミナルのエージェント",
        .standbyScope: "維持する時間",
        .standbyAlways: "常に",
        .standbyWhileConnected: "リモート接続中（SSH、画面共有）のみ",
        .standbyUpTo1Hour: "最後の作業から最大1時間",
        .standbyUpTo3Hours: "最後の作業から最大3時間",
        .heroRemoteSession: "リモート接続中",
        .reasonRemoteSession: "リモート接続中のため、Macを起こしておきます。\(unbroken("画面は消えることがあります。"))",
        .screenSharing: "画面共有",
        .remoteNone: "リモート接続: なし",
        .remoteConnectedFormat: "リモート接続: %@",
        .notify: "Macがスリープできるようになったら通知",
        .notifySubtitle: "バッテリー不足、高温、電源の取り外し、タイマー終了のときに通知します",
        .noticeBatteryFloorTitle: "バッテリー残量が少なくなりました",
        .noticeBatteryFloorBodyFormat: "バッテリーが%d%%になったため、Wakeyがスリープ防止を解除しました。AIの作業が止まることがあります。",
        .noticeOnBatteryTitle: "バッテリー駆動のため一時停止中です",
        .noticeOnBatteryBody: "Wakeyが一時停止したため、Macがスリープし、AIの作業が止まることがあります。続けるには「バッテリーでも維持」をオンにしてください。",
        .noticeHotTitle: "Macが熱くなっています",
        .noticeHotBody: "冷えるまで蓋モードをオフにしました。蓋が閉じているとMacがスリープすることがあります。",
        .noticeTimerTitle: "タイマーが終了しました",
        .noticeTimerBody: "Wakeyがスリープ防止を解除しました。Macは通常どおりスリープし、次に画面を復帰させるとWakeyは再びオンになります。",
        .reasonClamshellWithoutLidMode: "クラムシェルを検出しましたが、蓋モードはオフです。\(unbroken("外部ディスプレイ"))をオフにするとMacはスリープします。",
        .reasonLidAwayWithoutLidMode: "蓋モードがオフのため、蓋を閉じるとMacはスリープします。",
        .timerHeaderFormat: "%@・%@",
        .heroTimerEnded: "オフ・タイマー終了",
        .reasonTimerEnded: "タイマーが終了したため、スリープを許可しています。\(unbroken("次に画面を復帰させると再びオンになります。"))\(unbroken("今すぐ使うにはスイッチをオンにしてください。"))",
        .noticeTimerBodyAutoOff: "Wakeyがスリープ防止を解除しました。Macは通常どおりスリープします。",
        .heroGraceFormat: "アクティビティなし・あと%d分維持",
        .reasonGrace: "最後のアクティビティから数分後に\(unbroken("スリープ防止を解除します。"))",
        .heroOffManual: "オフ・「詳細」の項目を維持中",
        .reasonManual: "「詳細」でオンにした項目により、スリープしません。",
        .reasonAway: "離席中です。AIの作業が終わるか戻るまで、Macはスリープしません。",
        .reasonIdleOnBattery: "バッテリー駆動中は「バッテリーでも維持」をオンにしないと、\(unbroken("WakeyはMacを起こしておきません。"))",
        .reasonOthersBlockFormat: "Wakeyはスリープを防いでいませんが、%@が独自に\(unbroken("スリープを妨げています。"))",
        .reasonTimerEndedOthersBlockFormat: "タイマーは終了しましたが、%@が独自に\(unbroken("スリープを妨げています。"))\(unbroken("次に画面を復帰させると"))\(unbroken("Wakeyは再びオンになります。"))\(unbroken("今すぐ使うにはスイッチをオンにしてください。"))",
        .customAgents: "ほかのターミナルのエージェント",
        .customAgentsSubtitle: "コマンド名をカンマで区切って入力します（例: aider, opencode, agy）。\(unbroken("claudeやcodexと同じように稼働状況を検出します。"))",
        .customAgentsNeedTerminal: "検出するには、上の「ターミナルのエージェント」をオンにしてください。",
        .hooksInvalidSettings: "~/.claude/settings.json が正しいJSONではないため、変更しませんでした。",
        .hooksUnexpectedSettings: "~/.claude/settings.json の hooks がClaude Codeの形式と異なるため、変更しませんでした。",
        .hooksFailedFormat: "Claude Codeの信号を変更できませんでした: %@",
        .lidNeedsApproval: "蓋モードは、システム設定での許可を待っています。",
        .lidUnavailable: "このビルドでは蓋モードを使えません。",
        .lidFailed: "蓋モードをオンにできませんでした。\(unbroken("設定でヘルパーを再インストールしてください。"))",
        .lidOnBattery: "バッテリー駆動中は「バッテリーでも維持」をオンにしないと蓋モードは動作しません。",
        .lidSleepStuck: "システム全体でスリープがオフになっていて、ヘルパーがないとWakeyは元に戻せません。設定でヘルパーをインストールまたは許可するか、ターミナルで「sudo pmset -a disablesleep 0」を実行してください。",
        .lidOffFailed: "システム全体でスリープがオフになっていて、ヘルパーで元に戻せませんでした。設定でヘルパーを再インストールするか、ターミナルで「sudo pmset -a disablesleep 0」を実行してください。",
        .helperApprovalHint: "システム設定の「バックグラウンドでの実行を許可」で、Wakeyをオンにしてください。\(unbroken("ここには自動で反映されます。"))",
        .helperFailedFormat: "蓋モードのヘルパーで問題が発生しました: %@",

        .keepOnBatteryAction: "「バッテリーでも維持」をオンにする",
        .advancedOnFormat: "%d項目オン",
        .expanded: "展開",
        .collapsed: "折りたたみ",
        .iconOff: "Wakey、オフ",
        .iconArmed: "Wakey、オン、AIの作業待ち",
        .iconHolding: "Wakey、スリープ防止中",
        .iconAttention: "Wakey、確認が必要",
        .listSeparator: "、",

        .welcomeTitle: "Wakeyはメニューバーにあります",
        .welcomeSubtitle: "AIの作業中は、すでにMacを起こしています。次の設定をしておくと、より確実です。",
        .welcomeLoginCaption: "再起動後もWakeyが自動で起動します",
        .welcomeLidCaption: "クラムシェルや蓋を閉じて使うときに必要です。\(unbroken("システム設定で一度だけ許可が必要です。"))",
        .welcomeAllow: "許可…",
        .welcomeFooter: "すべて、あとから設定で変更できます。",
        .welcomeDone: "完了",
        .notifyBlocked: "システム設定でWakeyの通知がオフになっています。",
        .notifyOpenSettings: "通知設定を開く…",
        .notifyAllowed: "許可済み",
        .launchAtLoginRefused: "macOSがログイン項目の変更を拒否しました。",
        .reportIssue: "問題を報告…",
        .copyDiagnostics: "診断情報をコピー",
        .diagnosticsCopied: "コピーしました",
        .diagnosticsNote: "不具合報告用です。プロンプトやコードは含まれず、ホームフォルダは「~」と表示されます。",
        .notifySubtitleDesktop: "タイマー終了のときに通知します",

        .otherVersionTitle: "別のバージョンのWakeyが実行中です",
        .otherVersionMessage: "Wakeyは一度にひとつしか実行できません。実行中のWakeyを終了して、このバージョンを開きますか？",
        .otherVersionReplace: "終了してこのバージョンを開く",
        .cancel: "キャンセル"
    ]

    /// Japanese may break a line between any two characters, which splits words such as ディスプレイ
    /// at the menu's width. Word joiners keep a word or a short sentence on one line.
    private static func unbroken(_ phrase: String) -> String {
        phrase.map(String.init).joined(separator: "\u{2060}")
    }
}
