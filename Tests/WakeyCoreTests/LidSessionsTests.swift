import Foundation
import Testing
@testable import WakeyCore

@Suite struct LidSessionsTests {
    /// Stands in for `pmset -a disablesleep`: records every call and fails the ones it is told to.
    private final class Pmset {
        var calls: [Bool] = []
        var failNext = false

        func run(_ on: Bool) -> LidSessions<String>.Result {
            calls.append(on)
            defer { failNext = false }
            return failNext ? (false, "pmset failed") : (true, nil)
        }
    }

    private func sessions(_ pmset: Pmset) -> LidSessions<String> {
        LidSessions(setSleepDisabled: pmset.run)
    }

    /// Sleep stays disabled while one session wants it; the last off turns it back on.
    @Test func sleepStaysDisabledWhileAnySessionWantsIt() {
        let pmset = Pmset()
        let lid = sessions(pmset)
        #expect(lid.set(true, for: "A").ok)
        #expect(lid.set(true, for: "B").ok)
        #expect(lid.set(false, for: "A").ok)
        #expect(pmset.calls == [true, true])
        #expect(lid.set(false, for: "B").ok)
        #expect(pmset.calls == [true, true, false])
    }

    /// The app's forced off undoes a leftover setting with nobody wanting lid mode.
    @Test func anOffWithNobodyWantingItStillTurnsSleepOn() {
        let pmset = Pmset()
        let lid = sessions(pmset)
        #expect(lid.set(false, for: "A").ok)
        #expect(pmset.calls == [false])
    }

    /// An off from a session that never asked doesn't end lid mode that another session holds.
    @Test func anOffFromAnotherSessionLeavesLidModeOn() {
        let pmset = Pmset()
        let lid = sessions(pmset)
        _ = lid.set(true, for: "A")
        #expect(lid.set(false, for: "B").ok)
        lid.sessionEnded("B")
        #expect(pmset.calls == [true])
    }

    /// A session whose "on" failed holds nothing: its end runs nothing, and a later off still runs.
    @Test func aFailedOnHoldsNothing() {
        let pmset = Pmset()
        let lid = sessions(pmset)
        pmset.failNext = true
        let result = lid.set(true, for: "A")
        #expect(!result.ok)
        #expect(result.message == "pmset failed")
        lid.sessionEnded("A")
        #expect(pmset.calls == [true])
        _ = lid.set(false, for: "B")
        #expect(pmset.calls == [true, false])
    }

    /// The app quit or crashed with lid mode on.
    @Test func theLastSessionEndingTurnsSleepOn() {
        let pmset = Pmset()
        let lid = sessions(pmset)
        _ = lid.set(true, for: "A")
        _ = lid.set(true, for: "B")
        lid.sessionEnded("A")
        #expect(pmset.calls == [true, true])
        lid.sessionEnded("B")
        #expect(pmset.calls == [true, true, false])
        // Already back on: nothing more to undo.
        lid.sessionEnded("B")
        #expect(pmset.calls == [true, true, false])
    }

    /// An off that failed leaves sleep disabled, so the session's end tries again.
    @Test func aFailedOffIsRetriedWhenTheSessionEnds() {
        let pmset = Pmset()
        let lid = sessions(pmset)
        _ = lid.set(true, for: "A")
        pmset.failNext = true
        #expect(!lid.set(false, for: "A").ok)
        lid.sessionEnded("A")
        #expect(pmset.calls == [true, false, false])
    }

    /// Before the helper exits it undoes only what it did, and nothing turns lid mode on again.
    @Test func exitUndoesOnlyWhatTheHelperDid() {
        let untouched = Pmset()
        sessions(untouched).turnOffForExit()
        #expect(untouched.calls.isEmpty)

        let pmset = Pmset()
        let lid = sessions(pmset)
        _ = lid.set(true, for: "A")
        lid.turnOffForExit()
        #expect(pmset.calls == [true, false])
        #expect(!lid.set(true, for: "B").ok)
        #expect(pmset.calls == [true, false])
    }
}
