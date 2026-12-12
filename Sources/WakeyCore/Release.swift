import Foundation

/// "Turn off screen and step away": holds idle sleep without waiting for the detector.
public enum StepAway {
    /// Whether the hold should let go by itself: no AI has worked for the release
    /// time, counted from stepping away or from the last work, whichever is later.
    public static func shouldEnd(since: Date, lastWork: Date?, releaseMinutes: Int, now: Date) -> Bool {
        let quietSince = max(since, lastWork ?? since)
        return now.timeIntervalSince(quietSince) >= TimeInterval(releaseMinutes * 60)
    }
}

/// The wait between the last AI activity and Wakey letting go ("Release after AI finishes").
/// The engine counts the wait as work: `EngineInput.aiWorking` stays true until it is over.
public enum ReleaseWait {
    /// Whether the wait still runs: an AI worked less than the release time ago.
    public static func runs(lastWork: Date?, releaseMinutes: Int, now: Date) -> Bool {
        lastWork.map { now.timeIntervalSince($0) < TimeInterval(releaseMinutes * 60) } ?? false
    }

    /// Minutes until Wakey lets go, or nil unless the wait is the only thing that still holds.
    /// - Parameter detectedWorking: an AI is working right now, so there is nothing to wait out.
    public static func minutesLeft(
        input: EngineInput, detectedWorking: Bool, lastWork: Date?, releaseMinutes: Int, now: Date
    ) -> Int? {
        guard !detectedWorking, input.aiWorking, let lastWork,
              Engine.decide(input).holdIdle, !decisionAfter(input).isActive else { return nil }
        let end = lastWork.addingTimeInterval(TimeInterval(releaseMinutes * 60))
        return max(1, Int((end.timeIntervalSince(now) / 60).rounded(.up)))
    }

    /// What to say during the wait instead of `.normal` ("work keeps running"): why the Mac stays
    /// awake once it is over (standby, a manual switch or step away). Nil when Wakey lets go then,
    /// outside the wait, and while a lid reason applies, which matters more.
    public static func reasonAfter(input: EngineInput, detectedWorking: Bool) -> Reason? {
        guard !detectedWorking, input.aiWorking, Engine.decide(input).reason == .normal else { return nil }
        let after = decisionAfter(input)
        return after.isActive ? after.reason : nil
    }

    /// What the engine decides once the wait is over: the same input with no AI working.
    private static func decisionAfter(_ input: EngineInput) -> Decision {
        var after = input
        after.aiWorking = false
        return Engine.decide(after)
    }
}

/// The end of the timer ("Turn off after"). Polling stops while the Mac sleeps, so the end
/// can be found long after it passed.
public enum TimerEnd {
    /// Whether a poll found the end while the user may still be away, so that its notice can say
    /// the pause lasts until they wake the screen. Not when the Mac slept through the end: the
    /// wake is usually the user coming back, and waking the screen lifts the pause right away.
    /// - Parameter lastWake: when the Mac last woke from sleep, if it has slept.
    public static func foundOnTime(end: Date, now: Date, lastWake: Date?) -> Bool {
        if let lastWake, lastWake > end { return false }
        return now.timeIntervalSince(end) <= 60
    }
}
