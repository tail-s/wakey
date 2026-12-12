import Foundation
import Testing
@testable import WakeyCore

@Suite struct LidRetryTests {
    @Test func backoffDoublesUpToAMinute() {
        #expect((1...7).map(LidRetry.delay(afterFailures:)) == [5, 10, 20, 40, 60, 60, 60])
        #expect(LidRetry.delay(afterFailures: 1000) == 60)
    }
}

@Suite struct LidFailuresTests {
    /// "Keep going with the lid closed" while an AI works.
    private func working(helperReady: Bool) -> EngineInput {
        var input = EngineInput()
        input.lidAway = true
        input.aiWorking = true
        input.helperReady = helperReady
        return input
    }

    @Test func aFailureCountsUntilARequestSucceeds() {
        var failures = LidFailures()
        #expect(failures.lastFailedRequest == nil)
        #expect(failures.failed(asking: true) == 5)
        failures.wanted(true)
        #expect(failures.lastFailedRequest == true)
        #expect(failures.failed(asking: true) == 10)
        failures.succeeded()
        #expect(failures == LidFailures())
    }

    /// A failure from before lid mode was wanted the other way says nothing about the next request.
    @Test func aFailureIsForgottenOnceLidModeIsWantedTheOtherWay() {
        var failures = LidFailures()
        _ = failures.failed(asking: true)
        failures.wanted(false)
        #expect(failures.lastFailedRequest == nil)
        failures.wanted(true)
        #expect(failures.lastFailedRequest == nil)

        _ = failures.failed(asking: false)
        failures.wanted(false)
        #expect(failures.lastFailedRequest == false)
        failures.wanted(true)
        #expect(failures.lastFailedRequest == nil)
    }

    /// Only a success ends the backoff's row, so a helper that keeps failing isn't asked more often.
    @Test func theBackoffGrowsUntilASuccess() {
        var failures = LidFailures()
        _ = failures.failed(asking: true)
        failures.wanted(false)
        #expect(failures.failed(asking: true) == 10)
        failures.succeeded()
        #expect(failures.failed(asking: false) == 5)
    }

    /// The backoff after a failed request holds lid mode back, unless the helper confirmed it on and
    /// only an off failed: then it is on, and the menu says so.
    @Test func confirmedLidModeCountsDuringAFailedOffsBackoff() {
        #expect(LidFailures.helperReady(.ready, failing: false, lidOn: false))
        #expect(!LidFailures.helperReady(.ready, failing: true, lidOn: false))
        #expect(LidFailures.helperReady(.ready, failing: true, lidOn: true))
        #expect(!LidFailures.helperReady(.notInstalled, failing: false, lidOn: true))

        let input = working(helperReady: LidFailures.helperReady(.ready, failing: true, lidOn: true))
        let decision = Engine.decide(input)
        #expect(decision.lidMode)
        #expect(decision.reason == .lidAway)
    }

    /// From the failed "on" until a request succeeds, the backoff and the retry that waits for its
    /// answer read the same: lid mode is off. The helper is still asked again.
    @Test func lidModeIsNotPromisedWhileTheRetryWaits() {
        let backoff = Engine.decide(working(helperReady: false))
        let retryInput = working(helperReady: true)
        let retry = Engine.decide(retryInput)
        #expect(retry.lidMode)
        let shown = LidFailures.shown(retry, input: retryInput, lidOn: false, lastFailedRequest: true)
        #expect(shown == backoff)
        #expect(!shown.lidMode)
        #expect(shown.reason == .lidAwayWithoutLidMode)
        var hero = HeroText()
        hero.decision = shown
        #expect(hero.reason == .reasonLidAwayWithoutLidMode)

        var clamshell = EngineInput()
        clamshell.lidClosed = true
        clamshell.externalDisplay = true
        clamshell.aiWorking = true
        clamshell.helperReady = true
        let shownClamshell = LidFailures.shown(Engine.decide(clamshell), input: clamshell, lidOn: false, lastFailedRequest: true)
        #expect(shownClamshell.reason == .clamshellWithoutLidMode)
    }

    /// The hero reads the release wait the same way: "Stay awake with lid closed" holds on after the
    /// wait only once the helper confirms lid mode, so until then the wait counts down as in the backoff.
    @Test func theReleaseWaitReadsTheSameWhileTheRetryWaits() {
        /// The switch under Advanced, and an AI that finished a minute ago (release wait of 10 min).
        func waiting(helperReady: Bool) -> EngineInput {
            var input = EngineInput()
            input.manualLid = true
            input.aiWorking = true
            input.helperReady = helperReady
            return input
        }
        let now = Date()
        let lastWork = now.addingTimeInterval(-60)
        /// The hero as `AppModel` fills it in after a failed "on".
        func hero(_ input: EngineInput) -> HeroText {
            let shown = LidFailures.shownInput(input, lidOn: false, lastFailedRequest: true)
            var hero = HeroText()
            hero.decision = LidFailures.shown(Engine.decide(input), input: input, lidOn: false, lastFailedRequest: true)
            hero.graceMinutesLeft = ReleaseWait.minutesLeft(
                input: shown, detectedWorking: false, lastWork: lastWork, releaseMinutes: 10, now: now
            )
            hero.reasonAfterWait = ReleaseWait.reasonAfter(input: shown, detectedWorking: false)
            return hero
        }
        let backoff = hero(waiting(helperReady: false))
        #expect(backoff.graceMinutesLeft == 9)
        #expect(backoff.line == .heroGraceFormat)
        #expect(backoff.reason == .reasonGrace)
        #expect(hero(waiting(helperReady: true)) == backoff)
        // Read from the engine's own input, the retry would say the switch holds on after the wait.
        let retryInput = waiting(helperReady: true)
        #expect(ReleaseWait.minutesLeft(input: retryInput, detectedWorking: false, lastWork: lastWork, releaseMinutes: 10, now: now) == nil)
        #expect(ReleaseWait.reasonAfter(input: retryInput, detectedWorking: false) == .manual)
        // Once the helper confirms lid mode, it does.
        #expect(LidFailures.shownInput(retryInput, lidOn: true, lastFailedRequest: true) == retryInput)
    }

    /// Lid mode the helper confirmed, a failure that was forgotten or one that asked for off: the
    /// menu shows what the engine decided.
    @Test func otherwiseTheMenuShowsTheDecision() {
        let input = working(helperReady: true)
        let decision = Engine.decide(input)
        #expect(LidFailures.shown(decision, input: input, lidOn: true, lastFailedRequest: true) == decision)
        #expect(LidFailures.shown(decision, input: input, lidOn: false, lastFailedRequest: nil) == decision)
        #expect(LidFailures.shown(decision, input: input, lidOn: false, lastFailedRequest: false) == decision)
        let backoffInput = working(helperReady: false)
        let backoff = Engine.decide(backoffInput)
        #expect(LidFailures.shown(backoff, input: backoffInput, lidOn: false, lastFailedRequest: true) == backoff)
    }
}

@Suite struct SleepAfterLidModeTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

    /// One pass with the lid closed and no display unless said otherwise.
    private func pass(
        _ rule: inout SleepAfterLidMode, at seconds: TimeInterval, ended: Bool = false, wanted: Bool = false,
        lidClosed: Bool = true, display: Bool = false, helperOff: Bool = true, sleepDisabled: Bool = false
    ) -> Bool {
        rule.update(
            lidModeEnded: ended, lidModeWanted: wanted, lidClosed: lidClosed, externalDisplay: display,
            helperOff: helperOff, sleepDisabled: sleepDisabled, now: start.addingTimeInterval(seconds)
        )
    }

    /// The pass that sends the off can't sleep yet: macOS refuses while sleep is disabled.
    /// The helper's answer brings the next pass, and the request goes out then.
    @Test func waitsForTheHelperAndForSleepToBeEnabled() {
        var rule = SleepAfterLidMode()
        #expect(!pass(&rule, at: 0, ended: true, helperOff: false, sleepDisabled: true))
        #expect(rule.isArmed)
        #expect(!pass(&rule, at: 0.2, helperOff: true, sleepDisabled: true))
        #expect(pass(&rule, at: 0.3))
    }

    /// The helper can turn sleep back on before its answer arrives: the system reports sleep
    /// enabled while the off is still pending. The request waits for the answer all the same.
    @Test func waitsForTheHelperEvenWithSleepEnabled() {
        var rule = SleepAfterLidMode()
        #expect(!pass(&rule, at: 0, ended: true, helperOff: false))
        #expect(rule.isArmed)
        #expect(!pass(&rule, at: 1, helperOff: false))
        #expect(pass(&rule, at: 2))
    }

    /// A clock set back after lid mode ended (by hand or a large time sync) leaves an arming that
    /// can't be dated: it ends instead of sending the Mac to sleep later.
    @Test func aClockSetBackEndsTheArming() {
        var rule = SleepAfterLidMode()
        #expect(!pass(&rule, at: 0, ended: true, sleepDisabled: true))
        #expect(!pass(&rule, at: -5))
        #expect(!rule.isArmed)
    }

    @Test func repeatsAtMostThreeTimesFourSecondsApart() {
        var rule = SleepAfterLidMode()
        #expect(pass(&rule, at: 0, ended: true))
        #expect(!pass(&rule, at: 2))
        #expect(pass(&rule, at: 5))
        #expect(pass(&rule, at: 10))
        #expect(!pass(&rule, at: 15))
        #expect(!rule.isArmed)
    }

    @Test func givesUpAfterThirtySeconds() {
        var rule = SleepAfterLidMode()
        #expect(!pass(&rule, at: 0, ended: true, sleepDisabled: true))
        #expect(!pass(&rule, at: 25, sleepDisabled: true))
        #expect(!pass(&rule, at: 31))
        #expect(!rule.isArmed)
    }

    /// A Mac that slept and woke up later with the lid still closed is not sent back to sleep.
    @Test func anOldArmingDoesNotCountAfterWake() {
        var rule = SleepAfterLidMode()
        #expect(pass(&rule, at: 0, ended: true))
        #expect(!pass(&rule, at: 3600))
    }

    @Test func endsWhenTheUserIsBackOrLidModeIsWantedAgain() {
        // Lid mode wanted again, the lid opened, a display connected.
        for (wanted, lidClosed, display) in [(true, true, false), (false, false, false), (false, true, true)] {
            var rule = SleepAfterLidMode()
            #expect(!pass(&rule, at: 0, ended: true, sleepDisabled: true))
            #expect(!pass(&rule, at: 1, wanted: wanted, lidClosed: lidClosed, display: display))
            #expect(!rule.isArmed)
            #expect(!pass(&rule, at: 2))
        }
    }

    /// With the lid open or a display connected, the Mac is meant to stay up after lid mode.
    @Test func onlyArmsWithTheLidClosedAndNoDisplay() {
        var lidOpen = SleepAfterLidMode()
        #expect(!pass(&lidOpen, at: 0, ended: true, lidClosed: false))
        #expect(!pass(&lidOpen, at: 1))

        var clamshell = SleepAfterLidMode()
        #expect(!pass(&clamshell, at: 0, ended: true, display: true))
        #expect(!pass(&clamshell, at: 1))
    }

    @Test func doesNothingWithoutLidModeEnding() {
        var rule = SleepAfterLidMode()
        #expect(!pass(&rule, at: 0))
        #expect(!rule.isArmed)
    }

    /// A failed request holds lid mode back until its backoff ends (helperReady false). That is not
    /// the end of lid mode: the Mac must not be put to sleep mid-task. Work that ends meanwhile is.
    @Test func aFailingHelperDoesNotEndLidMode() {
        var input = EngineInput()
        input.lidAway = true
        input.aiWorking = true
        input.lidClosed = true
        input.helperReady = true
        var rule = SleepAfterLidMode()
        var previous = Engine.decide(input)
        func step(at seconds: TimeInterval, _ change: (inout EngineInput) -> Void) -> Bool {
            change(&input)
            let next = Engine.decide(input)
            let wanted = SleepAfterLidMode.lidModeWanted(next)
            defer { previous = next }
            return pass(&rule, at: seconds, ended: SleepAfterLidMode.lidModeWanted(previous) && !wanted, wanted: wanted)
        }
        #expect(previous.lidMode)
        #expect(!step(at: 0) { $0.helperReady = false })
        #expect(!rule.isArmed)
        #expect(!step(at: 5) { $0.helperReady = true })
        #expect(!step(at: 6) { $0.helperReady = false })
        #expect(step(at: 7) { $0.aiWorking = false })
    }

    /// Heat ends lid mode on purpose, like finished work, the timer and the battery.
    @Test func heatEndsLidMode() {
        var input = EngineInput()
        input.lidAway = true
        input.aiWorking = true
        input.lidClosed = true
        input.helperReady = true
        #expect(SleepAfterLidMode.lidModeWanted(Engine.decide(input)))
        input.thermalHot = true
        #expect(!SleepAfterLidMode.lidModeWanted(Engine.decide(input)))
    }
}

@Suite struct LidOwnershipTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

    /// One pass in which Wakey asks for nothing, with the helper ready and idle unless said otherwise.
    private func pass(
        _ ownership: inout LidOwnership, at seconds: TimeInterval = 0, sleepDisabled: Bool = true, wanted: Bool = false,
        lidOn: Bool = false, pending: Bool = false, helperReady: Bool = true
    ) -> Bool {
        ownership.update(
            sleepDisabled: sleepDisabled, lidModeWanted: wanted, lidOn: lidOn, requestPending: pending,
            helperReady: helperReady, now: start.addingTimeInterval(seconds)
        )
    }

    @Test func undoesWhatWakeyLeftOnAtMostEveryThirtySeconds() {
        var ownership = LidOwnership(owned: true)
        #expect(pass(&ownership))
        #expect(!pass(&ownership, at: 10))
        #expect(pass(&ownership, at: 30))
        #expect(ownership.owned)
    }

    /// A clock set back an hour must not hold the next forced off back for that hour while sleep
    /// stays disabled: the spacing counts either way.
    @Test func aClockSetBackDoesNotHoldTheForcedOffBack() {
        var ownership = LidOwnership(owned: true)
        #expect(pass(&ownership))
        #expect(pass(&ownership, at: -3600))
        #expect(!pass(&ownership, at: -3590))
    }

    /// `pmset disablesleep 1` that the user ran on purpose is left alone.
    @Test func leavesTheUsersOwnSettingAlone() {
        var ownership = LidOwnership(owned: false)
        #expect(!pass(&ownership))
        #expect(!ownership.owned)
    }

    @Test func neverEndsLidModeThatIsWantedOnOrOnItsWay() {
        var ownership = LidOwnership(owned: true)
        #expect(!pass(&ownership, wanted: true))
        #expect(!pass(&ownership, lidOn: true))
        #expect(!pass(&ownership, pending: true))
        #expect(ownership.owned)
    }

    /// Without the helper nothing can be sent; the menu says so instead (`LidIssue.sleepStuck`).
    @Test func needsTheHelper() {
        var ownership = LidOwnership(owned: true)
        #expect(!pass(&ownership, helperReady: false))
        #expect(ownership.owned)
    }

    @Test func ownedFromTheRequestUntilTheOffIsConfirmed() {
        var ownership = LidOwnership(owned: false)
        ownership.willAskForLidMode()
        #expect(ownership.owned)
        ownership.offConfirmed()
        #expect(!ownership.owned)
    }

    /// Sleep works again while Wakey asks for nothing: nothing of Wakey's is left on.
    @Test func sleepEnabledEndsOwnership() {
        var ownership = LidOwnership(owned: true)
        #expect(!pass(&ownership, sleepDisabled: false))
        #expect(!ownership.owned)
    }

    /// The first start of a version with the flag takes over a `disablesleep 1` that a registered
    /// helper may have left: a ready one, or one switched off in Login Items that waits for approval.
    /// Without one (a fresh install) the setting is the user's own.
    @Test func adoptsTheSettingOnlyWithARegisteredHelper() {
        for helper in [HelperStatus.ready, .needsApproval] {
            #expect(LidOwnership.adopted(sleepDisabled: true, helper: helper).owned)
            #expect(!LidOwnership.adopted(sleepDisabled: false, helper: helper).owned)
        }
        for helper in [HelperStatus.notInstalled, .unavailable] {
            #expect(!LidOwnership.adopted(sleepDisabled: true, helper: helper).owned)
        }
    }

    /// While a request is out or lid mode is on, the system's state says nothing about what is left over.
    @Test func sleepEnabledDuringARequestKeepsOwnership() {
        for (wanted, lidOn, pending) in [(true, false, false), (false, true, false), (false, false, true)] {
            var ownership = LidOwnership(owned: true)
            #expect(!pass(&ownership, sleepDisabled: false, wanted: wanted, lidOn: lidOn, pending: pending))
            #expect(ownership.owned)
        }
    }
}

@Suite struct LidIssueTests {
    /// The facts as the app fills them in for an engine input, with the helper ready unless said otherwise.
    /// `failing` is the backoff after a failed request; `lastFailed` alone is a failure whose backoff has
    /// ended. A failure is one that asked for lid mode on unless `lastFailedOff`.
    private func issue(
        helper: HelperStatus = .ready, failing: Bool = false, lastFailed: Bool = false, lastFailedOff: Bool = false,
        lidOn: Bool = false, sleepDisabled: Bool = false, owned: Bool = false,
        _ configure: (inout EngineInput) -> Void = { _ in }
    ) -> LidIssue? {
        var input = EngineInput()
        input.helperReady = LidFailures.helperReady(helper, failing: failing, lidOn: lidOn)
        configure(&input)
        let lastFailedRequest: Bool? = failing || lastFailed ? !lastFailedOff : nil
        var facts = LidIssue.Facts()
        facts.decision = LidFailures.shown(Engine.decide(input), input: input, lidOn: lidOn, lastFailedRequest: lastFailedRequest)
        facts.lidAway = input.lidAway
        facts.manualLid = input.manualLid
        facts.autoEnabled = input.autoEnabled
        facts.onBattery = input.onBattery
        facts.batteryPercent = input.batteryPercent
        facts.batteryFloor = input.batteryFloor
        facts.keepOnBattery = input.keepOnBattery
        facts.helper = helper
        facts.helperFailing = failing
        facts.helperLastRequestFailed = lastFailedRequest != nil
        facts.lidOn = lidOn
        facts.sleepDisabled = sleepDisabled
        facts.lidModeOwned = owned
        return LidIssue.current(facts)
    }

    @Test func nothingToSayWhenLidModeWorks() {
        #expect(issue() == nil)
        #expect(issue { $0.lidAway = true } == nil)
        #expect(issue { $0.lidAway = true; $0.aiWorking = true } == nil)
        #expect(issue(helper: .notInstalled) == nil)
    }

    /// A switch the user turned on for lid mode warns before any AI works, so it's seen before the lid closes.
    @Test func explicitSwitchesWarnAboutTheHelperAtOnce() {
        #expect(issue(helper: .notInstalled) { $0.lidAway = true } == .needsInstall)
        #expect(issue(helper: .needsApproval) { $0.lidAway = true } == .needsApproval)
        #expect(issue(helper: .unavailable) { $0.manualLid = true } == .unavailable)
    }

    /// Automatic clamshell only warns once it would turn lid mode on.
    @Test func clamshellWarnsOnlyWhileItWantsLidMode() {
        let clamshell: (inout EngineInput) -> Void = { $0.lidClosed = true; $0.externalDisplay = true }
        #expect(issue(helper: .notInstalled, clamshell) == nil)
        #expect(issue(helper: .notInstalled) { clamshell(&$0); $0.aiWorking = true } == .needsInstall)
        #expect(issue(helper: .needsApproval) { clamshell(&$0); $0.aiWorking = true } == .needsApproval)
    }

    @Test func aFailingHelperIsSaidWhileLidModeIsWanted() {
        #expect(issue(failing: true) { $0.lidAway = true; $0.aiWorking = true } == .failed)
        #expect(issue(failing: true) { $0.lidAway = true } == nil)
    }

    /// After the backoff the engine asks again with the helper counted as ready: the warning stays
    /// until a request succeeds, instead of going away for every retry.
    @Test func aFailingHelperIsStillSaidWhileTheRetryWaits() {
        let working: (inout EngineInput) -> Void = { $0.lidAway = true; $0.aiWorking = true }
        #expect(issue(lastFailed: true, working) == .failed)
        #expect(issue(lastFailed: true) { $0.lidClosed = true; $0.externalDisplay = true; $0.aiWorking = true } == .failed)
        // Nothing wants lid mode: an old failure isn't news.
        #expect(issue(lastFailed: true) { $0.lidAway = true } == nil)
        // A failed off leaves lid mode on: it didn't fail to turn on.
        #expect(issue(lastFailed: true, lidOn: true, working) == nil)
        #expect(issue(failing: true, lidOn: true, working) == nil)
    }

    /// A failure from before lid mode stopped being wanted isn't blamed on the next request while
    /// that one waits for its answer; one that does fail is said again.
    @Test func aStaleFailureIsNotSaidAgainstTheNextRequest() {
        let working: (inout EngineInput) -> Void = { $0.lidAway = true; $0.aiWorking = true }
        for failedOn in [true, false] {
            var failures = LidFailures()
            _ = failures.failed(asking: failedOn)
            // The work ends (lid mode is wanted off), and starts again hours later (wanted on).
            failures.wanted(false)
            failures.wanted(true)
            #expect(failures.lastFailedRequest == nil)
            #expect(issue(lastFailed: failures.lastFailedRequest != nil, working) == nil)
            _ = failures.failed(asking: true)
            #expect(issue(lastFailed: failures.lastFailedRequest != nil, working) == .failed)
        }
    }

    @Test func heat() {
        #expect(issue { $0.lidAway = true; $0.aiWorking = true; $0.thermalHot = true } == .tooHot)
        #expect(issue { $0.lidAway = true; $0.aiWorking = true; $0.thermalHot = true; $0.thermalGuard = false } == nil)
    }

    /// "Keep going with the lid closed" works through auto, which pauses on battery.
    @Test func lidAwayOnBatteryNeedsKeepOnBattery() {
        let onBattery: (inout EngineInput) -> Void = { $0.lidAway = true; $0.onBattery = true; $0.batteryPercent = 80 }
        #expect(issue(onBattery) == .onBattery)
        #expect(issue { onBattery(&$0); $0.aiWorking = true } == .onBattery)
        #expect(issue { onBattery(&$0); $0.keepOnBattery = true } == nil)
        // Auto off: "Keep on battery" wouldn't help.
        #expect(issue { onBattery(&$0); $0.autoEnabled = false } == nil)
        // The switch under Advanced holds lid mode on battery by itself.
        #expect(issue { onBattery(&$0); $0.manualLid = true } == nil)
        // At the battery floor "Keep on battery" wouldn't help either.
        #expect(issue { onBattery(&$0); $0.aiWorking = true; $0.batteryPercent = 10 } == nil)
        #expect(issue { onBattery(&$0); $0.batteryPercent = 20 } == nil)
    }

    @Test func sleepLeftDisabledWithoutTheHelperComesFirst() {
        #expect(issue(helper: .needsApproval, sleepDisabled: true, owned: true) { $0.lidAway = true } == .sleepStuck)
        #expect(issue(helper: .notInstalled, sleepDisabled: true, owned: true) == .sleepStuck)
        // Wakey can undo it itself.
        #expect(issue(sleepDisabled: true, owned: true) == nil)
        // The user's own setting.
        #expect(issue(helper: .notInstalled, sleepDisabled: true, owned: false) == nil)
    }

    /// A ready helper whose forced off failed: said from the failure until an answer succeeds, also
    /// between the backoff and the next forced off, so the warning doesn't come and go.
    @Test func aFailedOffThroughAReadyHelper() {
        #expect(issue(failing: true, lastFailedOff: true, sleepDisabled: true, owned: true) == .offFailed)
        #expect(issue(lastFailed: true, lastFailedOff: true, sleepDisabled: true, owned: true) == .offFailed)
        #expect(issue(lastFailed: true, lastFailedOff: true, sleepDisabled: true, owned: false) == nil)
        #expect(issue(lastFailed: true, lastFailedOff: true, sleepDisabled: false, owned: true) == nil)
    }

    /// While lid mode is wanted, disabled sleep is what the work needs: the card says what keeps lid
    /// mode from working instead of suggesting to turn sleep back on.
    @Test func sleepLeftDisabledIsNotSaidWhileLidModeIsWanted() {
        let working: (inout EngineInput) -> Void = { $0.lidAway = true; $0.aiWorking = true }
        #expect(issue(failing: true, sleepDisabled: true, owned: true, working) == .failed)
        #expect(issue(lastFailed: true, sleepDisabled: true, owned: true, working) == .failed)
        #expect(issue(sleepDisabled: true, owned: true, working) == nil)
        #expect(issue(helper: .needsApproval, sleepDisabled: true, owned: true, working) == .needsApproval)
        #expect(issue(helper: .notInstalled, sleepDisabled: true, owned: true) {
            $0.lidClosed = true; $0.externalDisplay = true; $0.aiWorking = true
        } == .needsInstall)
    }
}
