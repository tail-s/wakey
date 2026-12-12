import Foundation

/// Wakey times its waits with dates, and the clock can be set, by hand or by a large time correction.
/// Without these rules a wait would last as much longer (or shorter) as the clock jumped.
public enum WallClock {
    /// How long ago something happened that was noted on both clocks: the wall clock goes on while
    /// the Mac sleeps, the uptime clock can't be set back. The longer of the two, so neither a sleep
    /// nor a clock set back makes it seem more recent than it was.
    public static func elapsed(since start: Date, uptime startUptime: TimeInterval, now: Date, nowUptime: TimeInterval) -> TimeInterval {
        max(now.timeIntervalSince(start), nowUptime - startUptime)
    }

    /// The uptime at which something dated `start` happened, estimated when Wakey first learns of it:
    /// its age on the wall clock then. A start that seems to lie ahead (the clock was set back) counts
    /// from now.
    public static func uptime(at start: Date, now: Date, nowUptime: TimeInterval) -> TimeInterval {
        nowUptime - max(0, now.timeIntervalSince(start))
    }

    /// Whether a period of `length` seconds that began at `start` still runs. One that seems to begin
    /// later than `now` (the clock was set back) is over.
    public static func isWithin(_ length: TimeInterval, since start: Date, now: Date) -> Bool {
        (0..<length).contains(now.timeIntervalSince(start))
    }
}

/// Notices the wall clock being set, against a steady clock that counts on while the Mac sleeps and
/// can't be set. Wakey moves the dates that time its waits by as much as the wall clock jumped, so
/// each wait keeps its real length, whichever way the clock moved and however far.
public struct ClockJumps {
    /// How far the wall clock was ahead of the steady clock at the first check or the last jump.
    private var lead: TimeInterval?

    public init() {}

    /// Seconds on the steady clock: `CLOCK_MONOTONIC_RAW`, the clock `ContinuousClock` reads.
    public static var steadyNow: TimeInterval {
        TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
    }

    /// How far the wall clock jumped since the last check, forward positive; zero at the first check.
    /// Ordinary time keeping lets the two clocks drift apart by a few seconds a day: that is passed on
    /// once it adds up to a second, so the dates don't change at every check.
    public mutating func jump(now: Date, steady: TimeInterval) -> TimeInterval {
        let lead = now.timeIntervalSinceReferenceDate - steady
        guard let last = self.lead else {
            self.lead = lead
            return 0
        }
        guard abs(lead - last) >= 1 else { return 0 }
        self.lead = lead
        return lead - last
    }
}
