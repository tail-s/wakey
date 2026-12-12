import Testing
@testable import WakeyCore

@Suite struct SleepNoticeTests {
    /// What the engine is given: an AI is working and the helper is ready, unless `configure` says otherwise.
    private func state(_ configure: (inout EngineInput) -> Void) -> EngineInput {
        var input = EngineInput()
        input.helperReady = true
        input.aiWorking = true
        configure(&input)
        return input
    }

    private func between(_ previous: EngineInput, _ next: EngineInput) -> SleepNotice? {
        SleepNotice.between(Engine.decide(previous), Engine.decide(next), previousInput: previous, input: next)
    }

    private func blockedByBattery(_ input: EngineInput) -> SleepNotice? {
        SleepNotice.blockedByBattery(Engine.decide(input), input: input)
    }

    @Test func batteryFloorWhileWorking() {
        let before = state { $0.onBattery = true; $0.keepOnBattery = true; $0.batteryPercent = 21 }
        let after = state { $0.onBattery = true; $0.keepOnBattery = true; $0.batteryPercent = 20 }
        #expect(between(before, after) == .batteryFloor)
        #expect(between(after, after) == nil)
    }

    /// "Keep screen on" or the lid switch alone is a hold too, and the floor lets go of it just the same.
    @Test func batteryFloorWithOnlyTheDisplayOrLidModeHeld() {
        for switchOn in [\EngineInput.manualDisplay, \EngineInput.manualLid] {
            let before = state { $0.aiWorking = false; $0[keyPath: switchOn] = true; $0.onBattery = true; $0.batteryPercent = 21 }
            let after = state { $0.aiWorking = false; $0[keyPath: switchOn] = true; $0.onBattery = true; $0.batteryPercent = 20 }
            #expect(Engine.decide(before).isActive)
            #expect(!Engine.decide(before).holdIdle)
            #expect(between(before, after) == .batteryFloor)
        }
    }

    /// With "Keep on battery" the user expects new work to be held, and at the floor it isn't.
    @Test func workStartingAtTheBatteryFloor() {
        let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.keepOnBattery = true; $0.batteryPercent = 18 }
        let working = state { $0.onBattery = true; $0.keepOnBattery = true; $0.batteryPercent = 18 }
        #expect(Engine.decide(idle).reason == .idle)
        #expect(Engine.decide(working).reason == .batteryFloor)
        #expect(between(idle, working) == .batteryFloor)
        #expect(between(working, working) == nil)
        // The charge reaching the floor with nothing held is not news.
        let idleAbove = state { $0.aiWorking = false; $0.onBattery = true; $0.keepOnBattery = true; $0.batteryPercent = 21 }
        #expect(between(idleAbove, idle) == nil)
    }

    @Test func unpluggingWhileWorking() {
        let before = state { _ in }
        let after = state { $0.onBattery = true; $0.batteryPercent = 80 }
        #expect(between(before, after) == .onBattery)
    }

    /// Nothing was held before, but the user expects the work that just started to be.
    @Test func workStartingWhilePausedOnBattery() {
        let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 80 }
        let working = state { $0.onBattery = true; $0.batteryPercent = 80 }
        #expect(Engine.decide(idle).reason == .idle)
        #expect(between(idle, working) == .onBattery)
        #expect(between(working, working) == nil)
        // With "Keep on battery" the work is held, so there is nothing to say.
        let kept = state { $0.onBattery = true; $0.batteryPercent = 80; $0.keepOnBattery = true }
        #expect(between(idle, kept) == nil)
        // Auto was off, so nobody expected the work to be held: turning auto on in the menu shows the reason there.
        let autoOff = state { $0.autoEnabled = false; $0.onBattery = true; $0.batteryPercent = 80 }
        #expect(Engine.decide(autoOff).reason == .autoOff)
        #expect(between(autoOff, working) == nil)
        // A remote session that "Stay awake between tasks" waits for is held the same way.
        let connected = state { $0.aiWorking = false; $0.remoteStandby = true; $0.onBattery = true; $0.batteryPercent = 80 }
        #expect(between(idle, connected) == .onBattery)
    }

    /// At the floor "Keep on battery" changes nothing, so no notice points at it: the battery is low.
    @Test func belowTheFloorTheNewsIsTheLowBattery() {
        let atAC = state { _ in }
        let unpluggedLow = state { $0.onBattery = true; $0.batteryPercent = 15 }
        #expect(Engine.decide(unpluggedLow).reason == .pausedOnBattery)
        #expect(between(atAC, unpluggedLow) == .batteryFloor)
        // Work starting at the floor, exactly at it too.
        let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 20 }
        let working = state { $0.onBattery = true; $0.batteryPercent = 20 }
        #expect(between(idle, working) == .batteryFloor)
        // Stepping away.
        let away = state { $0.aiWorking = false; $0.awayHold = true; $0.onBattery = true; $0.batteryPercent = 18 }
        #expect(blockedByBattery(away) == .batteryFloor)
        // Above the floor the switch would help, so the notice says so.
        let idleAbove = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 21 }
        let workingAbove = state { $0.onBattery = true; $0.batteryPercent = 21 }
        #expect(between(idleAbove, workingAbove) == .onBattery)
    }

    /// Whatever holds or doesn't: at the floor no notice suggests "Keep on battery".
    @Test func noNoticeSuggestsKeepOnBatteryAtTheFloor() {
        var broken: [EngineInput] = []
        forEveryEngineInput { input in
            let atFloor = Engine.belowFloor(onBattery: input.onBattery, percent: input.batteryPercent, floor: input.batteryFloor)
            if atFloor, blockedByBattery(input) == .onBattery, broken.count < 5 { broken.append(input) }
        }
        #expect(broken.isEmpty, "\(broken)")
    }

    /// A manual switch keeps holding on battery, so unplugging doesn't let the Mac sleep.
    @Test func unpluggingWithAManualSwitchIsQuiet() {
        let before = state { $0.manualIdle = true }
        let after = state { $0.manualIdle = true; $0.onBattery = true; $0.batteryPercent = 80 }
        #expect(Engine.decide(after).holdIdle)
        #expect(between(before, after) == nil)
    }

    /// Turning on a switch under Advanced is the user's own doing, and the menu shows that the
    /// floor keeps it from holding. It's not work starting.
    @Test func aSwitchTurnedOnAtTheFloorIsQuiet() {
        for keepOnBattery in [false, true] {
            let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 18; $0.keepOnBattery = keepOnBattery }
            #expect(Engine.decide(idle).reason == .idle)
            for switchOn in [\EngineInput.manualIdle, \EngineInput.manualDisplay, \EngineInput.manualLid] {
                var on = idle
                on[keyPath: switchOn] = true
                #expect(Engine.decide(on).reason == .batteryFloor)
                #expect(between(idle, on) == nil)
            }
        }
    }

    @Test func heatTurnsLidModeOff() {
        let before = state { $0.lidClosed = true; $0.externalDisplay = true }
        let after = state { $0.lidClosed = true; $0.externalDisplay = true; $0.thermalHot = true }
        #expect(between(before, after) == .tooHot)
        // Still hot on the next pass: lid mode was already off, so there is nothing new to say.
        #expect(between(after, after) == nil)
    }

    /// "Turn off screen and step away" turns the screen off whether or not the battery lets it hold.
    @Test func steppingAwayWhenTheBatteryDoesNotLetItHold() {
        func away(_ configure: (inout EngineInput) -> Void) -> EngineInput {
            state { $0.aiWorking = false; $0.autoEnabled = false; $0.awayHold = true; configure(&$0) }
        }
        #expect(blockedByBattery(away { _ in }) == nil)
        #expect(blockedByBattery(away { $0.onBattery = true; $0.batteryPercent = 80 }) == .onBattery)
        #expect(blockedByBattery(away { $0.onBattery = true; $0.batteryPercent = 80; $0.keepOnBattery = true }) == nil)
        #expect(blockedByBattery(away { $0.onBattery = true; $0.batteryPercent = 20; $0.keepOnBattery = true }) == .batteryFloor)
        #expect(blockedByBattery(away { $0.onBattery = true; $0.batteryPercent = 20 }) == .batteryFloor)
        // "Keep screen on" still holds on battery, so the Mac stays awake without the step-away hold.
        #expect(blockedByBattery(away { $0.onBattery = true; $0.batteryPercent = 80; $0.manualDisplay = true }) == nil)
        // Nothing is held, but not because of the battery.
        #expect(blockedByBattery(state { $0.aiWorking = false }) == nil)
    }

    @Test func workEndingNormallyIsQuiet() {
        let before = state { _ in }
        let after = state { $0.aiWorking = false }
        #expect(between(before, after) == nil)
        // Unplugging when nothing was being held isn't worth a notification either.
        let idle = state { $0.aiWorking = false }
        let idleOnBattery = state { $0.aiWorking = false; $0.onBattery = true }
        #expect(between(idle, idleOnBattery) == nil)
    }

    // MARK: Once per unplugged stretch

    /// A notice with what it is about, as `AppModel` hands it to the limit. (`.tooHot`, which the
    /// limit ignores, where the battery is not why nothing holds.)
    private struct Told {
        var notice: SleepNotice
        var decision: Decision
        var input: EngineInput

        init(_ input: EngineInput) {
            self.input = input
            decision = Engine.decide(input)
            notice = SleepNotice.blockedByBattery(decision, input: input) ?? .tooHot
        }

        func allowed(by limit: BatteryNoticeLimit) -> Bool {
            limit.allows(notice, decision: decision, input: input)
        }

        func record(in limit: inout BatteryNoticeLimit, posted: Bool = true) {
            limit.record(notice, decision: decision, input: input, posted: posted)
        }
    }

    @Test func eachNoticeIsSaidOncePerUnpluggedStretch() {
        let paused = Told(state { $0.onBattery = true; $0.batteryPercent = 80 })
        let floor = Told(state { $0.onBattery = true; $0.batteryPercent = 20; $0.keepOnBattery = true })
        #expect(paused.notice == .onBattery)
        #expect(floor.notice == .batteryFloor)
        var limit = BatteryNoticeLimit()
        limit.update(onBattery: true, batteryFloor: 20, batteryPercent: 80)
        #expect(paused.allowed(by: limit))
        paused.record(in: &limit)
        limit.update(onBattery: true, batteryFloor: 20, batteryPercent: 80)
        #expect(!paused.allowed(by: limit))
        // The floor letting go of what "Keep on battery" held is news of its own.
        #expect(floor.allowed(by: limit))
        floor.record(in: &limit)
        #expect(!floor.allowed(by: limit))

        limit.update(onBattery: false, batteryFloor: 20, batteryPercent: 80)
        #expect(paused.allowed(by: limit))
        #expect(floor.allowed(by: limit))
    }

    /// A notice that was dropped (notifications off, or the same one was posted minutes ago) told
    /// nobody. AI work and the rest (standby, a switch) each get their own notice:
    /// standby must not use up the one for the first task.
    @Test func onlyAPostedNoticeUsesUpTheStretchForItsCause() {
        let working = Told(state { $0.onBattery = true; $0.batteryPercent = 80 })
        let standby = Told(state { $0.aiWorking = false; $0.remoteStandby = true; $0.onBattery = true; $0.batteryPercent = 80 })
        #expect(working.notice == .onBattery)
        #expect(standby.notice == .onBattery)
        var limit = BatteryNoticeLimit()
        working.record(in: &limit, posted: false)
        #expect(working.allowed(by: limit))
        standby.record(in: &limit)
        #expect(!standby.allowed(by: limit))
        #expect(working.allowed(by: limit))
        working.record(in: &limit)
        #expect(!working.allowed(by: limit))
    }

    /// Below the floor the pause reads "Battery low", and it is still the pause: one cause doesn't
    /// hear about the battery twice, whichever was said first.
    @Test func noticesCountByWhatTheyTell() {
        let paused = Told(state { $0.onBattery = true; $0.batteryPercent = 25 })
        let pausedLow = Told(state { $0.onBattery = true; $0.batteryPercent = 18 })
        let floor = Told(state { $0.onBattery = true; $0.batteryPercent = 18; $0.keepOnBattery = true })
        #expect(pausedLow.decision.reason == .pausedOnBattery)
        #expect(pausedLow.notice == .batteryFloor)
        #expect(floor.decision.reason == .batteryFloor)

        var limit = BatteryNoticeLimit()
        paused.record(in: &limit)
        #expect(!pausedLow.allowed(by: limit))
        #expect(floor.allowed(by: limit))

        limit = BatteryNoticeLimit()
        pausedLow.record(in: &limit)
        #expect(!paused.allowed(by: limit))
        #expect(!floor.allowed(by: limit))

        limit = BatteryNoticeLimit()
        floor.record(in: &limit)
        #expect(!pausedLow.allowed(by: limit))
        #expect(paused.allowed(by: limit))
    }

    /// The heat notice is not about the battery: lid mode going off is news every time.
    @Test func heatIsNeverLimited() {
        let beforeInput = state { $0.lidClosed = true; $0.externalDisplay = true }
        let hotInput = state { $0.lidClosed = true; $0.externalDisplay = true; $0.thermalHot = true }
        let hot = Engine.decide(hotInput)
        #expect(SleepNotice.between(Engine.decide(beforeInput), hot, previousInput: beforeInput, input: hotInput) == .tooHot)
        var limit = BatteryNoticeLimit()
        limit.record(.tooHot, decision: hot, input: hotInput, posted: true)
        #expect(limit.allows(.tooHot, decision: hot, input: hotInput))
        // Nor does it use up a battery notice.
        let paused = Told(state { $0.onBattery = true; $0.batteryPercent = 80 })
        #expect(paused.allowed(by: limit))
    }

    // MARK: Whole stretches, pass by pass as the app runs them

    /// Runs passes the way `AppModel.refresh()` and `stepAway()` do and keeps what was posted.
    private struct Run {
        private var limit = BatteryNoticeLimit()
        private var decision: Decision
        private var input: EngineInput
        private(set) var posted: [SleepNotice] = []

        init(from input: EngineInput) {
            self.input = input
            decision = Engine.decide(input)
            limit.update(onBattery: input.onBattery, batteryFloor: input.batteryFloor, batteryPercent: input.batteryPercent)
        }

        /// A change of "Keep on battery" or the floor between passes is the user's click, as in the app.
        mutating func pass(_ input: EngineInput, standbyTurnedOn: Bool = false) {
            let next = Engine.decide(input)
            let tightened = (self.input.keepOnBattery && !input.keepOnBattery) || input.batteryFloor > self.input.batteryFloor
            limit.update(onBattery: input.onBattery, batteryFloor: input.batteryFloor, batteryPercent: input.batteryPercent)
            if let notice = SleepNotice.between(
                decision, next, previousInput: self.input, input: input,
                standbyTurnedOn: standbyTurnedOn, batterySettingTightened: tightened
            ) {
                announce(notice, decision: next, input: input)
            }
            decision = next
            self.input = input
        }

        mutating func stepAway(_ input: EngineInput) {
            pass(input)
            if let notice = SleepNotice.blockedByBattery(decision, input: input) { announce(notice, decision: decision, input: input) }
        }

        private mutating func announce(_ notice: SleepNotice, decision: Decision, input: EngineInput) {
            guard limit.allows(notice, decision: decision, input: input) else { return }
            posted.append(notice)
            limit.record(notice, decision: decision, input: input, posted: true)
        }
    }

    /// "Stay awake between tasks" while connected: every remote session would otherwise say it again.
    @Test func remoteSessionsOnBatteryAreSaidOnce() {
        let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 80 }
        var connected = idle
        connected.remoteStandby = true
        var run = Run(from: idle)
        for _ in 1...3 {
            run.pass(connected)
            run.pass(idle)
        }
        #expect(run.posted == [.onBattery])
        // The first task still gets its own notice, and only the first.
        var working = idle
        working.aiWorking = true
        run.pass(working)
        run.pass(idle)
        run.pass(working)
        #expect(run.posted == [.onBattery, .onBattery])
        // Back on power, the next unplugged stretch starts over.
        run.pass(state { _ in })
        run.pass(working)
        #expect(run.posted == [.onBattery, .onBattery, .onBattery])
    }

    /// With "Keep on battery" at the floor every remote session would say "Battery low" again.
    @Test func remoteSessionsAtTheFloorAreSaidOnce() {
        let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 15; $0.keepOnBattery = true }
        var connected = idle
        connected.remoteStandby = true
        var run = Run(from: idle)
        for _ in 1...3 {
            run.pass(connected)
            run.pass(idle)
        }
        #expect(run.posted == [.batteryFloor])
        // The first task still hears that its work won't be held, and only the first.
        var working = idle
        working.aiWorking = true
        run.pass(working)
        #expect(run.posted == [.batteryFloor, .batteryFloor])
        run.pass(idle)
        run.pass(working)
        #expect(run.posted == [.batteryFloor, .batteryFloor])
    }

    /// Turning a switch under Advanced on and off at the floor says nothing, however often.
    @Test func switchesAtTheFloorSayNothing() {
        let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 18 }
        var run = Run(from: idle)
        for switchOn in [\EngineInput.manualIdle, \EngineInput.manualDisplay, \EngineInput.manualLid] {
            var on = idle
            on[keyPath: switchOn] = true
            run.pass(on)
            run.pass(idle)
        }
        #expect(run.posted.isEmpty)
    }

    /// "Keep on battery" turned on and off again while working: the user heard it when unplugging.
    /// The floor letting go later is news of its own.
    @Test func lettingGoAgainInTheSameStretchIsQuiet() {
        let working = state { $0.onBattery = true; $0.batteryPercent = 80 }
        var kept = working
        kept.keepOnBattery = true
        var run = Run(from: state { _ in })
        run.pass(working)
        run.pass(kept)
        run.pass(working)
        #expect(run.posted == [.onBattery])
        var keptLow = kept
        keptLow.batteryPercent = 20
        run.pass(kept)
        run.pass(keptLow)
        #expect(run.posted == [.onBattery, .batteryFloor])
    }

    /// The user lowered the battery floor, so Wakey held again until the charge got there:
    /// the floor letting go at the new floor is news again.
    @Test func aLowerFloorIsNewsAgain() {
        let held = state { $0.onBattery = true; $0.keepOnBattery = true; $0.batteryPercent = 21 }
        var atFloor = held
        atFloor.batteryPercent = 20
        var run = Run(from: held)
        run.pass(atFloor)
        #expect(run.posted == [.batteryFloor])
        var lowered = atFloor
        lowered.batteryFloor = 10
        #expect(Engine.decide(lowered).holdIdle)
        run.pass(lowered)
        lowered.batteryPercent = 10
        run.pass(lowered)
        #expect(run.posted == [.batteryFloor, .batteryFloor])
        // Without a new floor the low battery is said once.
        lowered.batteryPercent = 9
        run.pass(lowered)
        #expect(run.posted == [.batteryFloor, .batteryFloor])
    }

    /// A lower floor that the charge is still at or under holds nothing again: new work doesn't
    /// hear the low battery twice. Nor does a reading that bounces back over the same floor.
    @Test func aLowerFloorThatHoldsNothingIsNotNews() {
        let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.keepOnBattery = true; $0.batteryFloor = 30; $0.batteryPercent = 18 }
        var working = idle
        working.aiWorking = true
        var run = Run(from: idle)
        run.pass(working)
        #expect(run.posted == [.batteryFloor])
        var lowered = working
        lowered.batteryFloor = 20
        #expect(!Engine.decide(lowered).isActive)
        var loweredIdle = lowered
        loweredIdle.aiWorking = false
        run.pass(lowered)
        run.pass(loweredIdle)
        run.pass(lowered)
        #expect(run.posted == [.batteryFloor])

        let held = state { $0.onBattery = true; $0.keepOnBattery = true; $0.batteryPercent = 21 }
        var atFloor = held
        atFloor.batteryPercent = 20
        var bounce = Run(from: held)
        bounce.pass(atFloor)
        bounce.pass(held)
        bounce.pass(atFloor)
        #expect(bounce.posted == [.batteryFloor])
    }

    /// Lowering the floor and raising it back are the user's own clicks: the floor letting go
    /// again is not news. The charge coming down to a lowered floor still is.
    @Test func raisingALoweredFloorBackIsQuiet() {
        let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.keepOnBattery = true; $0.batteryPercent = 15 }
        var working = idle
        working.aiWorking = true
        var lowered = working
        lowered.batteryFloor = 10
        #expect(Engine.decide(lowered).holdIdle)
        var run = Run(from: idle)
        run.pass(working)
        run.pass(lowered)
        run.pass(working)
        #expect(run.posted == [.batteryFloor])
        run.pass(lowered)
        lowered.batteryPercent = 10
        run.pass(lowered)
        #expect(run.posted == [.batteryFloor, .batteryFloor])
    }

    /// Below the floor the pause reads "Battery low", once per stretch as well, and a pause already
    /// said above the floor is not said again in other words when new work starts lower down.
    @Test func workStartingBelowTheFloorIsSaidOnce() {
        let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 18 }
        let working = state { $0.onBattery = true; $0.batteryPercent = 18 }
        var run = Run(from: idle)
        run.pass(working)
        run.pass(idle)
        run.pass(working)
        #expect(run.posted == [.batteryFloor])

        let idleAbove = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 25 }
        let workingAbove = state { $0.onBattery = true; $0.batteryPercent = 25 }
        var drained = Run(from: idleAbove)
        drained.pass(workingAbove)
        drained.pass(idleAbove)
        drained.pass(idle)
        drained.pass(working)
        #expect(drained.posted == [.onBattery])

        // A remote session that standby waits for, the same way.
        var connectedAbove = idleAbove
        connectedAbove.remoteStandby = true
        var connected = idle
        connected.remoteStandby = true
        var remote = Run(from: idleAbove)
        remote.pass(connectedAbove)
        remote.pass(idleAbove)
        remote.pass(idle)
        remote.pass(connected)
        #expect(remote.posted == [.onBattery])
    }

    /// "Keep on battery" turned on or off at the floor and a new task: the user already heard the
    /// battery is low for that work.
    @Test func theLowBatteryIsNotSaidTwiceAfterAClick() {
        // The floor let go of held work; then the switch goes off and new work starts.
        let held = state { $0.onBattery = true; $0.keepOnBattery = true; $0.batteryPercent = 21 }
        var floorLetGo = held
        floorLetGo.batteryPercent = 20
        var switchedOff = floorLetGo
        switchedOff.keepOnBattery = false
        var idleOff = switchedOff
        idleOff.aiWorking = false
        var run = Run(from: held)
        run.pass(floorLetGo)
        run.pass(switchedOff)
        run.pass(idleOff)
        run.pass(switchedOff)
        #expect(run.posted == [.batteryFloor])

        // Paused at the floor; then the switch goes on and new work starts.
        let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 18 }
        let paused = state { $0.onBattery = true; $0.batteryPercent = 18 }
        var switchedOn = paused
        switchedOn.keepOnBattery = true
        var idleOn = switchedOn
        idleOn.aiWorking = false
        var other = Run(from: idle)
        other.pass(paused)
        other.pass(switchedOn)
        other.pass(idleOn)
        other.pass(switchedOn)
        #expect(other.posted == [.batteryFloor])
    }

    /// Turning on "Stay awake between tasks" in the menu is the user's own click, like the hero
    /// switch: the menu shows that it is paused. A remote session connecting later is still said.
    @Test func standbyTurnedOnByHandIsQuiet() {
        let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 80 }
        var standby = idle
        standby.remoteStandby = true
        #expect(Engine.decide(standby).reason == .pausedOnBattery)
        var run = Run(from: idle)
        run.pass(standby, standbyTurnedOn: true)
        run.pass(standby)
        #expect(run.posted.isEmpty)
        run.pass(idle)
        run.pass(standby)
        #expect(run.posted == [.onBattery])

        // Work that starts in the same pass is still news.
        var working = standby
        working.aiWorking = true
        var busy = Run(from: idle)
        busy.pass(working, standbyTurnedOn: true)
        #expect(busy.posted == [.onBattery])
    }

    /// Standby that stays on (scope Always) and waits on the battery doesn't speak for the work: the
    /// first task still hears that it won't be held, and only the first.
    @Test func workWhileStandbyWaitsOnTheBatteryIsStillSaid() {
        let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 60 }
        var standby = idle
        standby.remoteStandby = true
        var working = standby
        working.aiWorking = true
        #expect(Engine.decide(standby).reason == .pausedOnBattery)

        // Turned on by hand while unplugged: that click is quiet, the work isn't.
        var run = Run(from: idle)
        run.pass(standby, standbyTurnedOn: true)
        #expect(run.posted.isEmpty)
        run.pass(working)
        #expect(run.posted == [.onBattery])
        run.pass(standby)
        run.pass(working)
        #expect(run.posted == [.onBattery])

        // On before unplugging: standby hears it, and so does the first task.
        var onPower = standby
        onPower.onBattery = false
        var unplugged = Run(from: onPower)
        unplugged.pass(standby)
        #expect(unplugged.posted == [.onBattery])
        unplugged.pass(working)
        unplugged.pass(standby)
        unplugged.pass(working)
        #expect(unplugged.posted == [.onBattery, .onBattery])

        // At the floor with "Keep on battery" the same, and the news is the low battery.
        let idleLow = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 15; $0.keepOnBattery = true }
        var standbyLow = idleLow
        standbyLow.remoteStandby = true
        var workingLow = standbyLow
        workingLow.aiWorking = true
        #expect(Engine.decide(standbyLow).reason == .batteryFloor)
        var low = Run(from: idleLow)
        low.pass(standbyLow, standbyTurnedOn: true)
        #expect(low.posted.isEmpty)
        low.pass(workingLow)
        low.pass(standbyLow)
        low.pass(workingLow)
        #expect(low.posted == [.batteryFloor])
    }

    /// Turning "Keep on battery" off while it holds is the user's own click: a notice would ask them
    /// to undo it, and the menu says why nothing holds. New work later in the stretch is still said.
    @Test func turningKeepOnBatteryOffWhileHeldIsQuiet() {
        let held = state { $0.onBattery = true; $0.batteryPercent = 60; $0.keepOnBattery = true }
        var off = held
        off.keepOnBattery = false
        var idle = off
        idle.aiWorking = false
        #expect(Engine.decide(held).isActive)
        #expect(Engine.decide(off).reason == .pausedOnBattery)
        var run = Run(from: held)
        run.pass(off)
        run.pass(off)
        #expect(run.posted.isEmpty)
        run.pass(idle)
        run.pass(off)
        #expect(run.posted == [.onBattery])

        // Work that starts in the same pass as the click is still news.
        var idleKept = held
        idleKept.aiWorking = false
        var busy = Run(from: idleKept)
        busy.pass(off)
        #expect(busy.posted == [.onBattery])
    }

    /// Raising the floor over the charge lets go by the user's own click too. The charge coming down
    /// to a floor raised under it, and new work, are still news.
    @Test func raisingTheFloorOverTheChargeIsQuiet() {
        for switchOn in [\EngineInput.aiWorking, \EngineInput.manualIdle] {
            let held = state { $0.aiWorking = false; $0[keyPath: switchOn] = true; $0.onBattery = true; $0.batteryPercent = 25; $0.keepOnBattery = true }
            var raised = held
            raised.batteryFloor = 30
            #expect(Engine.decide(held).isActive)
            #expect(Engine.decide(raised).reason == .batteryFloor)
            var run = Run(from: held)
            run.pass(raised)
            run.pass(raised)
            #expect(run.posted.isEmpty)
        }

        let working = state { $0.onBattery = true; $0.batteryPercent = 25; $0.keepOnBattery = true; $0.batteryFloor = 30 }
        var idle = working
        idle.aiWorking = false
        var run = Run(from: state { $0.onBattery = true; $0.batteryPercent = 25; $0.keepOnBattery = true })
        run.pass(working)
        run.pass(idle)
        run.pass(working)
        #expect(run.posted == [.batteryFloor])

        let above = state { $0.onBattery = true; $0.batteryPercent = 35; $0.keepOnBattery = true }
        var raisedUnder = above
        raisedUnder.batteryFloor = 30
        var reached = raisedUnder
        reached.batteryPercent = 30
        var drained = Run(from: above)
        drained.pass(raisedUnder)
        drained.pass(reached)
        #expect(drained.posted == [.batteryFloor])
    }

    /// A switch under Advanced that the floor keeps from holding is no reason to keep quiet about
    /// work that starts later: without the switch that work would hear the battery is low.
    @Test func workAfterASwitchAtTheFloorIsStillSaid() {
        for keepOnBattery in [false, true] {
            let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = 18; $0.keepOnBattery = keepOnBattery }
            var switched = idle
            switched.manualIdle = true
            var working = switched
            working.aiWorking = true
            #expect(Engine.decide(switched).reason == .batteryFloor)
            var run = Run(from: idle)
            run.pass(switched)
            #expect(run.posted.isEmpty)
            run.pass(working)
            #expect(run.posted == [.batteryFloor])
            run.pass(switched)
            run.pass(working)
            #expect(run.posted == [.batteryFloor])
        }

        // Auto was off: turning it on with work running is the user's own click, switch or not.
        let autoOff = state { $0.autoEnabled = false; $0.manualIdle = true; $0.onBattery = true; $0.batteryPercent = 18 }
        var autoOn = autoOff
        autoOn.autoEnabled = true
        #expect(Engine.decide(autoOff).reason == .batteryFloor)
        #expect(between(autoOff, autoOn) == nil)
    }

    /// Stepping away says it once per stretch, and nothing when another notice already said the
    /// same: the work's, while it runs or after it ended.
    @Test func steppingAwayAgainIsQuiet() {
        for autoEnabled in [true, false] {
            let idle = state { $0.aiWorking = false; $0.autoEnabled = autoEnabled; $0.onBattery = true; $0.batteryPercent = 80 }
            var away = idle
            away.awayHold = true
            var run = Run(from: idle)
            run.stepAway(away)
            #expect(run.posted == [.onBattery])
            run.pass(idle)
            run.stepAway(away)
            #expect(run.posted == [.onBattery])
        }
        for percent in [80, 15] {
            let working = state { $0.onBattery = true; $0.batteryPercent = percent }
            var idle = working
            idle.aiWorking = false
            var awayWorking = working
            awayWorking.awayHold = true
            var awayIdle = idle
            awayIdle.awayHold = true
            let said: SleepNotice = percent > 20 ? .onBattery : .batteryFloor

            var run = Run(from: state { _ in })
            run.pass(working)
            run.stepAway(awayWorking)
            #expect(run.posted == [said])

            var after = Run(from: state { _ in })
            after.pass(working)
            after.pass(idle)
            after.stepAway(awayIdle)
            #expect(after.posted == [said])
        }
    }

    /// Stepping away on battery already said that AI work may stop, and nobody is there to read it
    /// again: work that starts while the user is away says nothing new.
    @Test func workStartingWhileAwayIsQuiet() {
        for (percent, keepOnBattery) in [(60, false), (15, false), (15, true)] {
            let idle = state { $0.aiWorking = false; $0.onBattery = true; $0.batteryPercent = percent; $0.keepOnBattery = keepOnBattery }
            var away = idle
            away.awayHold = true
            var working = away
            working.aiWorking = true
            let said: SleepNotice = percent > 20 ? .onBattery : .batteryFloor
            var run = Run(from: idle)
            run.stepAway(away)
            #expect(run.posted == [said])
            run.pass(working)
            run.pass(away)
            run.pass(working)
            #expect(run.posted == [said])
        }
    }
}
