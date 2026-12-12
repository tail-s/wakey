import Foundation

/// Lid mode as the helper keeps it: one switch for the whole Mac, and every app connection is a
/// session that may want it. Sleep stays disabled while at least one session wants it. The helper
/// passes in the call that runs `pmset -a disablesleep`, so that these rules are tested without it.
///
/// Turning sleep back on doesn't look at what it was before lid mode began: a `pmset disablesleep 1`
/// the user ran themselves ends with Wakey's lid mode too.
public final class LidSessions<Session: Hashable>: @unchecked Sendable {
    public typealias Result = (ok: Bool, message: String?)

    private let lock = NSLock()
    private let setSleepDisabled: (Bool) -> Result
    private var wanting: Set<Session> = []
    /// Sleep was disabled through this object and hasn't been turned back on.
    private var disabledSleep = false
    /// The helper is about to exit: nothing may disable sleep again.
    private var closed = false

    public init(setSleepDisabled: @escaping (Bool) -> Result) {
        self.setSleepDisabled = setSleepDisabled
    }

    public func set(_ on: Bool, for session: Session) -> Result {
        lock.lock()
        defer { lock.unlock() }
        if on {
            guard !closed else { return (false, nil) }
            wanting.insert(session)
            let result = apply(true)
            // A session whose request failed holds nothing, or a later off would be ignored.
            if !result.ok { wanting.remove(session) }
            return result
        }
        wanting.remove(session)
        // Another session still wants lid mode. An off with nobody wanting it still runs `pmset`:
        // the app uses it to undo a setting left over from a crash or a restart.
        guard wanting.isEmpty else { return (true, nil) }
        return apply(false)
    }

    /// A session's connection went away. Turns sleep back on once nobody wants lid mode, also after
    /// an off that failed: that session no longer counts as wanting it, but sleep is still disabled.
    public func sessionEnded(_ session: Session) {
        lock.lock()
        defer { lock.unlock() }
        wanting.remove(session)
        guard wanting.isEmpty, disabledSleep else { return }
        apply(false)
    }

    /// Before the helper exits: turns sleep back on if it was disabled here, and refuses to disable
    /// it again before the process is gone.
    public func turnOffForExit() {
        lock.lock()
        defer { lock.unlock() }
        closed = true
        if disabledSleep { apply(false) }
    }

    @discardableResult
    private func apply(_ on: Bool) -> Result {
        let result = setSleepDisabled(on)
        if result.ok { disabledSleep = on }
        return result
    }
}
