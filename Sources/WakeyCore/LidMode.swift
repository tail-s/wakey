import Foundation

/// The lid mode helper as the app sees it (SMAppService).
public enum HelperStatus: Equatable, Sendable {
    case notInstalled
    case needsApproval
    case ready
    /// No helper in this build (for example `swift run`, or not signed).
    case unavailable
}

/// After a failed request the app waits before it asks the helper again: 5, 10, 20, 40, then 60 seconds.
/// A failure must never lead straight to the next request.
public enum LidRetry {
    public static func delay(afterFailures failures: Int) -> TimeInterval {
        let doublings = min(max(failures - 1, 0), 4)
        return min(5 * Double(1 << doublings), 60)
    }
}

/// Failed requests to the helper, as `LidController` keeps them, and how they count for the engine
/// and for the menu.
public struct LidFailures: Equatable, Sendable {
    /// Failures in a row, for the backoff (`LidRetry`). Only a request that succeeds ends the row.
    public private(set) var inARow = 0
    /// What the last failed request asked for: lid mode on (true) or off (false). Nil once a request
    /// succeeded, and once lid mode is wanted the other way: a failure from before then says nothing
    /// about the next request, which must not be reported as failed before it is answered.
    public private(set) var lastFailedRequest: Bool?

    public init() {}

    /// Returns how long to hold requests back.
    public mutating func failed(asking on: Bool) -> TimeInterval {
        inARow += 1
        lastFailedRequest = on
        return LidRetry.delay(afterFailures: inARow)
    }

    public mutating func succeeded() {
        self = LidFailures()
    }

    /// Lid mode is wanted `on` in this pass. Not called during a backoff: the engine may hold lid mode
    /// back then (`helperReady`), so what it asks for needn't be the wish. With lid mode confirmed on it
    /// is the wish, but a failed off is only read while lid mode isn't wanted or isn't on, and the
    /// first pass after the backoff catches up.
    public mutating func wanted(_ on: Bool) {
        if lastFailedRequest == !on { lastFailedRequest = nil }
    }

    /// `EngineInput.helperReady`: the helper is installed and approved, and no backoff keeps Wakey
    /// from asking it. Lid mode the helper confirmed on still counts while a failed off waits out its
    /// backoff: it is on, so the menu must not say that closing the lid will sleep the Mac.
    public static func helperReady(_ status: HelperStatus, failing: Bool, lidOn: Bool) -> Bool {
        status == .ready && (!failing || lidOn)
    }

    /// The decision as the menu shows it. After a failed "on" the engine asks again once the backoff
    /// ends, but lid mode isn't promised until the helper confirms it: the reason, the hold text and
    /// the menu bar icon say what the lid card says (`LidIssue.failed`) instead of coming and going
    /// with every retry.
    /// - Parameter decision: `Engine.decide(input)`, which is what Wakey asks the helper for.
    public static func shown(_ decision: Decision, input: EngineInput, lidOn: Bool, lastFailedRequest: Bool?) -> Decision {
        let shown = shownInput(input, lidOn: lidOn, lastFailedRequest: lastFailedRequest)
        return shown == input ? decision : Engine.decide(shown)
    }

    /// The input the menu reads, as for `shown`: the helper counts as not ready until it confirms lid
    /// mode after a failed "on". The hero's release wait is read from it too, so that it stays put
    /// during the retry.
    public static func shownInput(_ input: EngineInput, lidOn: Bool, lastFailedRequest: Bool?) -> EngineInput {
        guard input.helperReady, !lidOn, lastFailedRequest == true else { return input }
        var unconfirmed = input
        unconfirmed.helperReady = false
        return unconfirmed
    }
}

/// After lid mode ends with the lid closed and no display, the Mac should sleep as if the lid had just
/// closed. macOS refuses a sleep request while sleep is still disabled, and lid mode turns off through
/// the helper, so the request waits until the helper confirmed and the system reports sleep enabled
/// again, and is repeated a few times in case it was refused all the same.
public struct SleepAfterLidMode: Equatable, Sendable {
    /// How long after lid mode ended a request may still go out.
    public static let window: TimeInterval = 30
    public static let maxRequests = 3
    public static let spacing: TimeInterval = 4

    private var armedAt: Date?
    private var requests = 0
    private var lastRequest: Date?

    public init() {}

    public var isArmed: Bool { armedAt != nil }

    /// Whether lid mode counts as wanted for this rule. Lid mode that only the helper holds back (a
    /// failed request waiting out its backoff) is still wanted: a hiccup must not put the Mac to sleep
    /// mid-task. Finished work, the timer, the battery and heat end it.
    public static func lidModeWanted(_ decision: Decision) -> Bool {
        decision.lidMode || decision.lidNeedsHelper
    }

    /// One refresh pass. Returns whether to ask macOS to sleep now.
    /// - Parameters:
    ///   - lidModeEnded: lid mode was wanted before this pass and isn't now (see `lidModeWanted(_:)`).
    ///   - lidModeWanted: lid mode is wanted in this pass.
    ///   - helperOff: the helper confirmed lid mode off, or isn't in play.
    ///   - sleepDisabled: the system still reports sleep disabled.
    public mutating func update(
        lidModeEnded: Bool, lidModeWanted: Bool, lidClosed: Bool, externalDisplay: Bool,
        helperOff: Bool, sleepDisabled: Bool, now: Date
    ) -> Bool {
        // The user is back, or a display keeps the Mac awake on purpose.
        if lidModeWanted || !lidClosed || externalDisplay {
            self = SleepAfterLidMode()
            return false
        }
        if lidModeEnded {
            self = SleepAfterLidMode()
            armedAt = now
        }
        guard let armedAt else { return false }
        let elapsed = now.timeIntervalSince(armedAt)
        guard elapsed >= 0, elapsed <= Self.window, requests < Self.maxRequests else {
            self = SleepAfterLidMode()
            return false
        }
        guard helperOff, !sleepDisabled else { return false }
        if let lastRequest, now.timeIntervalSince(lastRequest) < Self.spacing { return false }
        requests += 1
        lastRequest = now
        return true
    }
}

/// Lid mode (`pmset disablesleep 1`) is a system setting that outlives Wakey: it survives a crash, a
/// helper stopped by launchd and a restart. Wakey remembers whether it may have left it on ("owned"),
/// so that the forced off, the first start's adoption and uninstalling the helper undo its own
/// leftover but not a `pmset disablesleep 1` the user ran on purpose. Lid mode itself doesn't keep
/// it: when Wakey's lid mode ends, the helper turns sleep back on whatever it was before (a known
/// limitation until the helper keeps a marker of its own).
public struct LidOwnership: Equatable, Sendable {
    /// At most one forced off per this many seconds.
    public static let forceOffSpacing: TimeInterval = 30

    /// Wakey may have disabled sleep.
    public private(set) var owned: Bool
    private var lastForceOff: Date?

    public init(owned: Bool) {
        self.owned = owned
    }

    /// The flag was never saved (the first start of a version that has it). 0.2.0 undid any
    /// `disablesleep 1` at launch once its helper was ready. A helper that waits for approval was
    /// registered too: switching Wakey off in Login Items stops a helper that may have left sleep
    /// disabled, and it is undone once the helper is allowed again. A fresh install has never
    /// registered one, so a setting found then is the user's own.
    ///
    /// Narrower than taking over any disabled sleep, on purpose: the first start never warns about
    /// or takes over the user's own setting (lid mode itself still ends it once it is used, see
    /// above). It misses a 0.2.0 leftover whose helper was uninstalled before its off ran, which is rare.
    public static func adopted(sleepDisabled: Bool, helper: HelperStatus) -> LidOwnership {
        LidOwnership(owned: sleepDisabled && (helper == .ready || helper == .needsApproval))
    }

    /// Before the helper is asked to turn lid mode on, so that a crash right after still counts.
    public mutating func willAskForLidMode() {
        owned = true
    }

    /// The helper confirmed that lid mode is off.
    public mutating func offConfirmed() {
        owned = false
    }

    /// One refresh pass, after this pass's request to the helper went out. Returns whether to send
    /// a forced off now: sleep is disabled, Wakey may have done it, and nothing of Wakey's wants it.
    /// - Parameters:
    ///   - lidModeWanted: this pass's decision has lid mode. A forced off then would end it.
    ///   - lidOn: the helper confirmed lid mode on for Wakey.
    ///   - requestPending: a request to the helper waits for its answer.
    ///   - helperReady: the helper is installed and approved and no failure's backoff is running, so it can be asked.
    public mutating func update(
        sleepDisabled: Bool, lidModeWanted: Bool, lidOn: Bool, requestPending: Bool, helperReady: Bool, now: Date
    ) -> Bool {
        guard !lidModeWanted, !lidOn, !requestPending else { return false }
        guard sleepDisabled else {
            // Sleep works while Wakey asks for nothing: nothing of Wakey's is left on.
            owned = false
            return false
        }
        guard owned, helperReady else { return false }
        if let lastForceOff, abs(now.timeIntervalSince(lastForceOff)) < Self.forceOffSpacing { return false }
        lastForceOff = now
        return true
    }
}

/// What keeps lid mode from working, as the lid card says it: one issue at a time, the most urgent first.
public enum LidIssue: String, Equatable, Sendable {
    case needsInstall
    case needsApproval
    case unavailable
    /// The helper is ready, but its last answer was an error or never came.
    case failed
    case tooHot
    /// "Keep going with the lid closed" is on, but auto doesn't hold on battery.
    case onBattery
    /// Sleep is disabled, Wakey may have done it, and it can't undo it without the helper.
    case sleepStuck
    /// Sleep is disabled, Wakey may have done it, and the ready helper's last answer was an error
    /// or never came.
    case offFailed

    public struct Facts: Equatable, Sendable {
        public var decision = Decision()
        public var lidAway = false
        public var manualLid = false
        /// Auto mode as it acts right now (off while the timer's pause lasts).
        public var autoEnabled = true
        public var onBattery = false
        public var batteryPercent: Int?
        public var batteryFloor = 20
        public var keepOnBattery = false
        public var helper = HelperStatus.unavailable
        /// The backoff after a failed request is running.
        public var helperFailing = false
        /// The last request failed and none has succeeded since (`LidFailures.lastFailedRequest`).
        /// Unlike `helperFailing` this outlasts the backoff, which a forced off spends most of its 30
        /// seconds outside of.
        public var helperLastRequestFailed = false
        /// The helper confirmed lid mode on for Wakey.
        public var lidOn = false
        public var sleepDisabled = false
        /// See `LidOwnership`.
        public var lidModeOwned = false

        public init() {}
    }

    public static func current(_ facts: Facts) -> LidIssue? {
        let decision = facts.decision
        // While lid mode is wanted, disabled sleep is what the work needs: the helper issue below says
        // what to fix. Undoing it by hand then would put the Mac to sleep mid-task.
        if facts.sleepDisabled, facts.lidModeOwned, !SleepAfterLidMode.lidModeWanted(decision) {
            if facts.helper != .ready { return .sleepStuck }
            // A ready helper gets a forced off (`LidOwnership`); this is only said once that failed.
            if facts.helperLastRequestFailed { return .offFailed }
        }
        // A switch the user turned on for lid mode can't work without the helper, AI or not: say so
        // before the lid closes. Automatic clamshell only asks once it would turn lid mode on, so
        // that someone who doesn't want the helper isn't told all day.
        let helperWanted = decision.lidNeedsHelper || facts.lidAway || facts.manualLid
        if helperWanted {
            switch facts.helper {
            case .notInstalled: return .needsInstall
            case .needsApproval: return .needsApproval
            case .unavailable: return .unavailable
            case .ready: break
            }
        }
        // Said from the failure until a request succeeds, also while the retry after the backoff waits
        // for its answer, so the card and the menu bar icon don't come and go with every retry.
        let lastRequestFailed = facts.helperFailing || facts.helperLastRequestFailed
        if lastRequestFailed, !facts.lidOn, SleepAfterLidMode.lidModeWanted(decision) { return .failed }
        if decision.lidBlockedByHeat { return .tooHot }
        // Manual switches hold on battery; "Keep going with the lid closed" only works through auto.
        // At the battery floor "Keep on battery" changes nothing, so it isn't suggested (as in `HeroText`).
        let belowFloor = Engine.belowFloor(onBattery: facts.onBattery, percent: facts.batteryPercent, floor: facts.batteryFloor)
        if facts.lidAway, facts.autoEnabled, facts.onBattery, !facts.keepOnBattery, !belowFloor, !decision.lidMode {
            return .onBattery
        }
        return nil
    }
}
