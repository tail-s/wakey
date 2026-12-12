import Testing
@testable import WakeyCore

@Suite struct EngineTests {
    private func input(_ configure: (inout EngineInput) -> Void) -> EngineInput {
        var value = EngineInput()
        value.helperReady = true
        configure(&value)
        return value
    }

    /// The decision that follows `previous`, as the app feeds it back.
    private func decide(after previous: Decision, _ configure: (inout EngineInput) -> Void) -> Decision {
        Engine.decide(input {
            $0.clamshellLidModeWasOn = previous.clamshellLidMode
            configure(&$0)
        })
    }

    @Test func lidOpenOnPowerBlocksIdleSleepOnly() {
        let decision = Engine.decide(input { $0.aiWorking = true })
        #expect(decision.holdIdle)
        #expect(!decision.holdDisplay)
        #expect(!decision.lidMode)
        #expect(decision.reason == .normal)
    }

    @Test func clamshellTurnsOnLidModeAhead() {
        let decision = Engine.decide(input {
            $0.aiWorking = true
            $0.lidClosed = true
            $0.externalDisplay = true
        })
        #expect(decision.holdIdle)
        #expect(decision.lidMode)
        #expect(decision.reason == .clamshell)
    }

    @Test func clamshellAutoCanBeTurnedOff() {
        let decision = Engine.decide(input {
            $0.aiWorking = true
            $0.lidClosed = true
            $0.externalDisplay = true
            $0.clamshellAuto = false
        })
        #expect(decision.holdIdle)
        #expect(!decision.lidMode)
        #expect(decision.reason == .normal)

        // Nobody asked for lid mode, so a missing helper is not worth a warning.
        let withoutHelper = Engine.decide(input {
            $0.aiWorking = true
            $0.lidClosed = true
            $0.externalDisplay = true
            $0.clamshellAuto = false
            $0.helperReady = false
        })
        #expect(!withoutHelper.lidNeedsHelper)
        #expect(withoutHelper.reason == .normal)
    }

    @Test func nothingHeldWhenNoAIIsWorking() {
        let decision = Engine.decide(input { $0.aiWorking = false })
        #expect(!decision.isActive)
        #expect(decision.reason == .idle)
    }

    @Test func remoteStandbyKeepsMacAwakeBetweenTasks() {
        let decision = Engine.decide(input {
            $0.aiWorking = false
            $0.remoteStandby = true
            $0.lidClosed = true
            $0.externalDisplay = true
        })
        #expect(decision.holdIdle)
        #expect(decision.lidMode)
        #expect(decision.reason == .remoteStandby)
    }

    /// Standby promises a reachable Mac, so missing lid mode has to be said there too.
    @Test func standbyWithoutLidModeSaysLidModeIsOff() {
        let clamshell = Engine.decide(input {
            $0.remoteStandby = true
            $0.lidClosed = true
            $0.externalDisplay = true
            $0.helperReady = false
        })
        #expect(clamshell.holdIdle)
        #expect(!clamshell.lidMode)
        #expect(clamshell.reason == .clamshellWithoutLidMode)

        let lidAway = Engine.decide(input {
            $0.remoteStandby = true
            $0.lidAway = true
            $0.helperReady = false
        })
        #expect(lidAway.reason == .lidAwayWithoutLidMode)
    }

    /// Switching the monitor off is exactly when clamshell lid mode is needed.
    @Test func clamshellLidModeSurvivesLosingTheDisplay() {
        let clamshell = Engine.decide(input {
            $0.aiWorking = true
            $0.lidClosed = true
            $0.externalDisplay = true
        })
        #expect(clamshell.clamshellLidMode)

        let working = decide(after: clamshell) {
            $0.aiWorking = true
            $0.lidClosed = true
        }
        #expect(working.holdIdle)
        #expect(working.lidMode)
        #expect(working.reason == .clamshell)
        // Still remembered on the pass after that.
        #expect(working.clamshellLidMode)

        let standby = decide(after: clamshell) {
            $0.remoteStandby = true
            $0.lidClosed = true
        }
        #expect(standby.lidMode)

        let finished = decide(after: clamshell) { $0.lidClosed = true }
        #expect(!finished.isActive)
        #expect(!finished.clamshellLidMode)
        #expect(finished.reason == .idle)

        let unplugged = decide(after: clamshell) {
            $0.aiWorking = true
            $0.lidClosed = true
            $0.onBattery = true
            $0.batteryPercent = 80
        }
        #expect(!unplugged.lidMode)

        let lidOpened = decide(after: clamshell) { $0.aiWorking = true }
        #expect(!lidOpened.lidMode)
    }

    /// A failed request holds lid mode back until the backoff ends (helperReady false). With the
    /// monitor off, clamshell must still want lid mode afterwards, or the work loses it for good.
    @Test func clamshellLidModeSurvivesAFailingHelper() {
        let clamshell = Engine.decide(input {
            $0.aiWorking = true
            $0.lidClosed = true
            $0.externalDisplay = true
        })
        let monitorOff = decide(after: clamshell) {
            $0.aiWorking = true
            $0.lidClosed = true
        }
        #expect(monitorOff.lidMode)

        let failing = decide(after: monitorOff) {
            $0.aiWorking = true
            $0.lidClosed = true
            $0.helperReady = false
        }
        #expect(!failing.lidMode)
        #expect(failing.lidNeedsHelper)
        #expect(failing.clamshellLidMode)
        #expect(failing.reason == .clamshellWithoutLidMode)

        let stillFailing = decide(after: failing) {
            $0.aiWorking = true
            $0.lidClosed = true
            $0.helperReady = false
        }
        #expect(stillFailing.lidNeedsHelper)

        let backoffOver = decide(after: stillFailing) {
            $0.aiWorking = true
            $0.lidClosed = true
        }
        #expect(backoffOver.lidMode)
        #expect(backoffOver.reason == .clamshell)

        // A helper that was never there doesn't make clamshell remember anything.
        let neverReady = Engine.decide(input {
            $0.aiWorking = true
            $0.lidClosed = true
            $0.externalDisplay = true
            $0.helperReady = false
        })
        #expect(!neverReady.clamshellLidMode)
    }

    /// Lid mode that "keep going with the lid closed" or the manual switch turned on is not
    /// clamshell lid mode: closing the lid doesn't make it so, and it ends with its switch.
    @Test func lidModeFromAnotherSwitchEndsWithThatSwitch() {
        let lidAwayOpen = Engine.decide(input {
            $0.aiWorking = true
            $0.lidAway = true
        })
        #expect(lidAwayOpen.lidMode)
        #expect(!lidAwayOpen.clamshellLidMode)

        let lidAwayClosed = decide(after: lidAwayOpen) {
            $0.aiWorking = true
            $0.lidAway = true
            $0.lidClosed = true
        }
        #expect(lidAwayClosed.lidMode)
        #expect(lidAwayClosed.reason == .lidAway)

        let lidAwayOff = decide(after: lidAwayClosed) {
            $0.aiWorking = true
            $0.lidClosed = true
        }
        #expect(lidAwayOff.holdIdle)
        #expect(!lidAwayOff.lidMode)

        let manualOpen = Engine.decide(input {
            $0.remoteStandby = true
            $0.manualLid = true
        })
        let manualClosed = decide(after: manualOpen) {
            $0.remoteStandby = true
            $0.manualLid = true
            $0.lidClosed = true
        }
        #expect(manualClosed.lidMode)
        #expect(manualClosed.reason == .remoteStandby)

        let manualOff = decide(after: manualClosed) {
            $0.remoteStandby = true
            $0.lidClosed = true
        }
        #expect(!manualOff.lidMode)
    }

    /// With a monitor it was clamshell too, whatever else asked for lid mode, so it outlasts the monitor.
    @Test func clamshellIsRememberedNextToAnotherSwitch() {
        let both = Engine.decide(input {
            $0.aiWorking = true
            $0.lidAway = true
            $0.manualLid = true
            $0.lidClosed = true
            $0.externalDisplay = true
        })
        #expect(both.clamshellLidMode)

        let switchesOff = decide(after: both) {
            $0.aiWorking = true
            $0.lidClosed = true
        }
        #expect(switchesOff.lidMode)
        #expect(switchesOff.reason == .clamshell)

        // A manual switch alone is not clamshell: auto has to want lid mode for it.
        let manualOnly = Engine.decide(input {
            $0.manualLid = true
            $0.lidClosed = true
            $0.externalDisplay = true
        })
        #expect(manualOnly.lidMode)
        #expect(!manualOnly.clamshellLidMode)
    }

    /// Both apply with the lid closed on a monitor: clamshell is what the menu names.
    @Test func clamshellComesBeforeLidAwayInTheReason() {
        let both = Engine.decide(input {
            $0.aiWorking = true
            $0.lidAway = true
            $0.lidClosed = true
            $0.externalDisplay = true
        })
        #expect(both.reason == .clamshell)

        let withoutHelper = Engine.decide(input {
            $0.aiWorking = true
            $0.lidAway = true
            $0.lidClosed = true
            $0.externalDisplay = true
            $0.helperReady = false
        })
        #expect(withoutHelper.reason == .clamshellWithoutLidMode)
    }

    @Test func lidClosedWithoutDisplayDoesNotArmLidModeByItself() {
        let closed = Engine.decide(input {
            $0.aiWorking = true
            $0.lidClosed = true
        })
        #expect(closed.holdIdle)
        #expect(!closed.lidMode)
        #expect(closed.reason == .normal)

        let clamshellAutoOff = Engine.decide(input {
            $0.aiWorking = true
            $0.lidClosed = true
            $0.clamshellLidModeWasOn = true
            $0.clamshellAuto = false
        })
        #expect(!clamshellAutoOff.lidMode)

        let lidAway = Engine.decide(input {
            $0.aiWorking = true
            $0.lidClosed = true
            $0.lidAway = true
        })
        #expect(lidAway.lidMode)
        #expect(lidAway.reason == .lidAway)
    }

    @Test func batteryPausesUnlessKeepOnBattery() {
        let paused = Engine.decide(input {
            $0.aiWorking = true
            $0.onBattery = true
            $0.batteryPercent = 80
        })
        #expect(!paused.isActive)
        #expect(paused.reason == .pausedOnBattery)

        let kept = Engine.decide(input {
            $0.aiWorking = true
            $0.onBattery = true
            $0.batteryPercent = 80
            $0.keepOnBattery = true
        })
        #expect(kept.holdIdle)
    }

    @Test func batteryFloorReleasesEverythingIncludingManualToggles() {
        let decision = Engine.decide(input {
            $0.aiWorking = true
            $0.onBattery = true
            $0.keepOnBattery = true
            $0.batteryPercent = 20
            $0.manualIdle = true
            $0.manualLid = true
        })
        #expect(!decision.isActive)
        #expect(decision.reason == .batteryFloor)

        let autoOff = Engine.decide(input {
            $0.autoEnabled = false
            $0.onBattery = true
            $0.batteryPercent = 20
            $0.manualIdle = true
            $0.manualDisplay = true
            $0.manualLid = true
        })
        #expect(!autoOff.isActive)
        #expect(autoOff.reason == .batteryFloor)

        // The lid switch alone counts as well, and at the floor it no longer asks for the helper.
        let lidOnly = Engine.decide(input {
            $0.onBattery = true
            $0.batteryPercent = 20
            $0.manualLid = true
            $0.helperReady = false
        })
        #expect(!lidOnly.isActive)
        #expect(!lidOnly.lidNeedsHelper)
        #expect(lidOnly.reason == .batteryFloor)
    }

    /// Without "Keep on battery" auto never held on battery, so the floor isn't what stopped it.
    @Test func belowTheFloorWithoutKeepOnBatteryIsStillPaused() {
        let decision = Engine.decide(input {
            $0.aiWorking = true
            $0.onBattery = true
            $0.batteryPercent = 10
        })
        #expect(!decision.isActive)
        #expect(decision.reason == .pausedOnBattery)
    }

    @Test func manualSwitchesHoldOnBatteryAboveTheFloor() {
        let decision = Engine.decide(input {
            $0.autoEnabled = false
            $0.onBattery = true
            $0.batteryPercent = 60
            $0.manualIdle = true
            $0.manualDisplay = true
            $0.manualLid = true
        })
        #expect(decision.holdIdle)
        #expect(decision.holdDisplay)
        #expect(decision.lidMode)
        #expect(decision.reason == .manual)
    }

    @Test func manualSwitchHoldsWhileAutoIsPausedOnBattery() {
        let decision = Engine.decide(input {
            $0.aiWorking = true
            $0.onBattery = true
            $0.batteryPercent = 60
            $0.manualIdle = true
        })
        #expect(decision.holdIdle)
        #expect(!decision.lidMode)
        #expect(decision.reason == .manual)
    }

    @Test func manualSwitchIsTheReasonWhileAutoIsIdle() {
        let decision = Engine.decide(input { $0.manualIdle = true })
        #expect(decision.holdIdle)
        #expect(decision.reason == .manual)

        // While auto holds too, its reason says more.
        let working = Engine.decide(input {
            $0.aiWorking = true
            $0.manualIdle = true
        })
        #expect(working.reason == .normal)
    }

    /// "Kept awake by a switch" would be false when the only switch is lid mode and it couldn't turn on.
    @Test func manualLidWithoutLidModeIsNotAReason() {
        let decision = Engine.decide(input {
            $0.manualLid = true
            $0.helperReady = false
        })
        #expect(!decision.isActive)
        #expect(decision.lidNeedsHelper)
        #expect(decision.reason == .idle)
    }

    @Test func lidAwayArmsLidModeWhileLidIsStillOpen() {
        let decision = Engine.decide(input {
            $0.aiWorking = true
            $0.lidAway = true
        })
        #expect(decision.lidMode)
        #expect(decision.reason == .lidAway)
    }

    @Test func lidModeNeedsHelper() {
        let decision = Engine.decide(input {
            $0.aiWorking = true
            $0.lidAway = true
            $0.helperReady = false
        })
        #expect(!decision.lidMode)
        #expect(decision.lidNeedsHelper)
        #expect(decision.holdIdle)
        #expect(decision.reason == .lidAwayWithoutLidMode)
    }

    /// The menu must not say lid mode is on when it isn't: turning off the monitor would sleep the Mac.
    @Test func clamshellWithoutHelperSaysLidModeIsOff() {
        let decision = Engine.decide(input {
            $0.aiWorking = true
            $0.lidClosed = true
            $0.externalDisplay = true
            $0.helperReady = false
        })
        #expect(!decision.lidMode)
        #expect(decision.lidNeedsHelper)
        #expect(decision.reason == .clamshellWithoutLidMode)

        let hot = Engine.decide(input {
            $0.aiWorking = true
            $0.lidClosed = true
            $0.externalDisplay = true
            $0.thermalHot = true
        })
        #expect(!hot.lidMode)
        #expect(hot.reason == .clamshellWithoutLidMode)
    }

    @Test func heatTurnsLidModeOff() {
        let decision = Engine.decide(input {
            $0.manualLid = true
            $0.thermalHot = true
        })
        #expect(!decision.lidMode)
        #expect(decision.lidBlockedByHeat)
        #expect(!decision.lidNeedsHelper)

        // Without the helper there is no lid mode for the heat to turn off.
        let withoutHelper = Engine.decide(input {
            $0.manualLid = true
            $0.thermalHot = true
            $0.helperReady = false
        })
        #expect(withoutHelper.lidNeedsHelper)
        #expect(!withoutHelper.lidBlockedByHeat)

        let noGuard = Engine.decide(input {
            $0.manualLid = true
            $0.thermalHot = true
            $0.thermalGuard = false
        })
        #expect(noGuard.lidMode)
    }

    @Test func manualTogglesWorkWithAutoOff() {
        let decision = Engine.decide(input {
            $0.autoEnabled = false
            $0.aiWorking = true
            $0.manualDisplay = true
        })
        #expect(!decision.holdIdle)
        #expect(decision.holdDisplay)
        #expect(decision.reason == .manual)

        let nothingOn = Engine.decide(input {
            $0.autoEnabled = false
            $0.aiWorking = true
        })
        #expect(!nothingOn.isActive)
        #expect(nothingOn.reason == .autoOff)
    }

    /// Auto wants nothing while it is off, so the battery is not why nothing is held.
    @Test func autoOffIsTheReasonOnBatteryToo() {
        let paused = Engine.decide(input {
            $0.autoEnabled = false
            $0.aiWorking = true
            $0.onBattery = true
            $0.batteryPercent = 80
        })
        #expect(!paused.isActive)
        #expect(paused.reason == .autoOff)

        let atFloor = Engine.decide(input {
            $0.autoEnabled = false
            $0.aiWorking = true
            $0.onBattery = true
            $0.batteryPercent = 20
            $0.keepOnBattery = true
        })
        #expect(atFloor.reason == .autoOff)
    }

    @Test func stepAwayHoldsIdleSleep() {
        let decision = Engine.decide(input {
            $0.autoEnabled = false
            $0.awayHold = true
        })
        #expect(decision.holdIdle)
        #expect(decision.reason == .away)

        let autoIdle = Engine.decide(input { $0.awayHold = true })
        #expect(autoIdle.holdIdle)
        #expect(autoIdle.reason == .away)

        // A switch under Advanced outlasts the step-away hold, so it is the reason to give.
        let withSwitch = Engine.decide(input {
            $0.awayHold = true
            $0.manualIdle = true
        })
        #expect(withSwitch.reason == .manual)
    }

    /// Step away follows auto's battery rule, not the manual switches'.
    @Test func stepAwayPausesOnBattery() {
        let paused = Engine.decide(input {
            $0.awayHold = true
            $0.onBattery = true
            $0.batteryPercent = 60
        })
        #expect(!paused.isActive)
        #expect(paused.reason == .pausedOnBattery)

        // Step away is asked for by hand, so with auto off the battery is still the reason.
        let autoOff = Engine.decide(input {
            $0.autoEnabled = false
            $0.awayHold = true
            $0.onBattery = true
            $0.batteryPercent = 60
        })
        #expect(!autoOff.isActive)
        #expect(autoOff.reason == .pausedOnBattery)

        let kept = Engine.decide(input {
            $0.awayHold = true
            $0.onBattery = true
            $0.batteryPercent = 60
            $0.keepOnBattery = true
        })
        #expect(kept.holdIdle)
        #expect(kept.reason == .away)

        let atFloor = Engine.decide(input {
            $0.awayHold = true
            $0.onBattery = true
            $0.batteryPercent = 20
            $0.keepOnBattery = true
        })
        #expect(!atFloor.isActive)
        #expect(atFloor.reason == .batteryFloor)
    }

    /// Every combination of switches and states, above and at the battery floor: the reason
    /// has to agree with what is held, and lid mode must never be on without someone asking.
    @Test func reasonAgreesWithWhatIsHeldInEveryState() {
        let quiet: Set<Reason> = [.autoOff, .idle, .pausedOnBattery, .batteryFloor]
        var broken: [String] = []
        forEveryEngineInput { input in
            let decision = Engine.decide(input)
            func expect(_ holds: Bool, _ rule: String) {
                if !holds, broken.count < 5 { broken.append("\(rule): \(input) -> \(decision)") }
            }
            let autoWants = input.autoEnabled && (input.aiWorking || input.remoteStandby)
            let belowFloor = input.onBattery && (input.batteryPercent ?? 100) <= input.batteryFloor
            let manualWanted = input.manualIdle || input.manualDisplay || input.manualLid
            // Clamshell needs a monitor, or the memory of lid mode that clamshell had turned on.
            let clamshell = input.lidClosed && input.clamshellAuto && (input.externalDisplay || input.clamshellLidModeWasOn)
            let autoBlocked = input.onBattery && (!input.keepOnBattery || belowFloor)
            let autoActive = autoWants && !autoBlocked

            // Each hold only for whoever asks for it: "Prevent sleep" doesn't keep the screen on.
            expect(decision.holdDisplay == (input.manualDisplay && !belowFloor), "only the display switch keeps the screen on")
            expect(
                decision.holdIdle == (autoActive || (input.awayHold && !autoBlocked) || (input.manualIdle && !belowFloor)),
                "idle sleep is held only for auto, stepping away and the switch"
            )
            expect(decision.isActive == !quiet.contains(decision.reason), "only a quiet reason holds nothing")
            if belowFloor {
                expect(!decision.isActive, "the battery floor releases everything")
            }
            if decision.lidMode {
                expect(input.helperReady, "lid mode needs the helper")
                expect(!(input.thermalGuard && input.thermalHot), "the heat guard turns lid mode off")
                expect(input.manualLid || (autoWants && (input.lidAway || clamshell)), "lid mode needs someone asking for it")
                expect(input.manualLid || !input.onBattery || input.keepOnBattery, "auto lid mode pauses on battery")
            }
            if decision.clamshellLidMode {
                let held = decision.lidMode || (decision.lidNeedsHelper && input.clamshellLidModeWasOn)
                expect(held && autoWants && clamshell, "clamshell lid mode is lid mode that clamshell asks for")
                expect(!input.onBattery || input.keepOnBattery, "clamshell lid mode pauses on battery")
            }

            let fits: Bool
            switch decision.reason {
            case .autoOff: fits = !input.autoEnabled
            case .idle: fits = input.autoEnabled
            case .pausedOnBattery: fits = input.onBattery && !input.keepOnBattery && (autoWants || input.awayHold)
            case .batteryFloor: fits = belowFloor && (manualWanted || ((autoWants || input.awayHold) && input.keepOnBattery))
            case .normal: fits = decision.holdIdle && autoWants && input.aiWorking
            case .remoteStandby: fits = decision.holdIdle && autoWants && !input.aiWorking
            case .clamshell, .lidAway: fits = decision.holdIdle && autoWants && decision.lidMode
            case .clamshellWithoutLidMode, .lidAwayWithoutLidMode: fits = decision.holdIdle && autoWants && !decision.lidMode
            case .manual: fits = input.manualIdle || input.manualDisplay || input.manualLid
            case .away: fits = decision.holdIdle && input.awayHold
            }
            expect(fits, "the reason fits the state")

            // Remembering lid mode only matters once the lid is closed and the display is gone. With a
            // display it is only carried along, while the helper holds lid mode back.
            if input.clamshellLidModeWasOn, !input.lidClosed || input.externalDisplay {
                var fresh = input
                fresh.clamshellLidModeWasOn = false
                let forgotten = Engine.decide(fresh)
                var remembered = decision
                remembered.clamshellLidMode = forgotten.clamshellLidMode
                expect(forgotten == remembered, "remembered lid mode changes nothing with the lid open or a display")
                if decision.clamshellLidMode != forgotten.clamshellLidMode {
                    expect(input.lidClosed && decision.lidNeedsHelper, "a display only carries the memory while the helper holds lid mode back")
                }
            }
        }
        #expect(broken.isEmpty, "\(broken)")
    }

    @Test func situationMapping() {
        #expect(Situation(lidClosed: true, externalDisplay: true) == .clamshell)
        #expect(Situation(lidClosed: true, externalDisplay: false) == .lidClosedNoDisplay)
        #expect(Situation(lidClosed: false, externalDisplay: true) == .lidOpenExternal)
        #expect(Situation(lidClosed: false, externalDisplay: false) == .lidOpen)
    }
}

/// Calls `body` with every combination of the engine's switches and states, above the battery floor and at it.
func forEveryEngineInput(_ body: (EngineInput) -> Void) {
    let flags: [WritableKeyPath<EngineInput, Bool>] = [
        \.autoEnabled, \.remoteStandby, \.keepOnBattery, \.lidAway, \.clamshellAuto, \.thermalGuard,
        \.manualIdle, \.manualDisplay, \.manualLid, \.awayHold, \.aiWorking, \.onBattery,
        \.lidClosed, \.externalDisplay, \.thermalHot, \.helperReady, \.clamshellLidModeWasOn
    ]
    for bits in 0..<(1 << flags.count) {
        for percent in [80, 20] {
            var input = EngineInput()
            for (index, flag) in flags.enumerated() { input[keyPath: flag] = bits & (1 << index) != 0 }
            input.batteryPercent = percent
            body(input)
        }
    }
}
