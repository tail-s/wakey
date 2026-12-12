import Foundation

/// What the menu bar icon says at a glance. Each state has its own shape, so it reads without
/// comparing opacity (macOS dims every item on a display that isn't active).
public enum MenuBarPresence: String, Equatable, Sendable {
    /// Auto is off and nothing is held.
    case off
    /// Auto is on and watching; sleep is allowed until work starts.
    case armed
    /// Wakey keeps the Mac awake.
    case holding
    /// Wakey wants to hold but can't: the battery paused it, or lid mode failed.
    case attention

    /// - Parameter autoEnabled: auto mode as it acts right now (off while the timer's pause lasts).
    public init(decision: Decision, autoEnabled: Bool, lidIssue: LidIssue?) {
        // Lid mode that failed comes first, also while idle sleep is held: the lid or the display
        // going away would sleep the Mac.
        let lidFailed = lidIssue == .failed || lidIssue == .offFailed || lidIssue == .sleepStuck
        // Both reasons mean something wanted the Mac awake and the battery said no; nothing is held then.
        let batteryStopped = decision.reason == .pausedOnBattery || decision.reason == .batteryFloor
        if lidFailed || batteryStopped {
            self = .attention
        } else if decision.isActive {
            self = .holding
        } else {
            self = autoEnabled ? .armed : .off
        }
    }
}
