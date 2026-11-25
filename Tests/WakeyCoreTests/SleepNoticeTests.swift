import Testing
@testable import WakeyCore

@Suite struct SleepNoticeTests {
    private func decide(_ configure: (inout EngineInput) -> Void) -> Decision {
        var input = EngineInput()
        input.helperReady = true
        input.aiWorking = true
        configure(&input)
        return Engine.decide(input)
    }

    @Test func batteryFloorWhileWorking() {
        let before = decide { $0.onBattery = true; $0.keepOnBattery = true; $0.batteryPercent = 21 }
        let after = decide { $0.onBattery = true; $0.keepOnBattery = true; $0.batteryPercent = 20 }
        #expect(SleepNotice.between(before, after) == .batteryFloor)
        #expect(SleepNotice.between(after, after) == nil)
    }

    @Test func unpluggingWhileWorking() {
        let before = decide { _ in }
        let after = decide { $0.onBattery = true; $0.batteryPercent = 80 }
        #expect(SleepNotice.between(before, after) == .onBattery)
    }

    @Test func heatTurnsLidModeOff() {
        let before = decide { $0.lidClosed = true; $0.externalDisplay = true }
        let after = decide { $0.lidClosed = true; $0.externalDisplay = true; $0.thermalHot = true }
        #expect(SleepNotice.between(before, after) == .tooHot)
    }

    @Test func workEndingNormallyIsQuiet() {
        let before = decide { _ in }
        let after = decide { $0.aiWorking = false }
        #expect(SleepNotice.between(before, after) == nil)
        // Unplugging when nothing was being held isn't worth a notification either.
        let idle = decide { $0.aiWorking = false }
        let idleOnBattery = decide { $0.aiWorking = false; $0.onBattery = true }
        #expect(SleepNotice.between(idle, idleOnBattery) == nil)
    }
}
