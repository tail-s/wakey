import Foundation

/// Everything the engine needs to decide which sleep stages to block.
public struct EngineInput: Equatable, Sendable {
    // Preferences
    public var autoEnabled = true
    public var remoteStandby = false
    public var keepOnBattery = false
    public var batteryFloor = 20
    public var lidAway = false
    public var clamshellAuto = true
    public var thermalGuard = true

    // Manual toggles under Advanced, and the "step away" hold
    public var manualIdle = false
    public var manualDisplay = false
    public var manualLid = false
    public var awayHold = false

    // Detected state
    public var aiWorking = false
    public var onBattery = false
    public var batteryPercent: Int?
    public var lidClosed = false
    public var externalDisplay = false
    public var thermalHot = false
    /// The lid mode helper is installed and approved, and no failed request's backoff is running
    /// (`LidFailures.helperReady`).
    public var helperReady = false
    /// `Decision.clamshellLidMode` of the decision before this one. The engine keeps no state of its own.
    public var clamshellLidModeWasOn = false

    public init() {}

    /// Auto or "step away" wants the Mac awake, whether or not the battery lets it.
    public var autoWants: Bool { (autoEnabled && (aiWorking || remoteStandby)) || awayHold }
}

/// Why the engine decided what it did; the menu shows this as one sentence.
public enum Reason: String, Equatable, Sendable {
    case autoOff
    case idle
    case pausedOnBattery
    case batteryFloor
    case remoteStandby
    case clamshell
    /// Clamshell, but lid mode couldn't turn on (no helper, or the Mac is hot).
    case clamshellWithoutLidMode
    case lidAway
    /// "Keep going with the lid closed", but lid mode couldn't turn on.
    case lidAwayWithoutLidMode
    case normal
    /// A switch under Advanced is what holds.
    case manual
    /// "Turn off screen and step away" is what holds.
    case away
}

public struct Decision: Equatable, Sendable {
    /// Stage 4: block idle sleep (power assertion).
    public var holdIdle = false
    /// Stages 1–2: keep the display on (power assertion).
    public var holdDisplay = false
    /// Stages 5–6: lid mode (`pmset disablesleep 1` through the helper).
    public var lidMode = false
    /// Lid mode is on because of clamshell, not only for "keep going with the lid closed" or the
    /// switch under Advanced. Only this lid mode outlasts the monitor. It stays set while only the
    /// helper holds it back.
    public var clamshellLidMode = false
    /// Lid mode is wanted but the helper isn't installed or approved, or is failing.
    public var lidNeedsHelper = false
    /// Lid mode is wanted but turned off because the Mac is hot.
    public var lidBlockedByHeat = false
    public var reason: Reason = .autoOff

    public var isActive: Bool { holdIdle || holdDisplay || lidMode }

    public init() {}
}

/// The lid and the displays, as the lid card's pill says it. Power has a line of its own.
public enum Situation: Equatable, Sendable {
    case lidOpen
    case lidOpenExternal
    case clamshell
    case lidClosedNoDisplay

    public init(lidClosed: Bool, externalDisplay: Bool) {
        switch (lidClosed, externalDisplay) {
        case (true, true): self = .clamshell
        case (true, false): self = .lidClosedNoDisplay
        case (false, true): self = .lidOpenExternal
        case (false, false): self = .lidOpen
        }
    }
}

public enum Engine {
    /// On battery at or under the floor nothing is held, whoever asks for it.
    public static func belowFloor(onBattery: Bool, percent: Int?, floor: Int) -> Bool {
        onBattery && (percent ?? 100) <= floor
    }

    /// Auto (standby included) and "step away" pause on battery without "Keep on battery", and at the floor.
    public static func autoBlocked(onBattery: Bool, keepOnBattery: Bool, percent: Int?, floor: Int) -> Bool {
        onBattery && (!keepOnBattery || belowFloor(onBattery: onBattery, percent: percent, floor: floor))
    }

    public static func decide(_ input: EngineInput) -> Decision {
        let belowFloor = Self.belowFloor(onBattery: input.onBattery, percent: input.batteryPercent, floor: input.batteryFloor)
        // Switches under Advanced are the user's own call and keep working down to the battery floor.
        let autoBlocked = Self.autoBlocked(
            onBattery: input.onBattery, keepOnBattery: input.keepOnBattery, percent: input.batteryPercent, floor: input.batteryFloor
        )
        let manualWanted = input.manualIdle || input.manualDisplay || input.manualLid
        let wanted = input.aiWorking || input.remoteStandby
        let autoActive = input.autoEnabled && wanted && !autoBlocked
        // Once clamshell has turned lid mode on, the monitor going away (switched off,
        // unplugged, deep sleep) must not end it while work still wants it. Lid mode that
        // another switch turned on is not remembered: it ends when that switch goes off.
        let clamshell = input.lidClosed && (input.externalDisplay || (input.clamshellLidModeWasOn && input.clamshellAuto))

        var decision = Decision()
        decision.holdIdle = autoActive || (input.awayHold && !autoBlocked) || (input.manualIdle && !belowFloor)
        decision.holdDisplay = input.manualDisplay && !belowFloor

        // Lid mode has to be on *before* the lid closes or the monitor goes away:
        // once that happens the Mac is already asleep and Wakey can't react.
        let autoLid = autoActive && ((clamshell && input.clamshellAuto) || input.lidAway)
        let lidWanted = autoLid || (input.manualLid && !belowFloor)
        let tooHot = input.thermalGuard && input.thermalHot
        decision.lidMode = lidWanted && input.helperReady && !tooHot
        decision.lidNeedsHelper = lidWanted && !input.helperReady
        // A helper that fails for a moment (or goes away) doesn't make clamshell forget its lid mode,
        // so lid mode comes back once the helper answers again, monitor or not.
        let clamshellHeld = decision.lidMode || (decision.lidNeedsHelper && input.clamshellLidModeWasOn)
        decision.clamshellLidMode = clamshellHeld && autoActive && clamshell && input.clamshellAuto
        decision.lidBlockedByHeat = lidWanted && input.helperReady && tooHot

        // "Stay awake with lid closed" only counts as holding when lid mode really is on.
        let manualHolds = input.manualIdle || input.manualDisplay || (input.manualLid && decision.lidMode)
        if belowFloor && (manualWanted || (input.autoWants && input.keepOnBattery)) {
            decision.reason = .batteryFloor
        } else if autoActive {
            // Say that lid mode is missing before anything else: without it the Mac
            // sleeps when the monitor goes or the lid closes, working or on standby.
            if clamshell && input.clamshellAuto && !decision.lidMode {
                decision.reason = .clamshellWithoutLidMode
            } else if input.lidAway && !decision.lidMode {
                decision.reason = .lidAwayWithoutLidMode
            } else if !input.aiWorking {
                decision.reason = .remoteStandby
            } else if clamshell && input.clamshellAuto {
                decision.reason = .clamshell
            } else if input.lidAway {
                decision.reason = .lidAway
            } else {
                decision.reason = .normal
            }
        } else if manualHolds {
            decision.reason = .manual
        } else if input.autoWants && autoBlocked {
            decision.reason = .pausedOnBattery
        } else if input.awayHold {
            decision.reason = .away
        } else if !input.autoEnabled {
            decision.reason = .autoOff
        } else {
            decision.reason = .idle
        }
        return decision
    }
}
