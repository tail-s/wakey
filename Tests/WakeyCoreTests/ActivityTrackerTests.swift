import Testing
@testable import WakeyCore

@Suite struct ActivityTrackerTests {
    @Test func averagesOverTheWindow() {
        var tracker = ActivityTracker(window: 60)
        #expect(tracker.averagePercent(1) == nil)
        tracker.record(1, time: 0, cpu: 10)
        #expect(tracker.averagePercent(1) == nil)
        // 0.5 s of CPU in 5 s = 10%.
        tracker.record(1, time: 5, cpu: 10.5)
        #expect(tracker.averagePercent(1) == 10)
    }

    @Test func idleAfterBusyFadesOutOfTheWindow() {
        var tracker = ActivityTracker(window: 60)
        tracker.record(1, time: 0, cpu: 0)
        tracker.record(1, time: 5, cpu: 2)       // busy: 40%
        for second in stride(from: 10, through: 60, by: 5) {
            tracker.record(1, time: Double(second), cpu: 2)
        }
        #expect((tracker.averagePercent(1) ?? 0) > 1)   // the busy stretch is still in the last minute
        for second in stride(from: 65, through: 75, by: 5) {
            tracker.record(1, time: Double(second), cpu: 2)
        }
        #expect(tracker.averagePercent(1) == 0)
    }

    @Test func idleProcessStaysBelowTheThreshold() {
        // An idle Claude Code session measured about 0.2%: 10 ms of CPU every 5 s.
        var tracker = ActivityTracker(window: 60)
        for step in 0...12 {
            tracker.record(7, time: Double(step * 5), cpu: Double(step) * 0.01)
        }
        let percent = tracker.averagePercent(7) ?? 0
        #expect(percent < AgentProcess.Kind.claudeApp.workingThreshold)
        #expect(abs(percent - 0.2) < 0.001)
    }

    @Test func droppingCPUTimeIsNotNegative() {
        var tracker = ActivityTracker(window: 60)
        tracker.record(1, time: 0, cpu: 5)
        tracker.record(1, time: 5, cpu: 3)   // a child exited unwaited
        #expect(tracker.averagePercent(1) == 0)
        tracker.record(1, time: 10, cpu: 3.5)
        #expect(tracker.averagePercent(1) == 5)
    }

    @Test func forgetsFinishedProcesses() {
        var tracker = ActivityTracker(window: 60)
        tracker.record(1, time: 0, cpu: 0)
        tracker.record(1, time: 5, cpu: 1)
        tracker.forget(except: [2])
        #expect(tracker.averagePercent(1) == nil)
    }
}
