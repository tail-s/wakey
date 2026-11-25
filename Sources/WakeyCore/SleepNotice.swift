import Foundation

/// Moments when Wakey stops keeping the Mac awake on its own, which the user
/// should hear about because AI work may stop.
public enum SleepNotice: String, CaseIterable, Sendable {
    case batteryFloor
    case onBattery
    case tooHot
    case timerEnded

    /// The notice for a change from one decision to the next, if any.
    /// (`timerEnded` comes from the timer, not from a decision.)
    public static func between(_ previous: Decision, _ next: Decision) -> SleepNotice? {
        if previous.lidMode, next.lidBlockedByHeat { return .tooHot }
        guard previous.holdIdle, !next.holdIdle else { return nil }
        switch next.reason {
        case .batteryFloor: return .batteryFloor
        case .pausedOnBattery: return .onBattery
        default: return nil
        }
    }
}
