import AppKit
import Combine
import SwiftUI
import WakeyCore

/// Why adding or removing the Claude Code signals failed. Kept as a value, so the
/// message follows the app's language.
enum HooksError: Equatable {
    case invalidSettings
    case unexpectedHooks
    case failed(String)
}

enum TimerChoice: String, CaseIterable, Identifiable {
    case minutes30, hour1, hours2, always
    var id: String { rawValue }

    var minutes: Int? {
        switch self {
        case .minutes30: return 30
        case .hour1: return 60
        case .hours2: return 120
        case .always: return nil
        }
    }

    var labelKey: L10nKey {
        switch self {
        case .minutes30: return .timer30
        case .hour1: return .timer60
        case .hours2: return .timer120
        case .always: return .timerAlways
        }
    }
}

/// Holds preferences, reads the Mac's state, asks the engine what to block and applies it.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel(applyEffects: true)

    // MARK: Preferences (saved one at a time: one never changed keeps following the default)
    @Published var language: AppLanguage { didSet { save(language.rawValue, Keys.language) } }
    @Published var appearance: AppearanceMode { didSet { save(appearance.rawValue, Keys.appearance); applyAppearance() } }
    @Published private(set) var autoEnabled: Bool { didSet { save(autoEnabled, Keys.autoEnabled) } }
    @Published var lidAway: Bool { didSet { save(lidAway, Keys.lidAway) } }
    @Published var keepOnBattery: Bool {
        didSet {
            if oldValue && !keepOnBattery { batterySettingTightened = true }
            save(keepOnBattery, Keys.keepOnBattery)
        }
    }
    @Published var remoteStandby: Bool {
        didSet {
            if remoteStandby && !oldValue {
                standbySince = clockNow()
                standbyTurnedOn = true
            }
            save(remoteStandby, Keys.remoteStandby)
        }
    }
    @Published var standbyScope: StandbyScope {
        didSet {
            // From "while connected" to "always" turns standby on just the same.
            if remoteStandby && standbyScope != oldValue { standbyTurnedOn = true }
            save(standbyScope.rawValue, Keys.standbyScope)
        }
    }
    @Published var notify: Bool {
        didSet {
            if notify && !oldValue { requestNotifications() }
            save(notify, Keys.notify)
        }
    }
    @Published var clamshellAuto: Bool { didSet { save(clamshellAuto, Keys.clamshellAuto) } }
    @Published var thermalGuard: Bool { didSet { save(thermalGuard, Keys.thermalGuard) } }
    @Published var batteryFloor: Int {
        didSet {
            if batteryFloor > oldValue { batterySettingTightened = true }
            save(batteryFloor, Keys.batteryFloor)
        }
    }
    @Published var releaseMinutes: Int { didSet { save(releaseMinutes, Keys.releaseMinutes) } }
    @Published var watch: WatchSettings {
        didSet {
            for app in AIApp.allCases where watch[app] != oldValue[app] { save(watch[app], Keys.watch(app)) }
        }
    }
    /// Command names of other terminal agents, as typed in Settings › Detection (see `CustomAgents`).
    @Published var customAgents: String { didSet { save(customAgents, Keys.customAgents) } }

    // MARK: Session only (lid mode must never survive a restart by surprise)
    @Published var manualIdle = false { didSet { manualSwitchChanged() } }
    @Published var manualDisplay = false { didSet { manualSwitchChanged() } }
    @Published var manualLid = false { didSet { manualSwitchChanged() } }
    @Published private(set) var timer: TimerChoice = .always
    @Published private(set) var timerEnd: Date?
    @Published private(set) var awayHold = false
    /// The timer ran out, so auto waits until the user is back. Never saved:
    /// a timer must not switch Wakey off for good.
    @Published private(set) var pausedByTimer = false

    // MARK: Detected state
    @Published private(set) var system = SystemState()
    @Published private(set) var ai = AIStatus()
    /// What the engine decided: what Wakey holds and asks the helper for.
    @Published private var applied = Decision()
    /// Incoming remote sessions; only checked when standby depends on them.
    @Published private(set) var remote: Set<RemoteKind> = []
    /// "Stay awake between tasks" is on and its scope applies right now. The battery may still pause it.
    @Published private(set) var standbyActive = false
    /// Minutes until Wakey lets go after the last activity, while that wait is all that still holds.
    @Published private(set) var graceMinutesLeft: Int?
    /// During that wait, when something else holds on afterwards: the reason to give instead of "working".
    @Published private(set) var reasonAfterWait: Reason?
    /// Time left on the timer, shown next to the menu bar icon.
    @Published private(set) var menuBarText: String?
    @Published private(set) var hooksInstalled = false
    @Published private(set) var hooksError: HooksError?
    /// `~/.claude` exists, so the Welcome window offers Claude Code signals.
    @Published private(set) var claudeCodeFound = false
    @Published private(set) var launchAtLogin = false
    @Published private(set) var launchAtLoginFailed = false
    @Published private(set) var notificationPermission = NotificationPermission.notAsked

    /// The tab the Settings window shows. Not saved; the menu opens a tab of its choice.
    @Published var settingsTab = SettingsTab.general

    /// What the last AI sample measured, for `--status`. Not published: it changes with every sample.
    private(set) var agentActivity = AgentActivity()

    let lid = LidController()

    private let applyEffects: Bool
    /// Nothing at all was saved before this start: with `start()`'s checks, a new install (or a 0.1.0
    /// install whose settings were never changed, which can't be told apart; see `start()`).
    private let storedNothing: Bool
    private let defaults = UserDefaults.standard
    private let detector: AIDetector
    private let idleAssertion = PowerAssertion.idleSleep()
    private let displayAssertion = PowerAssertion.displaySleep()
    private var monitor: SystemMonitor?
    private var pollTimer: Timer?
    // With `timerEnd`, the dates the waits are timed with. `clockNow()` moves them when the clock is set.
    private var lastWorkingAt: Date?
    private var standbySince: Date?
    private var awaySince: Date?
    private var clockJumps = ClockJumps()
    /// The user turned standby on since the last pass: that pass says nothing about it (see `SleepNotice.between`).
    private var standbyTurnedOn = false
    /// The user turned "Keep on battery" off or raised the battery floor since the last pass: a hold
    /// that pass lets go of is their own doing (see `SleepNotice.between`).
    private var batterySettingTightened = false
    /// What `applied` was decided from.
    private var lastInput = EngineInput()
    private var batteryNotices = BatteryNoticeLimit()
    /// Whether Wakey may have left sleep disabled. Saved, because lid mode outlives Wakey.
    private var lidOwnership: LidOwnership
    /// The flag was never saved (first start after it was added): take it from the system once.
    private var adoptsLidOwnership: Bool
    private var sleepAfterLidMode = SleepAfterLidMode()
    private var refreshScheduled = false
    private var lastRemoteProbe: Date?
    private var observers: [NSObjectProtocol] = []
    private var lidChanges: AnyCancellable?
    private var activity: NSObjectProtocol?

    init(applyEffects: Bool) {
        self.applyEffects = applyEffects
        detector = AIDetector(removesMarkers: applyEffects)
        let stored = UserDefaults.standard
        // Read before anything is registered or saved. Without a bundle (`swift run`) it can't be told.
        let saved = Bundle.main.bundleIdentifier.map { stored.persistentDomain(forName: $0) ?? [:] }
        storedNothing = applyEffects && saved?.isEmpty == true
        // Until the user picks a language, Wakey speaks the Mac's. A language saved earlier stays.
        let systemLanguage = AppLanguage.preferred()
        stored.register(defaults: [
            Keys.language: systemLanguage.rawValue,
            Keys.appearance: AppearanceMode.system.rawValue,
            Keys.autoEnabled: true,
            Keys.lidAway: false,
            Keys.keepOnBattery: false,
            Keys.remoteStandby: false,
            Keys.standbyScope: StandbyScope.always.rawValue,
            Keys.notify: true,
            Keys.clamshellAuto: true,
            Keys.thermalGuard: true,
            Keys.batteryFloor: 20,
            Keys.releaseMinutes: 5,
            Keys.watchClaude: true,
            Keys.watchChatGPT: true,
            Keys.watchAntigravity: true,
            Keys.watchTerminal: true,
            Keys.customAgents: ""
        ])
        language = AppLanguage(rawValue: stored.string(forKey: Keys.language) ?? "") ?? systemLanguage
        appearance = AppearanceMode(rawValue: stored.string(forKey: Keys.appearance) ?? "") ?? .system
        autoEnabled = stored.bool(forKey: Keys.autoEnabled)
        lidAway = stored.bool(forKey: Keys.lidAway)
        keepOnBattery = stored.bool(forKey: Keys.keepOnBattery)
        remoteStandby = stored.bool(forKey: Keys.remoteStandby)
        standbyScope = StandbyScope(rawValue: stored.string(forKey: Keys.standbyScope) ?? "") ?? .always
        notify = stored.bool(forKey: Keys.notify)
        clamshellAuto = stored.bool(forKey: Keys.clamshellAuto)
        thermalGuard = stored.bool(forKey: Keys.thermalGuard)
        batteryFloor = stored.integer(forKey: Keys.batteryFloor)
        releaseMinutes = stored.integer(forKey: Keys.releaseMinutes)
        watch = WatchSettings(
            claude: stored.bool(forKey: Keys.watchClaude),
            chatGPT: stored.bool(forKey: Keys.watchChatGPT),
            antigravity: stored.bool(forKey: Keys.watchAntigravity),
            terminal: stored.bool(forKey: Keys.watchTerminal)
        )
        customAgents = stored.string(forKey: Keys.customAgents) ?? ""
        let owned = stored.object(forKey: Keys.lidModeOwned) as? Bool
        lidOwnership = LidOwnership(owned: owned ?? false)
        adoptsLidOwnership = owned == nil
        standbySince = remoteStandby ? Date() : nil
        lidChanges = lid.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        lid.onStateChange = { [weak self] in self?.setNeedsRefresh() }
        lid.onTurnedOff = { [weak self] in self?.changeLidOwnership { $0.offConfirmed() } }
    }

    // MARK: Lifecycle

    func start() {
        applyAppearance()
        // Keep polling reliably while the Mac is idle (no App Nap). Sleep is still allowed.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "Wakey watches the lid, power and AI activity"
        )
        hooksInstalled = ClaudeHookInstaller.isInstalled()
        claudeCodeFound = ClaudeHookInstaller.claudeCodeFound
        if applyEffects { ClaudeHookInstaller.updateScriptIfInstalled() }
        launchAtLogin = LoginItem.isEnabled
        // The first refresh below also undoes lid mode that an earlier run left on (see `applyLidMode`).
        lid.refreshStatus()
        // Earlier versions saved a preference only once it changed, so this setup marks an existing
        // install too, and so does a copy that was running when this one opened.
        let firstRun = storedNothing && !OtherInstances.tookOver && !launchAtLogin && !hooksInstalled
            && lid.status != .ready && lid.status != .needsApproval
        if applyEffects {
            Notifier.shared.activate()
            if firstRun {
                // 0.2 asked about notifications at every launch: an answer on record marks one of its
                // installs, which is asked at launch as before. 0.1.0 never asked, so a 0.1.0 install
                // with none of the marks above (it wasn't running when the update was opened) can't be
                // told from a new one: it sees Welcome once after the update and is asked there. That
                // is accepted; no other trace of 0.1.0 is reliable.
                // A new install is asked from the Welcome window, where the question has a context.
                Notifier.shared.readPermission { [weak self] permission in
                    guard let self else { return }
                    if permission == .notAsked {
                        self.showWelcome()
                    } else if self.notify {
                        self.requestNotifications()
                    }
                }
            } else if notify {
                requestNotifications()
            }
            refreshNotificationPermission()
        }

        let monitor = SystemMonitor { [weak self] in self?.setNeedsRefresh() }
        monitor.start()
        self.monitor = monitor

        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.screenDidWake() }
        })

        sampleAI()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        // A second of slack lets macOS group the wake-ups with others.
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        refresh()
    }

    func shutdown() {
        pollTimer?.invalidate()
        idleAssertion.set(false)
        displayAssertion.set(false)
        lid.turnOffSynchronously()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
    }

    /// AI samples over five seconds, for the command-line status report and snapshots.
    func sampleNow() {
        updateSystem()
        lid.refreshStatus()
        hooksInstalled = ClaudeHookInstaller.isInstalled()
        launchAtLogin = LoginItem.isEnabled
        sampleAI()
        Thread.sleep(forTimeInterval: 5)
        sampleAI()
        refresh()
    }

    private func tick() {
        sampleAI()
        refresh()
    }

    private func sampleAI() {
        if let scenario {
            if scenario.ai != ai { ai = scenario.ai }
            return
        }
        let sample = detector.sample(watch: watch, custom: Set(CustomAgents.names(in: customAgents)))
        // Published values are only set when they change, so the menu isn't redrawn every five seconds.
        if sample.status != ai { ai = sample.status }
        agentActivity = sample.activity
    }

    private func updateSystem() {
        let state = scenario?.system ?? SystemProbe.read()
        if state != system { system = state }
    }

    // MARK: Actions

    /// Auto mode as it acts right now: the saved switch, unless the timer paused it.
    var autoEffective: Bool { autoEnabled && !pausedByTimer }

    /// The hero switch. Flipping it either way ends the timer's pause.
    func setAuto(_ on: Bool) {
        pausedByTimer = false
        autoEnabled = on
        stopTimerIfNothingIsOn()
    }

    /// The timer turns things off, so it needs something that is on.
    var canSetTimer: Bool { autoEffective || manualIdle || manualDisplay || manualLid }

    /// The timer chips.
    func setTimer(_ choice: TimerChoice) {
        guard choice == .always || canSetTimer else { return }
        timer = choice
        let now = clockNow()
        timerEnd = choice.minutes.map { now.addingTimeInterval(TimeInterval($0 * 60)) }
        setNeedsRefresh()
    }

    private func manualSwitchChanged() {
        stopTimerIfNothingIsOn()
        setNeedsRefresh()
    }

    /// No countdown beside something the user turned off by hand.
    private func stopTimerIfNothingIsOn() {
        guard !canSetTimer, timer != .always else { return }
        timer = .always
        timerEnd = nil
    }

    func stepAway() {
        awayHold = true
        awaySince = clockNow()
        refresh()
        // On battery the hold may not be allowed, and the screen goes dark all the same.
        if applyEffects, let notice = SleepNotice.blockedByBattery(applied, input: lastInput) {
            announce(notice, decision: applied, input: lastInput)
        }
        DisplayControl.sleepDisplayNow()
    }

    /// The screen woke, so the user is back: the step-away hold and the timer's pause are over.
    private func screenDidWake() {
        // A timer that ran out while the Mac slept ends first, or its pause would begin with the user already back.
        // Without a notice: the user is back, and the pause it would announce ends right below.
        let now = clockNow()
        if let end = timerEnd, now >= end { expireTimer(withNotice: false) }
        guard awayHold || pausedByTimer else { return }
        awayHold = false
        pausedByTimer = false
        refresh()
    }

    func setLaunchAtLogin(_ on: Bool) {
        LoginItem.set(on)
        launchAtLogin = LoginItem.isEnabled
        // Judged by the outcome: removing an item that is already gone throws, and that is no failure.
        launchAtLoginFailed = launchAtLogin != on
    }

    /// The location is to blame only when Wakey really runs from outside the Applications folders.
    var launchAtLoginFailedText: String {
        t(installLocation.isApplicationsFolder ? .launchAtLoginRefused : .launchAtLoginFailed)
    }

    var installLocation: InstallLocation {
        InstallLocation(bundlePath: Bundle.main.bundleURL.path, home: NSHomeDirectory())
    }

    /// Reads again what may have changed outside Wakey, in System Settings or Claude Code, and drops
    /// errors left from an earlier attempt. Called when the Settings or Welcome window comes to the front.
    func refreshSetupState() {
        launchAtLogin = LoginItem.isEnabled
        launchAtLoginFailed = false
        hooksInstalled = ClaudeHookInstaller.isInstalled()
        // Hooks that arrived while Wakey ran (synced settings) or a script deleted since: shown as added, so make it true.
        if applyEffects { ClaudeHookInstaller.updateScriptIfInstalled() }
        hooksError = nil
        claudeCodeFound = ClaudeHookInstaller.claudeCodeFound
        lid.refreshStatus()
        refreshNotificationPermission()
    }

    /// Turned off for Wakey in System Settings: the switch alone would promise notices that never come.
    var notificationsBlocked: Bool { notificationPermission == .denied }

    /// When notices come. A desktop has no battery, and the heat notice is about lid mode, which needs a lid.
    var notifySubtitle: String { t(system.hasBattery ? .notifySubtitle : .notifySubtitleDesktop) }

    func requestNotifications() {
        guard applyEffects else { return }
        Notifier.shared.requestPermission { [weak self] in self?.refreshNotificationPermission() }
    }

    private func refreshNotificationPermission() {
        guard applyEffects else { return }
        Notifier.shared.readPermission { [weak self] permission in
            guard let self, permission != self.notificationPermission else { return }
            self.notificationPermission = permission
        }
    }

    func openNotificationSettings() {
        Notifier.shared.openSettings()
    }

    func installHooks() {
        changeHooks(ClaudeHookInstaller.install)
    }

    func removeHooks() {
        changeHooks(ClaudeHookInstaller.remove)
    }

    private func changeHooks(_ change: () throws -> Void) {
        do {
            try change()
            hooksError = nil
        } catch ClaudeSettingsError.invalidJSON {
            hooksError = .invalidSettings
        } catch ClaudeSettingsError.unexpectedHooks {
            hooksError = .unexpectedHooks
        } catch {
            hooksError = .failed(error.localizedDescription)
        }
        hooksInstalled = ClaudeHookInstaller.isInstalled()
    }

    /// Cleans up the other agents' names once the user is done typing them.
    func commitCustomAgents() {
        let normalized = CustomAgents.normalized(customAgents)
        if normalized != customAgents { customAgents = normalized }
    }

    func openSettings(_ tab: SettingsTab? = nil) {
        if let tab { settingsTab = tab }
        SettingsWindowController.shared.show(model: self)
    }

    /// The lid card's Install… button. Errors are only shown in Settings, so it opens there after one.
    func installHelper() {
        lid.install()
        if lid.lastError != nil { openSettings(.lid) }
    }

    /// Shown once, on a new install; Wakey otherwise has no window at launch.
    private func showWelcome() {
        defaults.set(true, forKey: Keys.welcomeShown)
        WelcomeWindowController.shared.show(model: self)
    }

    /// A new install is asked about notifications when the Welcome window closes at the latest,
    /// unless the user already answered there.
    func welcomeClosed() {
        guard applyEffects, notify else { return }
        Notifier.shared.readPermission { [weak self] permission in
            guard let self, permission == .notAsked, self.notify else { return }
            self.requestNotifications()
        }
    }

    /// A page of the repository: the changelog and the README there are rendered and current.
    func openRepository(_ path: String) {
        NSWorkspace.shared.open(Brand.repositoryURL.appendingPathComponent(path))
    }

    var readmePath: String {
        switch language {
        case .english: return "blob/main/README.md"
        case .korean: return "blob/main/README.ko.md"
        case .japanese: return "blob/main/README.ja.md"
        }
    }

    func copyDiagnostics() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(diagnosticsReport, forType: .string)
    }

    /// The Lid mode tab. A Mac without a lid has no use for it, unless a helper is there to remove,
    /// or sleep was left disabled and the tab says what to do.
    var showsLidSettings: Bool {
        system.hasLid || lid.status == .ready || lid.status == .needsApproval || lidIssue != nil
    }

    // MARK: Decide and apply

    func setNeedsRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.refreshScheduled = false
            self?.refresh()
        }
    }

    /// The time to start or check a wait at. First the waits' dates move with any change to the clock
    /// since the last call, so a clock set back doesn't make a wait longer, nor one set forward
    /// shorter (see `ClockJumps`).
    private func clockNow() -> Date {
        let now = Date()
        let jump = clockJumps.jump(now: now, steady: ClockJumps.steadyNow)
        guard jump != 0 else { return now }
        lastWorkingAt = lastWorkingAt?.addingTimeInterval(jump)
        awaySince = awaySince?.addingTimeInterval(jump)
        standbySince = standbySince?.addingTimeInterval(jump)
        timerEnd = timerEnd?.addingTimeInterval(jump)
        return now
    }

    func refresh() {
        let now = clockNow()
        if let end = timerEnd, now >= end {
            expireTimer(withNotice: TimerEnd.foundOnTime(end: end, now: now, lastWake: SystemProbe.lastWake()))
        }
        updateSystem()
        lid.refreshStatus()
        if adoptsLidOwnership {
            // Before the flag existed, Wakey turned any `disablesleep 1` off at launch when the helper was
            // ready; the first start takes over a setting a registered helper may have left (see `adopted`).
            adoptsLidOwnership = false
            lidOwnership = LidOwnership.adopted(sleepDisabled: system.sleepDisabled, helper: lid.status)
            saveLidOwnership()
        }

        if ai.isWorking { lastWorkingAt = now }
        let recentlyWorking = ReleaseWait.runs(lastWork: lastWorkingAt, releaseMinutes: releaseMinutes, now: now)
        if awayHold, let awaySince,
           StepAway.shouldEnd(since: awaySince, lastWork: lastWorkingAt, releaseMinutes: releaseMinutes, now: now) {
            awayHold = false
        }

        updateRemoteSessions(now: now)
        let lastActivity = [lastWorkingAt, standbySince].compactMap { $0 }.max()
        let standbyNow = remoteStandby && Standby.isActive(
            scope: standbyScope, remoteConnected: !remote.isEmpty, lastActivity: lastActivity, now: now
        )
        if standbyNow != standbyActive { standbyActive = standbyNow }
        let label = timerEnd.map { Self.shortDuration(minutes: minutesLeft(until: $0), language: language) }
        if label != menuBarText { menuBarText = label }

        var input = EngineInput()
        input.autoEnabled = autoEffective
        input.remoteStandby = standbyNow
        input.keepOnBattery = keepOnBattery
        input.batteryFloor = batteryFloor
        input.lidAway = lidAwayInEffect
        input.clamshellAuto = clamshellAuto
        input.thermalGuard = thermalGuard
        input.manualIdle = manualIdle
        input.manualDisplay = manualDisplay
        input.manualLid = manualLidInEffect
        input.awayHold = awayHold
        input.aiWorking = ai.isWorking || recentlyWorking
        input.onBattery = system.onBattery
        input.batteryPercent = system.batteryPercent
        input.lidClosed = system.lidClosed
        input.externalDisplay = system.externalDisplay
        input.thermalHot = system.thermalHot
        // A failing helper counts as missing until its backoff ends, so the menu doesn't promise lid
        // mode, unless the helper confirmed lid mode on and only an off failed.
        input.helperReady = LidFailures.helperReady(lid.status, failing: lid.failing, lidOn: lid.isOn)
        input.clamshellLidModeWasOn = applied.clamshellLidMode

        let previous = applied
        let previousInput = lastInput
        let next = Engine.decide(input)
        let standbyClicked = standbyTurnedOn
        let batteryClicked = batterySettingTightened
        standbyTurnedOn = false
        batterySettingTightened = false
        if next != previous { applied = next }
        lastInput = input
        // Read like `decision`, so the retry after a failed "on" doesn't change the hero's text.
        // (`lid.lastFailedRequest` reads the same after `applyLidMode`: wanting lid mode on keeps a failed on.)
        let shownInput = LidFailures.shownInput(input, lidOn: lid.isOn, lastFailedRequest: lid.lastFailedRequest)
        let grace = ReleaseWait.minutesLeft(
            input: shownInput, detectedWorking: ai.isWorking, lastWork: lastWorkingAt, releaseMinutes: releaseMinutes, now: now
        )
        if grace != graceMinutesLeft { graceMinutesLeft = grace }
        let after = ReleaseWait.reasonAfter(input: shownInput, detectedWorking: ai.isWorking)
        if after != reasonAfterWait { reasonAfterWait = after }

        guard applyEffects else { return }
        batteryNotices.update(onBattery: system.onBattery, batteryFloor: batteryFloor, batteryPercent: system.batteryPercent)
        if let notice = SleepNotice.between(
            previous, next, previousInput: previousInput, input: input,
            standbyTurnedOn: standbyClicked, batterySettingTightened: batteryClicked
        ) {
            announce(notice, decision: next, input: input)
        }
        idleAssertion.set(next.holdIdle)
        displayAssertion.set(next.holdDisplay)
        applyLidMode(previous: previous, next: next, now: now)
    }

    /// Whether remote sessions are looked for, and the menu shows the line about them.
    var watchesRemoteSessions: Bool {
        Standby.watchesRemoteSessions(standbyOn: remoteStandby, scope: standbyScope, autoEnabled: autoEffective)
    }

    /// Looks for remote sessions only while they can matter, and then about every third tick (ticks
    /// are 5 s apart, give or take the timer's second of slack), keeping the last value in between.
    private func updateRemoteSessions(now: Date) {
        guard watchesRemoteSessions else {
            // Looked for again at once when they matter again.
            lastRemoteProbe = nil
            if !remote.isEmpty { remote = [] }
            return
        }
        if let last = lastRemoteProbe, WallClock.isWithin(14, since: last, now: now) { return }
        lastRemoteProbe = now
        let sessions = scenario?.remote ?? RemoteProbe.read()
        if sessions != remote { remote = sessions }
    }

    /// Asks the helper for lid mode, undoes lid mode that Wakey left on, and puts the Mac to sleep
    /// once lid mode has ended with the lid closed and no display.
    private func applyLidMode(previous: Decision, next: Decision, now: Date) {
        // Saved before the helper is asked: if Wakey or the Mac goes down with lid mode on, the next start undoes it.
        if next.lidMode { changeLidOwnership { $0.willAskForLidMode() } }
        lid.set(next.lidMode)
        let forceOff = changeLidOwnership {
            $0.update(
                sleepDisabled: system.sleepDisabled, lidModeWanted: next.lidMode, lidOn: lid.isOn,
                // A failed request, a timed-out off included, is not followed by a forced off before its backoff ends.
                requestPending: lid.requestPending, helperReady: lid.status == .ready && !lid.failing, now: now
            )
        }
        if forceOff { lid.forceOff() }

        // "Keep going with the lid closed": once the work is done, sleep right away. macOS refuses the
        // request until the helper has turned lid mode off, so it waits for that and is repeated.
        // A failing helper alone doesn't count as the end of lid mode.
        let helperOff = lid.status != .ready || (!lid.isOn && !lid.requestPending)
        let lidModeWanted = SleepAfterLidMode.lidModeWanted(next)
        if sleepAfterLidMode.update(
            lidModeEnded: SleepAfterLidMode.lidModeWanted(previous) && !lidModeWanted, lidModeWanted: lidModeWanted,
            lidClosed: system.lidClosed, externalDisplay: system.externalDisplay,
            helperOff: helperOff, sleepDisabled: system.sleepDisabled, now: now
        ) {
            DisplayControl.sleepNow()
        }
    }

    /// Lid mode goes off first only if Wakey may have turned it on, so a `pmset disablesleep 1`
    /// the user ran is left alone.
    func uninstallHelper() {
        lid.uninstall(mayHaveDisabledSleep: lidOwnership.owned)
    }

    /// Changes the ownership flag, and saves it if it changed.
    @discardableResult
    private func changeLidOwnership<Result>(_ change: (inout LidOwnership) -> Result) -> Result {
        let wasOwned = lidOwnership.owned
        let result = change(&lidOwnership)
        if lidOwnership.owned != wasOwned { saveLidOwnership() }
        return result
    }

    /// Models made for `--status` and `--snapshot` never save it.
    private func saveLidOwnership() {
        guard applyEffects else { return }
        defaults.set(lidOwnership.owned, forKey: Keys.lidModeOwned)
    }

    /// The timer ran out: let go of everything. For auto this is a pause until the
    /// user is back, never a saved preference, so `autoEnabled` stays as it was set.
    private func expireTimer(withNotice: Bool) {
        if applyEffects, withNotice { post(.timerEnded) }
        timer = .always
        timerEnd = nil
        manualIdle = false
        manualDisplay = false
        manualLid = false
        awayHold = false
        pausedByTimer = autoEnabled
    }

    /// Posts a notice, but each battery notice only once per unplugged stretch (see `BatteryNoticeLimit`).
    /// - Parameter input: what `decision` was decided from.
    private func announce(_ notice: SleepNotice, decision: Decision, input: EngineInput) {
        guard batteryNotices.allows(notice, decision: decision, input: input) else { return }
        batteryNotices.record(notice, decision: decision, input: input, posted: post(notice))
    }

    /// Whether the notification went out.
    @discardableResult
    private func post(_ notice: SleepNotice) -> Bool {
        guard notify else { return false }
        switch notice {
        case .batteryFloor:
            return Notifier.shared.post(notice, title: t(.noticeBatteryFloorTitle), body: f(.noticeBatteryFloorBodyFormat, system.batteryPercent ?? batteryFloor))
        case .onBattery:
            return Notifier.shared.post(notice, title: t(.noticeOnBatteryTitle), body: t(.noticeOnBatteryBody))
        case .tooHot:
            return Notifier.shared.post(notice, title: t(.noticeHotTitle), body: t(.noticeHotBody))
        case .timerEnded:
            // Only promise that Wakey comes back when there is an auto mode to come back to.
            return Notifier.shared.post(notice, title: t(.noticeTimerTitle), body: t(autoEnabled ? .noticeTimerBody : .noticeTimerBodyAutoOff))
        }
    }

    /// Saves the one preference that changed.
    private func save(_ value: Any, _ key: String) {
        // Models made for `--status` and `--snapshot` must not change the user's settings.
        if applyEffects { defaults.set(value, forKey: key) }
        setNeedsRefresh()
    }

    private func applyAppearance() {
        guard NSApp != nil else { return }
        switch appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    // MARK: Text for the views

    func t(_ key: L10nKey) -> String { L10n.string(key, reportLanguage ?? language) }

    func f(_ key: L10nKey, _ arguments: CVarArg...) -> String {
        String(format: t(key), locale: Locale(identifier: (reportLanguage ?? language).rawValue), arguments: arguments)
    }

    /// Set while a report is written: reports are in English, whatever the app's language.
    private var reportLanguage: AppLanguage?

    private func inEnglish(_ text: () -> String) -> String {
        reportLanguage = .english
        defer { reportLanguage = nil }
        return text()
    }

    var colorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    func name(of app: AIApp) -> String {
        switch app {
        case .claude: return "Claude"
        case .chatGPT: return "ChatGPT"
        case .antigravity: return "Antigravity"
        case .terminal: return t(.terminalAgentName)
        }
    }

    private var workingNames: String {
        AIApp.allCases.filter { ai.working.contains($0) }.map(name(of:)).joined(separator: t(.listSeparator))
    }

    private var holdingNames: String {
        AIApp.allCases.filter { ai.holdingSleep.contains($0) }.map(name(of:)).joined(separator: t(.listSeparator))
    }

    /// The decision as the menu shows it: lid mode isn't promised while the retry after a failed "on"
    /// waits for the helper (`LidFailures.shown`).
    var decision: Decision {
        LidFailures.shown(applied, input: lastInput, lidOn: lid.isOn, lastFailedRequest: lid.lastFailedRequest)
    }

    /// The state the hero card puts into words. The rules are in WakeyCore, where they are tested.
    private var hero: HeroText {
        var hero = HeroText()
        hero.decision = decision
        hero.reasonAfterWait = reasonAfterWait
        hero.graceMinutesLeft = graceMinutesLeft
        hero.autoEnabled = autoEffective
        hero.pausedByTimer = pausedByTimer
        hero.detectedWorking = ai.isWorking
        hero.standbyActive = standbyActive
        hero.standbyScope = standbyScope
        hero.othersBlockSleep = !ai.holdingSleep.isEmpty
        hero.onBattery = system.onBattery
        hero.batteryPercent = system.batteryPercent
        hero.batteryFloor = batteryFloor
        hero.keepOnBattery = keepOnBattery
        return hero
    }

    /// Fills in the names and numbers that the hero's format strings ask for.
    private func heroText(_ key: L10nKey) -> String {
        switch key {
        case .heroWorkingFormat: return f(key, workingNames)
        case .heroGraceFormat: return f(key, graceMinutesLeft ?? 0)
        case .reasonOthersBlockFormat, .reasonTimerEndedOthersBlockFormat: return f(key, holdingNames)
        default: return t(key)
        }
    }

    var heroLine: String { heroText(hero.line) }

    var holdText: String {
        var parts: [String] = []
        if decision.holdIdle { parts.append(t(.holdIdle)) }
        if decision.holdDisplay { parts.append(t(.holdDisplay)) }
        if decision.lidMode { parts.append(t(.holdLid)) }
        return parts.isEmpty ? t(.nothing) : parts.joined(separator: " + ")
    }

    var reasonText: String { heroText(hero.reason) }

    /// The battery stopped what was asked for: a warning sign goes before the reason.
    var reasonWarns: Bool { hero.warns }

    /// "Keep on battery" is off and would let Wakey hold, so the menu can offer it next to the reason.
    var canOfferKeepOnBattery: Bool { hero.canOfferKeepOnBattery }

    /// The lid switches as they act. A Mac without a lid has nothing to keep going with, so a value
    /// saved on a laptop (or migrated from one) asks for nothing behind controls the menu hides.
    private var lidAwayInEffect: Bool { lidAway && system.hasLid }
    private var manualLidInEffect: Bool { manualLid && system.hasLid }

    /// Switches under Advanced that are on, for the summary on its header.
    var manualSwitchCount: Int { [manualIdle, manualDisplay, manualLidInEffect].filter { $0 }.count }

    /// What keeps lid mode from working, shown under the lid switch. The rules are in WakeyCore.
    var lidIssue: LidIssue? {
        var facts = LidIssue.Facts()
        facts.decision = decision
        facts.lidAway = lidAwayInEffect
        facts.manualLid = manualLidInEffect
        facts.autoEnabled = autoEffective
        facts.onBattery = system.onBattery
        facts.batteryPercent = system.batteryPercent
        facts.batteryFloor = batteryFloor
        facts.keepOnBattery = keepOnBattery
        facts.helper = lid.status
        facts.helperFailing = lid.failing
        facts.helperLastRequestFailed = lid.lastRequestFailed
        facts.lidOn = lid.isOn
        facts.sleepDisabled = system.sleepDisabled
        facts.lidModeOwned = lidOwnership.owned
        return LidIssue.current(facts)
    }

    func lidIssueText(_ issue: LidIssue) -> String {
        switch issue {
        case .needsInstall: return t(.lidNeedsHelper)
        case .needsApproval: return t(.lidNeedsApproval)
        case .unavailable: return t(.lidUnavailable)
        case .failed: return t(.lidFailed)
        case .tooHot: return t(.lidTooHot)
        case .onBattery: return t(.lidOnBattery)
        case .sleepStuck: return t(.lidSleepStuck)
        case .offFailed: return t(.lidOffFailed)
        }
    }

    var situationText: String {
        switch Situation(lidClosed: system.lidClosed, externalDisplay: system.externalDisplay) {
        case .lidOpen: return t(.situationLidOpen)
        case .lidOpenExternal: return t(.situationLidOpenExternal)
        case .clamshell: return t(.situationClamshell)
        case .lidClosedNoDisplay: return t(.situationLidClosedNoDisplay)
        }
    }

    /// Shown only on a Mac with a battery: a desktop is always on its power supply.
    var powerText: String {
        let percent = system.batteryPercent ?? 0
        return f(system.onBattery ? .powerBatteryFormat : .powerACBatteryFormat, percent)
    }

    var detectedText: String {
        ai.isWorking ? f(.detectedWorkingFormat, workingNames) : t(.detectedNone)
    }

    var blockingText: String {
        var names = AIApp.allCases.filter { ai.holdingSleep.contains($0) }.map(name(of:))
        if decision.isActive { names.append("Wakey") }
        return f(.blockingFormat, names.isEmpty ? t(.nothing) : names.joined(separator: t(.listSeparator)))
    }

    /// "Turn off after · 1h 59m left", with the time written as in the menu bar.
    /// Only the title while no timer runs: the selected chip already says "Never".
    var timerHeader: String {
        guard canSetTimer, let end = timerEnd else { return t(.timer) }
        return f(.timerHeaderFormat, t(.timer), f(.timerLeftFormat, Self.shortDuration(minutes: minutesLeft(until: end), language: language)))
    }

    /// The menu bar icon's state. The rules are in WakeyCore.
    var presence: MenuBarPresence {
        MenuBarPresence(decision: decision, autoEnabled: autoEffective, lidIssue: lidIssue)
    }

    /// What VoiceOver says for the menu bar icon, with the time left on the timer spelled out.
    var menuBarAccessibilityLabel: String {
        let state: String
        switch presence {
        case .off: state = t(.iconOff)
        case .armed: state = t(.iconArmed)
        case .holding: state = t(.iconHolding)
        case .attention: state = t(.iconAttention)
        }
        guard let end = timerEnd else { return state }
        let left = Self.duration(minutes: minutesLeft(until: end), language: language, style: .full)
        return state + t(.listSeparator) + f(.timerLeftFormat, left)
    }

    private func minutesLeft(until end: Date) -> Int {
        max(1, Int((end.timeIntervalSinceNow / 60).rounded(.up)))
    }

    /// "1h 5m", "1시간 5분", "1時間5分".
    static func shortDuration(minutes: Int, language: AppLanguage) -> String {
        duration(minutes: minutes, language: language, style: .abbreviated)
    }

    /// `.full` spells the units out ("1 hour, 5 minutes"), for VoiceOver.
    private static func duration(minutes: Int, language: AppLanguage, style: DateComponentsFormatter.UnitsStyle) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = minutes >= 60 ? [.hour, .minute] : [.minute]
        formatter.unitsStyle = style
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: language.rawValue)
        formatter.calendar = calendar
        return formatter.string(from: TimeInterval(minutes * 60)) ?? "\(minutes)"
    }

    /// Who is connected remotely, for the status line under "Stay awake between tasks".
    var remoteText: String {
        let names = RemoteKind.allCases.filter { remote.contains($0) }.map { kind -> String in
            switch kind {
            case .ssh: return "SSH"
            case .screenSharing: return t(.screenSharing)
            }
        }
        return names.isEmpty ? t(.remoteNone) : f(.remoteConnectedFormat, names.joined(separator: t(.listSeparator)))
    }

    func standbyScopeText(_ scope: StandbyScope) -> String {
        switch scope {
        case .always: return t(.standbyAlways)
        case .whileConnected: return t(.standbyWhileConnected)
        case .upTo1Hour: return t(.standbyUpTo1Hour)
        case .upTo3Hours: return t(.standbyUpTo3Hours)
        }
    }

    var hooksErrorText: String? {
        switch hooksError {
        case .invalidSettings: return t(.hooksInvalidSettings)
        case .unexpectedHooks: return t(.hooksUnexpectedSettings)
        case .failed(let message): return f(.hooksFailedFormat, message)
        case nil: return nil
        }
    }

    func statusText(for app: AIApp) -> String {
        if ai.working.contains(app) { return t(.statusWorking) }
        return ai.running.contains(app) ? t(.statusIdle) : t(.statusNotRunning)
    }

    var helperStatusText: String {
        switch lid.status {
        case .ready: return t(.helperReady)
        case .notInstalled: return t(.helperNotInstalled)
        case .needsApproval: return t(.helperNeedsApproval)
        case .unavailable: return t(.helperUnavailable)
        }
    }

    /// The app's language before a model exists: the one picked in Settings, else the Mac's.
    static var savedLanguage: AppLanguage {
        UserDefaults.standard.string(forKey: Keys.language).flatMap(AppLanguage.init(rawValue:)) ?? .preferred()
    }

    /// "dev" outside an app bundle (`swift run`), which has no version.
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "dev"
    }

    /// Status lines for `Wakey --status`, in English.
    var statusReport: String {
        let remoteSessions = RemoteProbe.read()
        let lines = [
            "has lid: \(system.hasLid), has battery: \(system.hasBattery)",
            "lid closed: \(system.lidClosed)",
            "external display: \(system.externalDisplay)",
            "power: \(system.onBattery ? "battery" : "AC"), battery: \(system.batteryPercent.map { "\($0)%" } ?? "none")",
            "thermal hot: \(system.thermalHot)",
            "helper: \(lid.status)",
            "lid mode: helper on=\(lid.isOn) pending=\(lid.requestPending) failing=\(lid.failing)",
            "sleep disabled: \(system.sleepDisabled), owned by Wakey: \(lidOwnership.owned)",
            "lid issue: \(lidIssue?.rawValue ?? "none")",
            "claude hooks: \(hooksInstalled ? "installed" : "not installed")",
            "AI running: \(AIApp.allCases.filter { ai.running.contains($0) }.map(\.rawValue))",
            "AI working: \(AIApp.allCases.filter { ai.working.contains($0) }.map(\.rawValue))",
            "AI holding sleep: \(AIApp.allCases.filter { ai.holdingSleep.contains($0) }.map(\.rawValue))",
            "agent activity: \(AIApp.allCases.compactMap { app in agentActivity.apps[app].map { "\(app.rawValue) \(String(format: "%.1f", $0))%" } })",
            "custom agents: \(customAgentsReport)",
            "remote sessions: \(RemoteKind.allCases.filter { remoteSessions.contains($0) }.map(\.rawValue))",
            "standby: \(remoteStandby ? "\(standbyScope.rawValue), holding=\(hero.standbyHolds)" : "off")",
            "auto: \(pausedByTimer ? "paused by timer" : autoEnabled ? "on" : "off")",
            "timer: \(timerEnd.map { "\(timer.rawValue), \(minutesLeft(until: $0)) min left" } ?? "off")",
            "manual switches: idle=\(manualIdle) display=\(manualDisplay) lid=\(manualLid)",
            "step away: \(awayHold ? "holding" : "off")",
            "release wait: \(graceMinutesLeft.map { "\($0) min left" } ?? reasonAfterWait.map { "running, \($0.rawValue) holds on after it" } ?? "none")",
            "decision: idle=\(applied.holdIdle) display=\(applied.holdDisplay) lid=\(applied.lidMode) needsHelper=\(applied.lidNeedsHelper) reason=\(applied.reason.rawValue)",
            "menu: \(inEnglish { "\(heroLine) | \(holdText) | \(reasonText)" })",
            "menu bar: \(presence.rawValue)",
            "other instances: \(OtherInstances.running().count)"
        ]
        return lines.joined(separator: "\n")
    }

    /// For bug reports: plain English, with no user name, no paths in the home folder and no process arguments.
    var diagnosticsReport: String {
        let preferences = [
            "language=\(language.rawValue)", "appearance=\(appearance.rawValue)", "autoEnabled=\(autoEnabled)",
            "lidAway=\(lidAway)", "keepOnBattery=\(keepOnBattery)", "batteryFloor=\(batteryFloor)",
            "remoteStandby=\(remoteStandby)", "standbyScope=\(standbyScope.rawValue)", "releaseMinutes=\(releaseMinutes)",
            "notify=\(notify)", "clamshellAuto=\(clamshellAuto)", "thermalGuard=\(thermalGuard)",
            "watch=\(AIApp.allCases.filter { watch[$0] }.map(\.rawValue))", "customAgents=\(CustomAgents.names(in: customAgents))"
        ]
        let lines = [
            "Wakey \(Self.version) (build \(Self.build))",
            "macOS \(Self.macOSVersion)",
            "Mac model: \(Self.sysctlString("hw.model") ?? "unknown")",
            "location: \(installLocation.rawValue)",
            "preferences: \(preferences.joined(separator: " "))",
            "launch at login: \(launchAtLogin)",
            "notifications: \(notificationPermission.rawValue)",
            "helper last error: \(helperErrorReport)",
            statusReport
        ]
        // An error message may name a file in the home folder, and that path names the user.
        return lines.joined(separator: "\n").replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    /// The error's domain and code first: its message is in the Mac's language.
    private var helperErrorReport: String {
        guard let message = lid.lastError else { return "none" }
        return lid.lastErrorCode.map { "\($0): \(message)" } ?? message
    }

    /// "14.6.1 (23G93)". `operatingSystemVersionString` is in the user's language.
    private static var macOSVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let number = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        return sysctlString("kern.osversion").map { "\(number) (\($0))" } ?? number
    }

    /// A text value such as `hw.model` ("Mac15,6").
    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var value = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return String(cString: value)
    }

    /// Activity of each command name the user added, for `--status`.
    private var customAgentsReport: String {
        let names = CustomAgents.names(in: customAgents)
        guard watch.terminal || names.isEmpty else { return "\(names), not watched (terminal agents are off)" }
        return "\(names.map { name in agentActivity.custom[name].map { "\(name) \(String(format: "%.1f", $0))%" } ?? "\(name) not running" })"
    }

    // MARK: Snapshots

    /// A made-up state for `--snapshot`: what the probes would report, and the session state the
    /// menu can't set directly. Preferences and switches are set on the model as usual.
    struct Scenario {
        var system = SystemState()
        var ai = AIStatus()
        var helper = HelperStatus.ready
        /// The helper's last request failed and its backoff is running.
        var helperFailing = false
        var remote: Set<RemoteKind> = []
        /// An AI stopped working this many minutes ago (the release wait).
        var lastWorkMinutesAgo: Int?
        var timer = TimerChoice.always
        var timerMinutesLeft = 0
        var pausedByTimer = false
        var awayHold = false
        // Setup state for the Settings and Welcome windows.
        var helperError: String?
        var notifications = NotificationPermission.allowed
        var launchAtLoginFailed = false
        var hooksInstalled = false
        var hooksError: HooksError?
        var claudeCodeFound = true
    }

    /// Only ever set on a model that applies nothing; `refresh()` then reads it instead of the Mac.
    private var scenario: Scenario?

    /// Freezes a model made for `--snapshot` on a scenario. The real app must always see the Mac as
    /// it is, so a model that applies its decisions ignores this.
    func freeze(_ scenario: Scenario) {
        guard !applyEffects else { return }
        self.scenario = scenario
        lid.freeze(status: scenario.helper, failing: scenario.helperFailing, lastError: scenario.helperError)
        notificationPermission = scenario.notifications
        launchAtLoginFailed = scenario.launchAtLoginFailed
        hooksInstalled = scenario.hooksInstalled
        hooksError = scenario.hooksError
        claudeCodeFound = scenario.claudeCodeFound
        system = scenario.system
        ai = scenario.ai
        let now = Date()
        lastWorkingAt = scenario.lastWorkMinutesAgo.map { now.addingTimeInterval(TimeInterval(-$0 * 60)) }
        timer = scenario.timer
        timerEnd = scenario.timer == .always ? nil : now.addingTimeInterval(TimeInterval(scenario.timerMinutesLeft * 60))
        pausedByTimer = scenario.pausedByTimer
        awayHold = scenario.awayHold
        awaySince = scenario.awayHold ? now : nil
    }

    private enum Keys {
        static let language = "language"
        static let appearance = "appearance"
        static let autoEnabled = "autoEnabled"
        static let lidAway = "lidAway"
        static let keepOnBattery = "keepOnBattery"
        static let remoteStandby = "remoteStandby"
        static let standbyScope = "standbyScope"
        static let notify = "notify"
        static let clamshellAuto = "clamshellAuto"
        static let thermalGuard = "thermalGuard"
        static let batteryFloor = "batteryFloor"
        static let releaseMinutes = "releaseMinutes"
        static let watchClaude = "watchClaude"
        static let watchChatGPT = "watchChatGPT"
        static let watchAntigravity = "watchAntigravity"
        static let watchTerminal = "watchTerminal"
        static let customAgents = "customAgents"
        static let lidModeOwned = "lidModeOwned"
        static let welcomeShown = "welcomeShown"

        static func watch(_ app: AIApp) -> String {
            switch app {
            case .claude: return watchClaude
            case .chatGPT: return watchChatGPT
            case .antigravity: return watchAntigravity
            case .terminal: return watchTerminal
            }
        }
    }
}
