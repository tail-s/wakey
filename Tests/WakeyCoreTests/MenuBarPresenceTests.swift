import Testing
@testable import WakeyCore

@Suite struct MenuBarPresenceTests {
    private func presence(lidIssue: LidIssue? = nil, _ configure: (inout EngineInput) -> Void = { _ in }) -> MenuBarPresence {
        var input = EngineInput()
        input.helperReady = true
        configure(&input)
        return MenuBarPresence(decision: Engine.decide(input), autoEnabled: input.autoEnabled, lidIssue: lidIssue)
    }

    @Test func eachStateHasItsShape() {
        #expect(presence { $0.autoEnabled = false } == .off)
        #expect(presence() == .armed)
        #expect(presence { $0.aiWorking = true } == .holding)
        #expect(presence { $0.remoteStandby = true } == .holding)
        // A switch under Advanced holds with auto off.
        #expect(presence { $0.autoEnabled = false; $0.manualDisplay = true } == .holding)
    }

    @Test func theBatteryStoppingWhatWasAskedForNeedsAttention() {
        #expect(presence { $0.aiWorking = true; $0.onBattery = true; $0.batteryPercent = 50 } == .attention)
        #expect(presence { $0.aiWorking = true; $0.onBattery = true; $0.batteryPercent = 15; $0.keepOnBattery = true } == .attention)
        // At the floor a switch under Advanced lets go too, with auto off.
        #expect(presence { $0.autoEnabled = false; $0.manualIdle = true; $0.onBattery = true; $0.batteryPercent = 15 } == .attention)

        // Idle on battery: nothing is stopped yet.
        #expect(presence { $0.onBattery = true; $0.batteryPercent = 50 } == .armed)
        // "Keep on battery" lets it hold.
        #expect(presence { $0.aiWorking = true; $0.onBattery = true; $0.batteryPercent = 50; $0.keepOnBattery = true } == .holding)
        // Auto off: the battery stops nothing that was asked for.
        #expect(presence { $0.autoEnabled = false; $0.aiWorking = true; $0.onBattery = true; $0.batteryPercent = 50 } == .off)
    }

    @Test func failedLidModeNeedsAttentionEvenWhileHolding() {
        #expect(presence(lidIssue: .failed) { $0.aiWorking = true; $0.lidAway = true } == .attention)
        #expect(presence(lidIssue: .offFailed) == .attention)
        #expect(presence(lidIssue: .sleepStuck) { $0.autoEnabled = false } == .attention)

        // Setup that is missing, and heat, are said in the menu; the icon stays as it is.
        #expect(presence(lidIssue: .needsInstall) { $0.lidAway = true } == .armed)
        #expect(presence(lidIssue: .needsApproval) { $0.aiWorking = true; $0.lidAway = true } == .holding)
        #expect(presence(lidIssue: .tooHot) { $0.aiWorking = true; $0.lidAway = true } == .holding)
    }

    /// The icon keeps its warning through the backoff and the retry after it, which the engine makes
    /// with the helper counted as ready, so it doesn't change shape with every retry.
    @Test func failedLidModeStaysAttentionWhileTheRetryWaits() {
        for backoff in [true, false] {
            var input = EngineInput()
            input.aiWorking = true
            input.lidAway = true
            input.helperReady = !backoff
            let decision = Engine.decide(input)
            var facts = LidIssue.Facts()
            facts.decision = decision
            facts.lidAway = true
            facts.helper = .ready
            facts.helperFailing = backoff
            facts.helperLastRequestFailed = true
            let issue = LidIssue.current(facts)
            #expect(MenuBarPresence(decision: decision, autoEnabled: true, lidIssue: issue) == .attention, "backoff: \(backoff)")
        }
    }

    /// In every state: "holding" exactly when something is held, unless attention is needed, and
    /// attention from the battery never hides a hold.
    @Test func agreesWithWhatIsHeld() {
        var broken: [EngineInput] = []
        forEveryEngineInput { input in
            let decision = Engine.decide(input)
            let state = MenuBarPresence(decision: decision, autoEnabled: input.autoEnabled, lidIssue: nil)
            let expected: MenuBarPresence
            if decision.reason == .pausedOnBattery || decision.reason == .batteryFloor {
                expected = .attention
            } else if decision.isActive {
                expected = .holding
            } else {
                expected = input.autoEnabled ? .armed : .off
            }
            let ok = state == expected && !(state == .attention && decision.isActive)
            if !ok, broken.count < 5 { broken.append(input) }
        }
        #expect(broken.isEmpty, "\(broken)")
    }
}
