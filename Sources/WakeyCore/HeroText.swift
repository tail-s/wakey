import Foundation

/// What the menu's hero card says about the current state: the line under the title and the
/// sentence that gives the reason, as keys. The app fills in names and numbers.
public struct HeroText: Equatable, Sendable {
    public var decision = Decision()
    /// See `ReleaseWait`.
    public var reasonAfterWait: Reason?
    public var graceMinutesLeft: Int?

    /// Auto mode as it acts right now: off while the timer's pause lasts.
    public var autoEnabled = true
    /// The timer ran out, so auto waits until the user is back.
    public var pausedByTimer = false
    /// An AI is working right now. (The engine's `aiWorking` also covers the release wait.)
    public var detectedWorking = false
    /// "Stay awake between tasks" is on and its scope applies now. The battery may still pause it.
    public var standbyActive = false
    public var standbyScope = StandbyScope.always
    /// AI apps block sleep with assertions of their own. Said where Wakey holds nothing:
    /// "the Mac may sleep" would be untrue there.
    public var othersBlockSleep = false

    public var onBattery = false
    public var batteryPercent: Int?
    public var batteryFloor = 20
    public var keepOnBattery = false

    public init() {}

    /// The line under the title.
    public var line: L10nKey {
        // The pause is said first, also while a switch under Advanced holds: auto is not off for good.
        if pausedByTimer { return .heroTimerEnded }
        if !autoEnabled { return decision.isActive ? .heroOffManual : .heroOff }
        if detectedWorking { return .heroWorkingFormat }
        if graceMinutesLeft != nil { return .heroGraceFormat }
        guard standbyActive else { return .heroIdle }
        // A connected session is a fact, whatever the battery does. "Awake between tasks" is
        // only true while standby holds: paused on battery, the reason says the Mac may sleep.
        if standbyScope == .whileConnected { return .heroRemoteSession }
        return standbyHolds ? .heroRemote : .heroIdle
    }

    /// Standby applies now, and auto and the battery let it hold.
    public var standbyHolds: Bool {
        autoEnabled && standbyActive
            && !Engine.autoBlocked(onBattery: onBattery, keepOnBattery: keepOnBattery, percent: batteryPercent, floor: batteryFloor)
    }

    /// The sentence that says why.
    public var reason: L10nKey {
        if pausedByTimer, !decision.isActive {
            return othersBlockSleep ? .reasonTimerEndedOthersBlockFormat : .reasonTimerEnded
        }
        // The engine counts the release wait as work. When standby, a switch or step away holds on
        // after it, give that reason already: "work keeps running" would be wrong with nobody working.
        switch reasonAfterWait ?? decision.reason {
        case .autoOff: return othersBlockSleep ? .reasonOthersBlockFormat : .reasonAutoOff
        case .idle:
            // Work that starts now won't be held. Say so before it starts, and say which of the two it is.
            if belowFloor { return .reasonBatteryFloor }
            if keepOnBatteryWouldHelp { return .reasonIdleOnBattery }
            return othersBlockSleep ? .reasonOthersBlockFormat : .reasonIdle
        // At the floor "Keep on battery" changes nothing: the battery is low, as the notice says.
        case .pausedOnBattery: return belowFloor ? .reasonBatteryFloor : .reasonPausedOnBattery
        case .batteryFloor: return .reasonBatteryFloor
        case .remoteStandby: return standbyScope == .whileConnected ? .reasonRemoteSession : .reasonRemoteStandby
        case .clamshell: return .reasonClamshell
        case .clamshellWithoutLidMode: return .reasonClamshellWithoutLidMode
        case .lidAway: return .reasonLidAway
        case .lidAwayWithoutLidMode: return .reasonLidAwayWithoutLidMode
        case .normal: return graceMinutesLeft == nil ? .reasonNormal : .reasonGrace
        case .manual: return .reasonManual
        case .away: return .reasonAway
        }
    }

    /// The battery keeps Wakey from holding what was asked for: the menu puts a warning sign before the reason.
    public var warns: Bool {
        reason == .reasonPausedOnBattery || reason == .reasonBatteryFloor
    }

    /// Auto is paused on battery, or would be once work starts, because "Keep on battery" is off,
    /// so the menu can offer that switch next to the reason.
    public var canOfferKeepOnBattery: Bool {
        keepOnBatteryWouldHelp && (decision.reason == .pausedOnBattery || decision.reason == .idle)
    }

    private var belowFloor: Bool {
        Engine.belowFloor(onBattery: onBattery, percent: batteryPercent, floor: batteryFloor)
    }

    /// At the battery floor the switch changes nothing, so neither the text nor the offer points at it.
    private var keepOnBatteryWouldHelp: Bool {
        onBattery && !keepOnBattery && !belowFloor
    }
}
