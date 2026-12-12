import Foundation

/// Moments when Wakey stops keeping the Mac awake on its own, or doesn't start
/// when work begins, which the user should hear about because AI work may stop.
public enum SleepNotice: String, CaseIterable, Sendable {
    case batteryFloor
    case onBattery
    case tooHot
    case timerEnded

    /// The notice for a change from one decision to the next, if any.
    /// (`timerEnded` comes from the timer, not from a decision.)
    /// - Parameters:
    ///   - previousInput: what `previous` was decided from.
    ///   - input: what `next` was decided from.
    ///   - standbyTurnedOn: the user turned "Stay awake between tasks" on since `previous`.
    ///   - batterySettingTightened: the user turned "Keep on battery" off or raised the battery floor since `previous`.
    public static func between(
        _ previous: Decision, _ next: Decision, previousInput: EngineInput, input: EngineInput,
        standbyTurnedOn: Bool = false, batterySettingTightened: Bool = false
    ) -> SleepNotice? {
        if previous.lidMode, next.lidBlockedByHeat { return .tooHot }
        // Wakey let go of a hold (idle sleep, the display or lid mode alike), or work started
        // while it holds nothing: the user expects that work to be held. A switch under Advanced
        // turned on at the battery floor is not work, and neither is standby the user just turned
        // on: like the hero switch, it's their own click, and the menu says why nothing holds.
        // Work that starts later is news all the same, with or without such a switch, also while
        // standby already waits on the battery: the first task hasn't heard it. Not while the user
        // is away: stepping away (or that hold letting go) already said AI work may stop.
        let autoWasWaiting = previousInput.autoEnabled && !previousInput.autoWants
        let aiStarted = previousInput.autoEnabled && input.autoEnabled && !previousInput.aiWorking && input.aiWorking
            && !previousInput.awayHold
        let heldNothing = previous.reason == .idle || previous.reason == .batteryFloor || previous.reason == .pausedOnBattery
        let workStarted = heldNothing && ((autoWasWaiting && input.autoWants) || aiStarted)
            && !(standbyTurnedOn && !input.aiWorking)
        // A hold let go by the user's own battery click is quiet the same way: a notice would ask to undo it.
        let letGo = previous.isActive && !batterySettingTightened
        guard letGo || workStarted else { return nil }
        return blockedByBattery(next, input: input)
    }

    /// The notice for a decision that holds nothing because of the battery, if that is why.
    /// "Turn off screen and step away" asks this directly: the screen goes dark whether or
    /// not the hold is allowed, so the Mac would otherwise sleep without a word.
    /// - Parameter input: what `decision` was decided from.
    public static func blockedByBattery(_ decision: Decision, input: EngineInput) -> SleepNotice? {
        switch decision.reason {
        case .batteryFloor: return .batteryFloor
        case .pausedOnBattery:
            // At the floor "Keep on battery" changes nothing: the news is the low battery.
            let belowFloor = Engine.belowFloor(onBattery: input.onBattery, percent: input.batteryPercent, floor: input.batteryFloor)
            return belowFloor ? .batteryFloor : .onBattery
        default: return nil
        }
    }
}

/// Each battery notice is said once per unplugged stretch: after that, every new task, remote
/// connection or click would nag. Notices count by what they tell, not by their wording: below the
/// floor the pause reads "Battery low" and is still the pause. AI work and the rest (standby, a
/// switch) are counted apart, so that standby can't use up the notice for the first task.
/// Stepping away on its own stays quiet once any of them said the same.
public struct BatteryNoticeLimit: Equatable, Sendable {
    private enum News: Hashable, Sendable {
        /// Auto and stepping away don't hold on battery: "Keep on battery" is off.
        case paused
        /// The battery is at the floor.
        case low
    }

    /// The low battery as told to one cause.
    private struct Low: Equatable, Sendable {
        /// The floor it was told at.
        var floor: Int
        /// The last floor Wakey could hold at again since: the user lowered it under the charge.
        var heldAgainAt: Int?
    }

    /// The causes (AI work or not) told that Wakey is paused on battery.
    private var paused: Set<Bool> = []
    /// The causes told that the battery is low.
    private var low: [Bool: Low] = [:]

    public init() {}

    /// Call on every pass, before `allows`. Back on power, the next unplugged stretch gets its notices again.
    public mutating func update(onBattery: Bool, batteryFloor: Int, batteryPercent: Int?) {
        guard onBattery else {
            paused.removeAll()
            low.removeAll()
            return
        }
        // A charge above the floor lets Wakey hold again. Only a floor lower than the one told
        // counts: a reading that bounces back over the same floor is not news.
        guard !Engine.belowFloor(onBattery: true, percent: batteryPercent, floor: batteryFloor) else { return }
        for (cause, told) in low where batteryFloor < told.floor { low[cause]?.heldAgainAt = batteryFloor }
    }

    /// - Parameters:
    ///   - decision: what the notice is about.
    ///   - input: what `decision` was decided from.
    public func allows(_ notice: SleepNotice, decision: Decision, input: EngineInput) -> Bool {
        let causes = Self.stepsAwayAlone(input) ? [true, false] : [input.aiWorking]
        return !Self.news(notice, decision: decision).contains { news in
            causes.contains { told(news, aboutAI: $0, batteryFloor: input.batteryFloor) }
        }
    }

    /// Counts a notice toward the stretch, but only one that really went out: notifications can
    /// be off, or the same notice was posted minutes ago.
    public mutating func record(_ notice: SleepNotice, decision: Decision, input: EngineInput, posted: Bool) {
        guard posted else { return }
        for news in Self.news(notice, decision: decision) {
            switch news {
            case .paused: paused.insert(input.aiWorking)
            case .low: low[input.aiWorking] = Low(floor: input.batteryFloor)
            }
        }
    }

    /// Whether a cause heard this news in the stretch. The low battery is news again only once
    /// the user lowered the floor under the charge, so Wakey held again, and the charge came down
    /// to that floor. A floor that still holds nothing, or one raised back, is the user's own click.
    private func told(_ news: News, aboutAI: Bool, batteryFloor: Int) -> Bool {
        switch news {
        case .paused: return paused.contains(aboutAI)
        case .low:
            guard let told = low[aboutAI] else { return false }
            return told.heldAgainAt.map { batteryFloor > $0 } ?? true
        }
    }

    /// What a notice tells. Lid mode going off in the heat is news every time, so it counts toward nothing.
    private static func news(_ notice: SleepNotice, decision: Decision) -> Set<News> {
        guard notice == .batteryFloor || notice == .onBattery else { return [] }
        var news: Set<News> = []
        if decision.reason == .pausedOnBattery { news.insert(.paused) }
        if notice == .batteryFloor { news.insert(.low) }
        return news
    }

    /// Only "Turn off screen and step away" wants the Mac awake.
    private static func stepsAwayAlone(_ input: EngineInput) -> Bool {
        input.awayHold && !input.aiWorking && !input.remoteStandby
    }
}
