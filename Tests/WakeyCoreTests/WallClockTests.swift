import Foundation
import Testing
@testable import WakeyCore

/// The clock set, by hand or by a large time correction: no wait may last longer or shorter than its
/// length, however far the clock jumped and however long the wait had run by then.
@Suite struct WallClockTests {
    let now = Date(timeIntervalSince1970: 100_000)

    private func inMinutes(_ minutes: Double) -> Date {
        now.addingTimeInterval(minutes * 60)
    }

    /// A Mac `minutes` into a test, with Wakey checking for jumps as `AppModel.clockNow()` does.
    private struct Mac {
        private var jumps = ClockJumps()
        var minutes: Double = 0
        private var setBy: Double = 0
        var wall: Date { Date(timeIntervalSince1970: 100_000 + (minutes + setBy) * 60) }
        private var steady: TimeInterval { 5_000 + minutes * 60 }

        init() {
            _ = jumps.jump(now: wall, steady: steady)
        }

        /// `minutes` into the test the clock is set by `change` minutes: the jump Wakey's next check
        /// finds, which it moves the dates of its waits by.
        mutating func setClock(at minutes: Double, by change: Double) -> TimeInterval {
            self.minutes = minutes
            setBy += change
            return jumps.jump(now: wall, steady: steady)
        }
    }

    @Test func aJumpIsFoundOnceAndDriftOnceItAddsUpToASecond() {
        var jumps = ClockJumps()
        #expect(jumps.jump(now: now, steady: 5_000) == 0)
        // Time passes alike on both clocks, asleep or awake.
        #expect(jumps.jump(now: inMinutes(600), steady: 5_000 + 600 * 60) == 0)
        // Set back 2 hours.
        #expect(jumps.jump(now: inMinutes(481), steady: 5_000 + 601 * 60) == -7_200)
        #expect(jumps.jump(now: inMinutes(482), steady: 5_000 + 602 * 60) == 0)
        // Set forward 5 minutes.
        #expect(jumps.jump(now: inMinutes(488), steady: 5_000 + 603 * 60) == 300)
        // Drift.
        #expect(jumps.jump(now: inMinutes(489).addingTimeInterval(0.5), steady: 5_000 + 604 * 60) == 0)
        #expect(jumps.jump(now: inMinutes(490).addingTimeInterval(1), steady: 5_000 + 605 * 60) == 1)
        #expect(jumps.jump(now: inMinutes(491).addingTimeInterval(1.5), steady: 5_000 + 606 * 60) == 0)
    }

    @Test func theSteadyClockCountsOn() {
        let first = ClockJumps.steadyNow
        #expect(first > 0)
        #expect(ClockJumps.steadyNow >= first)
    }

    @Test func theReleaseWaitRunsForTheReleaseTime() {
        #expect(!ReleaseWait.runs(lastWork: nil, releaseMinutes: 5, now: now))
        #expect(ReleaseWait.runs(lastWork: inMinutes(-4), releaseMinutes: 5, now: now))
        #expect(!ReleaseWait.runs(lastWork: inMinutes(-5), releaseMinutes: 5, now: now))
    }

    /// Release after 5 minutes; an AI stopped, and a minute later the clock went back 2 hours.
    @Test func theReleaseWaitEndsOnTimeAfterTheClockIsSetBack() {
        var mac = Mac()
        var lastWork = mac.wall
        lastWork.addTimeInterval(mac.setClock(at: 1, by: -120))
        var input = EngineInput()
        input.aiWorking = true
        #expect(ReleaseWait.minutesLeft(input: input, detectedWorking: false, lastWork: lastWork, releaseMinutes: 5, now: mac.wall) == 4)
        mac.minutes = 4.9
        #expect(ReleaseWait.runs(lastWork: lastWork, releaseMinutes: 5, now: mac.wall))
        mac.minutes = 5
        #expect(!ReleaseWait.runs(lastWork: lastWork, releaseMinutes: 5, now: mac.wall))
    }

    /// Release after 10 minutes; an AI stopped, and 9 minutes later the clock went back 8 minutes:
    /// less than the time already waited.
    @Test func theReleaseWaitEndsOnTimeAfterASmallStepBack() {
        var mac = Mac()
        var lastWork = mac.wall
        lastWork.addTimeInterval(mac.setClock(at: 9, by: -8))
        #expect(ReleaseWait.runs(lastWork: lastWork, releaseMinutes: 10, now: mac.wall))
        mac.minutes = 9.9
        #expect(ReleaseWait.runs(lastWork: lastWork, releaseMinutes: 10, now: mac.wall))
        mac.minutes = 10
        #expect(!ReleaseWait.runs(lastWork: lastWork, releaseMinutes: 10, now: mac.wall))
    }

    /// Nor does a clock set forward cut the wait short.
    @Test func theReleaseWaitRunsOnAfterTheClockIsSetForward() {
        var mac = Mac()
        var lastWork = mac.wall
        lastWork.addTimeInterval(mac.setClock(at: 1, by: 60))
        mac.minutes = 4.9
        #expect(ReleaseWait.runs(lastWork: lastWork, releaseMinutes: 5, now: mac.wall))
        mac.minutes = 5
        #expect(!ReleaseWait.runs(lastWork: lastWork, releaseMinutes: 5, now: mac.wall))
    }

    /// Stepped away, an AI last worked 2 minutes later, and a minute after that the clock went back an hour.
    @Test func stepAwayEndsOnTimeAfterTheClockIsSetBack() {
        var mac = Mac()
        var since = mac.wall
        mac.minutes = 2
        var lastWork = mac.wall
        let jump = mac.setClock(at: 3, by: -60)
        since.addTimeInterval(jump)
        lastWork.addTimeInterval(jump)
        mac.minutes = 6.9
        #expect(!StepAway.shouldEnd(since: since, lastWork: lastWork, releaseMinutes: 5, now: mac.wall))
        mac.minutes = 7
        #expect(StepAway.shouldEnd(since: since, lastWork: lastWork, releaseMinutes: 5, now: mac.wall))
    }

    @Test func standbyForUpToAnHourLastsAnHourAfterTheClockIsSetBack() {
        var mac = Mac()
        var lastActivity = mac.wall
        lastActivity.addTimeInterval(mac.setClock(at: 1, by: -120))
        mac.minutes = 59.9
        #expect(Standby.isActive(scope: .upTo1Hour, remoteConnected: false, lastActivity: lastActivity, now: mac.wall))
        mac.minutes = 60
        #expect(!Standby.isActive(scope: .upTo1Hour, remoteConnected: false, lastActivity: lastActivity, now: mac.wall))
    }

    /// Up to 3 hours, turned on 2½ hours before the clock went back 2 hours.
    @Test func standbyForUpToThreeHoursLastsThreeHoursAfterASmallStepBack() {
        var mac = Mac()
        var since = mac.wall
        since.addTimeInterval(mac.setClock(at: 150, by: -120))
        mac.minutes = 179.9
        #expect(Standby.isActive(scope: .upTo3Hours, remoteConnected: false, lastActivity: since, now: mac.wall))
        mac.minutes = 180
        #expect(!Standby.isActive(scope: .upTo3Hours, remoteConnected: false, lastActivity: since, now: mac.wall))
    }

    /// A 2-hour timer: the clock went back 1 h 45 m after 1 h 50 m, then 2 hours 10 minutes after it was set.
    @Test func aTimerEndsAfterItsLength() {
        var mac = Mac()
        var end = mac.wall.addingTimeInterval(120 * 60)
        end.addTimeInterval(mac.setClock(at: 110, by: -105))
        #expect(end.timeIntervalSince(mac.wall) == 10 * 60)
        mac.minutes = 119.9
        #expect(mac.wall < end)
        mac.minutes = 120
        #expect(mac.wall >= end)

        mac = Mac()
        end = mac.wall.addingTimeInterval(120 * 60)
        end.addTimeInterval(mac.setClock(at: 10, by: -120))
        #expect(end.timeIntervalSince(mac.wall) == 110 * 60)
    }

    /// A Claude Code session last worked 2 minutes ago (uptime 1000 then).
    @Test func elapsedTimeCountsSleepButNotAClockSetBack() {
        // Nothing unusual.
        #expect(WallClock.elapsed(since: inMinutes(-2), uptime: 1000, now: now, nowUptime: 1120) == 120)
        // The Mac slept 8 hours in between: the uptime clock stood still.
        #expect(WallClock.elapsed(since: inMinutes(-482), uptime: 1000, now: now, nowUptime: 1120) == 482 * 60)
        // The clock went back 2 hours in between: the start seems to lie ahead.
        #expect(WallClock.elapsed(since: inMinutes(118), uptime: 1000, now: now, nowUptime: 1120) == 120)
    }

    @Test func theUptimeOfAStartIsItsAgeWhenFirstSeen() {
        #expect(WallClock.uptime(at: inMinutes(-10), now: now, nowUptime: 5000) == 4400)
        #expect(WallClock.uptime(at: now, now: now, nowUptime: 5000) == 5000)
        // Seems to lie ahead: the clock was set back, so it counts from now.
        #expect(WallClock.uptime(at: inMinutes(30), now: now, nowUptime: 5000) == 5000)
    }

    /// Hooks on, and a turn waits on a permission prompt: prompted 10 minutes and last busy 1 minute
    /// before the clock goes back 2 hours (`now` is just after the jump, at uptime 1000).
    @Test func aHookMarkerCountsNoLongerAfterTheClockIsSetBack() {
        let prompted = inMinutes(110)
        let lastBusy = inMinutes(119)
        // Wakey saw the prompt as it was written, at uptime 400.
        let promptedUptime = WallClock.uptime(at: prompted, now: prompted, nowUptime: 400)
        func counts(minutesLater: Double) -> Bool {
            let at = inMinutes(minutesLater)
            let uptime = 1000 + minutesLater * 60
            let age = WallClock.elapsed(since: prompted, uptime: promptedUptime, now: at, nowUptime: uptime)
            let sinceBusy = WallClock.elapsed(since: lastBusy, uptime: 940, now: at, nowUptime: uptime)
            return ClaudeHooks.markerCounts(markerAge: age, sinceBusy: sinceBusy)
        }
        #expect(counts(minutesLater: 0))
        #expect(counts(minutesLater: 13.9))
        // 15 minutes after the session last worked, as without the jump.
        #expect(!counts(minutesLater: 14))
        // Nor once the clock is back at the time the prompt was written.
        #expect(!counts(minutesLater: 110))
        #expect(!counts(minutesLater: 115))
    }

    /// The notices' quiet period and the remote probe's spacing.
    @Test func aPeriodThatSeemsToBeginLaterThanNowIsOver() {
        #expect(WallClock.isWithin(600, since: now, now: now))
        #expect(WallClock.isWithin(600, since: inMinutes(-9), now: now))
        #expect(!WallClock.isWithin(600, since: inMinutes(-10), now: now))
        #expect(!WallClock.isWithin(600, since: inMinutes(130), now: now))
    }
}
