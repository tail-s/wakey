import Testing
@testable import WakeyCore

@Suite struct HeroTextTests {
    /// The hero as the app fills it in for an engine input: its decision, and the same switches and battery state.
    private func hero(_ configure: (inout EngineInput) -> Void = { _ in }) -> HeroText {
        var input = EngineInput()
        input.helperReady = true
        configure(&input)
        return hero(for: input)
    }

    private func hero(for input: EngineInput) -> HeroText {
        var hero = HeroText()
        hero.decision = Engine.decide(input)
        hero.autoEnabled = input.autoEnabled
        hero.detectedWorking = input.aiWorking
        hero.standbyActive = input.remoteStandby
        hero.onBattery = input.onBattery
        hero.batteryPercent = input.batteryPercent
        hero.batteryFloor = input.batteryFloor
        hero.keepOnBattery = input.keepOnBattery
        return hero
    }

    /// After the timer ran out: auto is off for the engine until the user is back.
    private func paused(_ configure: (inout EngineInput) -> Void = { _ in }) -> HeroText {
        hero { $0.autoEnabled = false; configure(&$0) }.with { $0.pausedByTimer = true }
    }

    @Test func linesFollowWhatAutoIsDoing() {
        #expect(hero().line == .heroIdle)
        #expect(hero { $0.aiWorking = true }.line == .heroWorkingFormat)
        #expect(hero { $0.remoteStandby = true }.line == .heroRemote)
        #expect(hero { $0.remoteStandby = true }.with { $0.standbyScope = .whileConnected }.line == .heroRemoteSession)
        // Work comes first, also on standby.
        #expect(hero { $0.aiWorking = true; $0.remoteStandby = true }.line == .heroWorkingFormat)
    }

    /// "Awake between tasks" is only said while standby holds: paused on battery or at the floor,
    /// the Mac may sleep, and the reason says so under a hero that doesn't claim otherwise.
    @Test func standbyPausedByTheBatteryIsNotCalledAwake() {
        let paused = hero { $0.remoteStandby = true; $0.onBattery = true; $0.batteryPercent = 60 }
        #expect(paused.decision.reason == .pausedOnBattery)
        #expect(paused.line == .heroIdle)
        #expect(paused.reason == .reasonPausedOnBattery)
        #expect(!paused.standbyHolds)

        let low = hero { $0.remoteStandby = true; $0.onBattery = true; $0.batteryPercent = 15; $0.keepOnBattery = true }
        #expect(low.decision.reason == .batteryFloor)
        #expect(low.line == .heroIdle)
        #expect(low.reason == .reasonBatteryFloor)
        #expect(!low.standbyHolds)

        // "Keep on battery" above the floor: standby holds.
        let kept = hero { $0.remoteStandby = true; $0.onBattery = true; $0.batteryPercent = 60; $0.keepOnBattery = true }
        #expect(kept.line == .heroRemote)
        #expect(kept.standbyHolds)

        // A connected session is still connected; the reason says it isn't held.
        let session = paused.with { $0.standbyScope = .whileConnected }
        #expect(session.line == .heroRemoteSession)
        #expect(!session.standbyHolds)

        // With auto off nothing holds, standby or not.
        #expect(!hero { $0.autoEnabled = false; $0.remoteStandby = true }.standbyHolds)
    }

    /// In every state: "Awake between tasks" only where Wakey keeps the Mac awake.
    @Test func awakeBetweenTasksIsOnlySaidWhileHeld() {
        var broken: [EngineInput] = []
        forEveryEngineInput { input in
            let hero = hero(for: input)
            if hero.line == .heroRemote, !(hero.decision.holdIdle && hero.standbyHolds), broken.count < 5 { broken.append(input) }
        }
        #expect(broken.isEmpty, "\(broken)")
    }

    @Test func autoOffSaysWhenSomethingIsKeptOnByHand() {
        let off = hero { $0.autoEnabled = false }
        #expect(off.line == .heroOff)
        #expect(off.reason == .reasonAutoOff)

        let byHand = hero { $0.autoEnabled = false; $0.manualDisplay = true }
        #expect(byHand.line == .heroOffManual)
        #expect(byHand.reason == .reasonManual)
    }

    /// The pause is not a plain "off": auto comes back by itself, so the hero keeps saying
    /// why it is off, also when a switch under Advanced is turned on meanwhile.
    @Test func timerPauseIsSaidEvenWhileASwitchHolds() {
        let nothingOn = paused()
        #expect(nothingOn.line == .heroTimerEnded)
        #expect(nothingOn.reason == .reasonTimerEnded)

        let byHand = paused { $0.manualIdle = true }
        #expect(byHand.decision.isActive)
        #expect(byHand.line == .heroTimerEnded)
        #expect(byHand.reason == .reasonManual)

        // Work that goes on during the pause is not held, and the hero doesn't say "working".
        #expect(paused { $0.aiWorking = true }.line == .heroTimerEnded)
    }

    /// "The timer ended, so the Mac may sleep" is untrue while an AI app blocks sleep itself.
    @Test func timerPauseNamesTheAppsThatBlockSleep() {
        let blocked = paused { $0.aiWorking = true }.with { $0.othersBlockSleep = true }
        #expect(blocked.reason == .reasonTimerEndedOthersBlockFormat)

        // Wakey holds by hand: that is why the Mac is awake, whoever else blocks sleep.
        let byHand = paused { $0.manualIdle = true }.with { $0.othersBlockSleep = true }
        #expect(byHand.reason == .reasonManual)
    }

    @Test func otherAppsBlockingSleepIsSaidWhenWakeyHoldsNothing() {
        #expect(hero().reason == .reasonIdle)
        #expect(hero().with { $0.othersBlockSleep = true }.reason == .reasonOthersBlockFormat)
        #expect(hero { $0.autoEnabled = false }.with { $0.othersBlockSleep = true }.reason == .reasonOthersBlockFormat)
        // While Wakey holds, its own reason stands.
        #expect(hero { $0.aiWorking = true }.with { $0.othersBlockSleep = true }.reason == .reasonNormal)
        #expect(hero { $0.manualIdle = true }.with { $0.othersBlockSleep = true }.reason == .reasonManual)
    }

    @Test func releaseWaitCountsDownAndSaysThatWakeyLetsGo() {
        let waiting = hero { $0.aiWorking = true }.with { $0.detectedWorking = false; $0.graceMinutesLeft = 3 }
        #expect(waiting.line == .heroGraceFormat)
        #expect(waiting.reason == .reasonGrace)

        // Standby holds on after the wait: no countdown, and its reason already.
        let standby = hero { $0.aiWorking = true; $0.remoteStandby = true }.with {
            $0.detectedWorking = false
            $0.reasonAfterWait = .remoteStandby
        }
        #expect(standby.decision.reason == .normal)
        #expect(standby.line == .heroRemote)
        #expect(standby.reason == .reasonRemoteStandby)

        // A lid reason matters more than the countdown.
        let clamshell = hero { $0.aiWorking = true; $0.lidClosed = true; $0.externalDisplay = true }.with {
            $0.detectedWorking = false
            $0.graceMinutesLeft = 3
        }
        #expect(clamshell.line == .heroGraceFormat)
        #expect(clamshell.reason == .reasonClamshell)
    }

    @Test func idleOnBatteryWarnsBeforeWorkStarts() {
        let idle = hero { $0.onBattery = true; $0.batteryPercent = 80 }
        #expect(idle.decision.reason == .idle)
        #expect(idle.reason == .reasonIdleOnBattery)
        #expect(idle.canOfferKeepOnBattery)
        // The warning matters more than who else blocks sleep.
        #expect(idle.with { $0.othersBlockSleep = true }.reason == .reasonIdleOnBattery)

        let kept = hero { $0.onBattery = true; $0.batteryPercent = 80; $0.keepOnBattery = true }
        #expect(kept.reason == .reasonIdle)
        #expect(!kept.canOfferKeepOnBattery)

        let onPower = hero { $0.batteryPercent = 80 }
        #expect(onPower.reason == .reasonIdle)
        #expect(!onPower.canOfferKeepOnBattery)
    }

    /// At the battery floor "Keep on battery" changes nothing, so the menu must not point at it.
    @Test func atTheBatteryFloorKeepOnBatteryIsNotOffered() {
        for percent in [20, 15] {
            let idle = hero { $0.onBattery = true; $0.batteryPercent = percent }
            #expect(idle.decision.reason == .idle)
            #expect(idle.reason == .reasonBatteryFloor)
            #expect(!idle.canOfferKeepOnBattery)

            // With the switch on, idle says the same before work starts.
            let kept = hero { $0.onBattery = true; $0.batteryPercent = percent; $0.keepOnBattery = true }
            #expect(kept.reason == .reasonBatteryFloor)
            #expect(!kept.canOfferKeepOnBattery)

            // Work is paused, and the menu says why as the notice does: the battery is low.
            let working = hero { $0.aiWorking = true; $0.onBattery = true; $0.batteryPercent = percent }
            #expect(working.decision.reason == .pausedOnBattery)
            #expect(working.reason == .reasonBatteryFloor)
            #expect(!working.canOfferKeepOnBattery)

            // Stepping away the same.
            let away = hero { $0.awayHold = true; $0.onBattery = true; $0.batteryPercent = percent }
            #expect(away.decision.reason == .pausedOnBattery)
            #expect(away.reason == .reasonBatteryFloor)

            let workingKept = hero { $0.aiWorking = true; $0.onBattery = true; $0.batteryPercent = percent; $0.keepOnBattery = true }
            #expect(workingKept.reason == .reasonBatteryFloor)
            #expect(!workingKept.canOfferKeepOnBattery)
        }
    }

    /// The warning sign goes with what the battery stopped, not with every sentence about the battery.
    @Test func onlyWhatTheBatteryStoppedWarns() {
        #expect(hero { $0.aiWorking = true; $0.onBattery = true; $0.batteryPercent = 50 }.warns)
        #expect(hero { $0.aiWorking = true; $0.onBattery = true; $0.batteryPercent = 15 }.warns)
        #expect(hero { $0.manualIdle = true; $0.onBattery = true; $0.batteryPercent = 15 }.warns)
        // Idle at the floor says the battery is low, and work that starts won't be held.
        #expect(hero { $0.onBattery = true; $0.batteryPercent = 15 }.warns)

        // Nothing has been stopped yet, or something holds.
        #expect(!hero { $0.onBattery = true; $0.batteryPercent = 50 }.warns)
        #expect(!hero { $0.aiWorking = true }.warns)
        #expect(!hero { $0.manualIdle = true; $0.onBattery = true; $0.batteryPercent = 50 }.warns)
        #expect(!hero { $0.autoEnabled = false; $0.aiWorking = true; $0.onBattery = true; $0.batteryPercent = 50 }.warns)
    }

    @Test func pausedOnBatteryOffersKeepOnBattery() {
        let working = hero { $0.aiWorking = true; $0.onBattery = true; $0.batteryPercent = 21 }
        #expect(working.reason == .reasonPausedOnBattery)
        #expect(working.canOfferKeepOnBattery)

        // Step away follows the same rule, with auto off too.
        let away = hero { $0.autoEnabled = false; $0.awayHold = true; $0.onBattery = true; $0.batteryPercent = 80 }
        #expect(away.reason == .reasonPausedOnBattery)
        #expect(away.canOfferKeepOnBattery)

        // Auto is off: the battery is not what keeps Wakey from holding.
        let off = hero { $0.autoEnabled = false; $0.aiWorking = true; $0.onBattery = true; $0.batteryPercent = 80 }
        #expect(off.reason == .reasonAutoOff)
        #expect(!off.canOfferKeepOnBattery)

        // A switch under Advanced holds on battery, so there is nothing to offer.
        let byHand = hero { $0.aiWorking = true; $0.manualIdle = true; $0.onBattery = true; $0.batteryPercent = 80 }
        #expect(byHand.reason == .reasonManual)
        #expect(!byHand.canOfferKeepOnBattery)
    }

    /// In every state: the switch is offered exactly when turning it on makes Wakey hold,
    /// now or once work starts.
    @Test func keepOnBatteryIsOfferedOnlyWhereItHelps() {
        var broken: [EngineInput] = []
        forEveryEngineInput { input in
            var helps = false
            if input.onBattery, !input.keepOnBattery {
                var kept = input
                kept.keepOnBattery = true
                switch Engine.decide(input).reason {
                case .pausedOnBattery: helps = Engine.decide(kept).isActive
                case .idle:
                    kept.aiWorking = true
                    helps = Engine.decide(kept).holdIdle
                default: break
                }
            }
            if hero(for: input).canOfferKeepOnBattery != helps, broken.count < 5 { broken.append(input) }
        }
        #expect(broken.isEmpty, "\(broken)")
    }

    @Test func everyOtherReasonHasItsSentence() {
        let cases: [(HeroText, L10nKey)] = [
            (hero { $0.aiWorking = true }, .reasonNormal),
            (hero { $0.remoteStandby = true }, .reasonRemoteStandby),
            (hero { $0.remoteStandby = true }.with { $0.standbyScope = .whileConnected }, .reasonRemoteSession),
            (hero { $0.aiWorking = true; $0.lidClosed = true; $0.externalDisplay = true }, .reasonClamshell),
            (hero { $0.aiWorking = true; $0.lidClosed = true; $0.externalDisplay = true; $0.helperReady = false }, .reasonClamshellWithoutLidMode),
            (hero { $0.aiWorking = true; $0.lidAway = true }, .reasonLidAway),
            (hero { $0.aiWorking = true; $0.lidAway = true; $0.helperReady = false }, .reasonLidAwayWithoutLidMode),
            (hero { $0.awayHold = true }, .reasonAway),
            (hero { $0.manualIdle = true; $0.onBattery = true; $0.batteryPercent = 20 }, .reasonBatteryFloor)
        ]
        for (hero, key) in cases {
            #expect(hero.reason == key, "\(hero.decision.reason)")
        }
    }
}

private extension HeroText {
    /// A copy with session state the engine input doesn't carry.
    func with(_ adjust: (inout HeroText) -> Void) -> HeroText {
        var copy = self
        adjust(&copy)
        return copy
    }
}
