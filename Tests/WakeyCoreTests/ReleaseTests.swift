import Foundation
import Testing
@testable import WakeyCore

@Suite struct ReleaseTests {
    let now = Date(timeIntervalSince1970: 100_000)

    private func minutesAgo(_ minutes: Double) -> Date {
        now.addingTimeInterval(-minutes * 60)
    }

    // MARK: Step away

    @Test func stepAwayWaitsOutTheReleaseTimeWithoutAI() {
        #expect(!StepAway.shouldEnd(since: minutesAgo(4), lastWork: nil, releaseMinutes: 5, now: now))
        #expect(StepAway.shouldEnd(since: minutesAgo(5), lastWork: nil, releaseMinutes: 5, now: now))
        // Work that ended before stepping away doesn't shorten the wait.
        #expect(!StepAway.shouldEnd(since: minutesAgo(4), lastWork: minutesAgo(30), releaseMinutes: 5, now: now))
    }

    @Test func stepAwayLastsWhileAIWorksAndForTheReleaseTimeAfter() {
        #expect(!StepAway.shouldEnd(since: minutesAgo(90), lastWork: now, releaseMinutes: 5, now: now))
        #expect(!StepAway.shouldEnd(since: minutesAgo(90), lastWork: minutesAgo(4), releaseMinutes: 5, now: now))
        #expect(StepAway.shouldEnd(since: minutesAgo(90), lastWork: minutesAgo(5), releaseMinutes: 5, now: now))
    }

    // MARK: Timer end

    /// The poll comes every few seconds while the Mac is awake. A timer found much later ran out
    /// while the Mac slept, and the user is likely back: its notice would promise what already happened.
    @Test func onlyATimerFoundSoonAfterItsEndIsAnnounced() {
        #expect(TimerEnd.foundOnTime(end: now, now: now, lastWake: nil))
        #expect(TimerEnd.foundOnTime(end: now.addingTimeInterval(-5), now: now, lastWake: nil))
        #expect(TimerEnd.foundOnTime(end: minutesAgo(1), now: now, lastWake: nil))
        #expect(!TimerEnd.foundOnTime(end: minutesAgo(1.5), now: now, lastWake: nil))
        #expect(!TimerEnd.foundOnTime(end: minutesAgo(90), now: now, lastWake: nil))
    }

    /// The Mac slept through the end and woke soon after: the first poll after the wake comes
    /// before the screen wakes and lifts the pause, so it must not announce the pause either.
    /// With only the display off the Mac stays awake, and the end is said as it comes.
    @Test func aTimerThatEndedWhileTheMacSleptIsNotAnnounced() {
        let end = now.addingTimeInterval(-30)
        #expect(!TimerEnd.foundOnTime(end: end, now: now, lastWake: now.addingTimeInterval(-1)))
        #expect(TimerEnd.foundOnTime(end: end, now: now, lastWake: minutesAgo(90)))
        #expect(TimerEnd.foundOnTime(end: now, now: now, lastWake: now))
    }

    // MARK: Release wait

    /// The engine's input during the wait: `aiWorking` is still true although nothing is detected.
    private func waiting(_ configure: (inout EngineInput) -> Void = { _ in }) -> EngineInput {
        var input = EngineInput()
        input.aiWorking = true
        configure(&input)
        return input
    }

    private func minutesLeft(_ input: EngineInput, detectedWorking: Bool = false, lastWork: Date?) -> Int? {
        ReleaseWait.minutesLeft(input: input, detectedWorking: detectedWorking, lastWork: lastWork, releaseMinutes: 5, now: now)
    }

    @Test func releaseWaitCountsDownInWholeMinutes() {
        #expect(minutesLeft(waiting(), lastWork: minutesAgo(0.1)) == 5)
        #expect(minutesLeft(waiting(), lastWork: minutesAgo(2)) == 3)
        #expect(minutesLeft(waiting(), lastWork: minutesAgo(4.9)) == 1)
    }

    @Test func noReleaseWaitWhileWorkingOrLongAfter() {
        #expect(minutesLeft(waiting(), detectedWorking: true, lastWork: now) == nil)
        var idle = EngineInput()
        idle.aiWorking = false
        #expect(minutesLeft(idle, lastWork: minutesAgo(30)) == nil)
        #expect(minutesLeft(waiting(), lastWork: nil) == nil)
    }

    /// "Holding 3 more min" would be false when something else keeps holding afterwards.
    @Test func noReleaseWaitWhenSomethingElseKeepsHolding() {
        let lastWork = minutesAgo(2)
        #expect(minutesLeft(waiting { $0.remoteStandby = true }, lastWork: lastWork) == nil)
        #expect(minutesLeft(waiting { $0.manualIdle = true }, lastWork: lastWork) == nil)
        #expect(minutesLeft(waiting { $0.awayHold = true }, lastWork: lastWork) == nil)
        // "Keep screen on" and lid mode by hand keep the Mac awake too.
        #expect(minutesLeft(waiting { $0.manualDisplay = true }, lastWork: lastWork) == nil)
        #expect(minutesLeft(waiting { $0.manualLid = true; $0.helperReady = true }, lastWork: lastWork) == nil)
        #expect(minutesLeft(waiting { $0.manualLid = true }, lastWork: lastWork) == 3)
        // Clamshell lid mode ends together with the wait, so it doesn't hide it.
        let clamshell = waiting { $0.lidClosed = true; $0.externalDisplay = true; $0.helperReady = true }
        #expect(Engine.decide(clamshell).lidMode)
        #expect(minutesLeft(clamshell, lastWork: lastWork) == 3)
    }

    /// Nor when nothing is held in the first place.
    @Test func noReleaseWaitWhenNothingIsHeld() {
        let lastWork = minutesAgo(2)
        #expect(minutesLeft(waiting { $0.autoEnabled = false }, lastWork: lastWork) == nil)
        #expect(minutesLeft(waiting { $0.onBattery = true; $0.batteryPercent = 80 }, lastWork: lastWork) == nil)
        #expect(minutesLeft(waiting { $0.onBattery = true; $0.batteryPercent = 80; $0.keepOnBattery = true }, lastWork: lastWork) == 3)
    }

    /// During the wait the engine still says "working"; what holds on after it is the reason to show.
    @Test func reasonAfterTheWaitIsWhatHoldsOn() {
        func reasonAfter(_ input: EngineInput, detectedWorking: Bool = false) -> Reason? {
            ReleaseWait.reasonAfter(input: input, detectedWorking: detectedWorking)
        }
        #expect(Engine.decide(waiting { $0.remoteStandby = true }).reason == .normal)
        #expect(reasonAfter(waiting { $0.remoteStandby = true }) == .remoteStandby)
        #expect(reasonAfter(waiting { $0.manualIdle = true }) == .manual)
        #expect(reasonAfter(waiting { $0.manualDisplay = true }) == .manual)
        #expect(reasonAfter(waiting { $0.awayHold = true }) == .away)
        // Wakey lets go after the wait, so there is nothing to say but the countdown.
        #expect(reasonAfter(waiting()) == nil)
        #expect(reasonAfter(waiting { $0.manualLid = true }) == nil)
        // Not in the wait: an AI is working, or the wait is long over.
        #expect(reasonAfter(waiting { $0.remoteStandby = true }, detectedWorking: true) == nil)
        var idle = EngineInput()
        idle.remoteStandby = true
        #expect(reasonAfter(idle) == nil)
        // A lid reason stays: it says what happens to the Mac with the lid closed.
        let clamshell = waiting { $0.remoteStandby = true; $0.lidClosed = true; $0.externalDisplay = true; $0.helperReady = true }
        #expect(Engine.decide(clamshell).reason == .clamshell)
        #expect(reasonAfter(clamshell) == nil)
    }

    /// With nobody working, "Work keeps running" must never show: the wait counts down or names what holds on.
    @Test func everyWaitCountsDownOrNamesWhatHoldsOn() {
        var broken: [EngineInput] = []
        forEveryEngineInput { input in
            guard input.aiWorking, Engine.decide(input).reason == .normal else { return }
            let countsDown = minutesLeft(input, lastWork: minutesAgo(2)) != nil
            let after = ReleaseWait.reasonAfter(input: input, detectedWorking: false)
            let fits = countsDown ? after == nil : after.map { [.remoteStandby, .manual, .away].contains($0) } ?? false
            if !fits, broken.count < 5 { broken.append(input) }
        }
        #expect(broken.isEmpty, "\(broken)")
    }
}
