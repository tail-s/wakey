import AppKit
import Darwin
import IOKit.pwr_mgt
import WakeyCore

enum AIApp: String, CaseIterable, Identifiable {
    case claude, chatGPT, antigravity, terminal
    var id: String { rawValue }
}

/// Which apps the user wants Wakey to watch (Settings › Detection).
struct WatchSettings: Equatable {
    var claude = true
    var chatGPT = true
    var antigravity = true
    var terminal = true

    subscript(app: AIApp) -> Bool {
        get {
            switch app {
            case .claude: return claude
            case .chatGPT: return chatGPT
            case .antigravity: return antigravity
            case .terminal: return terminal
            }
        }
        set {
            switch app {
            case .claude: claude = newValue
            case .chatGPT: chatGPT = newValue
            case .antigravity: antigravity = newValue
            case .terminal: terminal = newValue
            }
        }
    }
}

struct AIStatus: Equatable {
    var working: Set<AIApp> = []
    var running: Set<AIApp> = []
    /// AI apps that hold their own idle-sleep assertion right now.
    var holdingSleep: Set<AIApp> = []

    var isWorking: Bool { !working.isEmpty }
}

/// What a sample measured, for `--status`. Apart from `AIStatus`, whose changes
/// redraw the menu, because these numbers move with every sample.
struct AgentActivity {
    /// Highest average CPU use of each app's agents, in percent.
    var apps: [AIApp: Double] = [:]
    /// The same for each command name the user added that is running (0 until it has two samples).
    var custom: [String: Double] = [:]
}

/// Decides whether AI agents are working, from:
/// 1. Claude Code hook markers (exact start, and finish unless the turn stopped
///    without a Stop hook), when the user added them,
/// 2. the CPU that each agent process and the commands it runs use, averaged over a minute.
///
/// The apps' own sleep assertions only show up as "holding sleep": the Claude and
/// ChatGPT apps can hold them for days while their agents sit idle.
final class AIDetector {
    static let claudeBundleID = "com.anthropic.claudefordesktop"
    static let chatGPTBundleID = "com.openai.codex"
    static let antigravityBundleID = "com.google.antigravity"

    /// How an executable path classifies, when its arguments don't matter.
    private enum PathClass {
        case known(AgentProcess.Kind?)
        case needsArguments
    }

    private var tracker = ActivityTracker(window: 60)
    /// When each tracked process tree last worked: a hook marker counts while its session was busy lately.
    /// On both clocks, so neither a sleep nor a clock set back extends that (see `WallClock.elapsed`).
    /// The uptime alone, which stops while the Mac sleeps, says how long Wakey has seen the session quiet.
    private var lastBusy: [pid_t: (date: Date, uptime: Double)] = [:]
    /// When Wakey started measuring each tracked process tree, in uptime seconds.
    private var watchedSince: [pid_t: Double] = [:]
    /// The uptime at which the hook wrote each marker, estimated when Wakey first saw that write
    /// (see `WallClock.uptime`), so a clock set back later doesn't make the last prompt seem recent.
    private var markerUptimes: [URL: (written: Date, uptime: Double)] = [:]
    /// The paths of the last scan and the command names they were classified with,
    /// so most processes are classified once and not on every sample.
    private var classes: [String: PathClass] = [:]
    private var classesCustom: Set<String> = []
    /// False for `--status` and snapshots, which must not change anything on disk.
    private let removesMarkers: Bool
    private let timebase: mach_timebase_info_data_t

    /// - Parameter removesMarkers: whether to delete Claude Code markers of finished or abandoned sessions.
    init(removesMarkers: Bool) {
        self.removesMarkers = removesMarkers
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        timebase = info
    }

    /// - Parameter custom: command names the user added; they count as terminal agents.
    func sample(watch: WatchSettings, custom: Set<String>) -> (status: AIStatus, activity: AgentActivity) {
        var status = AIStatus()
        var measured = AgentActivity()

        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        if running.contains(Self.claudeBundleID) { status.running.insert(.claude) }
        if running.contains(Self.chatGPTBundleID) { status.running.insert(.chatGPT) }
        if running.contains(Self.antigravityBundleID) { status.running.insert(.antigravity) }

        let holders = Self.bundleIDsHoldingIdleSleep()
        if holders.contains(Self.claudeBundleID) { status.holdingSleep.insert(.claude) }
        if holders.contains(Self.chatGPTBundleID) { status.holdingSleep.insert(.chatGPT) }

        let now = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9
        let date = Date()
        let table = Self.processes()
        // A failed scan says nothing about the agents. Nothing counts as working this once (the release
        // wait covers it), and what earlier samples measured is kept for the next one.
        guard !table.isEmpty else { return (status, measured) }
        var children: [pid_t: [pid_t]] = [:]
        for process in table { children[process.parent, default: []].append(process.pid) }
        var tracked = Set<pid_t>()

        /// Records a process tree's CPU (once per sample) and returns its average, if there is one yet.
        func track(_ pid: pid_t, threshold: Double) -> Double? {
            tracked.insert(pid)
            if watchedSince[pid] == nil { watchedSince[pid] = now }
            tracker.record(pid, time: now, cpu: treeCPUSeconds(pid, children: children))
            guard let percent = tracker.averagePercent(pid) else { return nil }
            if percent >= threshold { lastBusy[pid] = (date, now) }
            return percent
        }

        let previous = custom == classesCustom ? classes : [:]
        var seen: [String: PathClass] = [:]
        var kinds: [pid_t: AgentProcess.Kind] = [:]
        for process in table {
            guard let path = process.path else { continue }
            let pathClass = seen[path] ?? previous[path] ?? (
                AgentProcess.needsArguments(path: path, custom: custom)
                    ? .needsArguments : .known(AgentProcess.classify(path: path, custom: custom))
            )
            seen[path] = pathClass
            var arguments: [String] = []
            let kind: AgentProcess.Kind?
            switch pathClass {
            case .known(let known):
                kind = known
            case .needsArguments:
                arguments = Self.arguments(of: process.pid)
                kind = AgentProcess.classify(path: path, arguments: arguments, custom: custom)
            }
            guard let kind else { continue }
            kinds[process.pid] = kind
            let app = Self.app(for: kind)
            if kind == .terminal { status.running.insert(.terminal) }
            guard watch[app] else { continue }
            let percent = track(process.pid, threshold: kind.workingThreshold)
            if kind == .terminal, let name = AgentProcess.customName(path: path, arguments: arguments, custom: custom) {
                measured.custom[name] = max(measured.custom[name] ?? 0, percent ?? 0)
            }
            guard let percent else { continue }
            measured.apps[app] = max(measured.apps[app] ?? 0, percent)
            if percent >= kind.workingThreshold { status.working.insert(app) }
        }
        classes = seen
        classesCustom = custom

        // Claude Code hook markers.
        var uptimes: [URL: (written: Date, uptime: Double)] = [:]
        for marker in ClaudeHookInstaller.markers() {
            let writtenAt = markerUptimes[marker.url].flatMap { $0.written == marker.written ? $0.uptime : nil }
                ?? WallClock.uptime(at: marker.written, now: date, nowUptime: now)
            uptimes[marker.url] = (marker.written, writtenAt)
            let age = WallClock.elapsed(since: marker.written, uptime: writtenAt, now: date, nowUptime: now)
            var app = AIApp.terminal
            var sinceBusy: TimeInterval?
            var quietFor = TimeInterval.infinity
            if let pid = marker.pid {
                // The session's process is gone, or its ID went to a process started since.
                guard let process = table.first(where: { $0.pid == pid }),
                      !ClaudeHooks.processIDReused(processStarted: process.started, markerWritten: marker.written) else {
                    if removesMarkers { ClaudeHookInstaller.removeMarker(marker) }
                    continue
                }
                if kinds[pid] == .claudeApp { app = .claude }
                // Follow the session's process tree even when it isn't a process Wakey recognizes.
                if watch[app], !tracked.contains(pid),
                   let percent = track(pid, threshold: AgentProcess.Kind.terminal.workingThreshold) {
                    measured.apps[app] = max(measured.apps[app] ?? 0, percent)
                }
                if app == .terminal { status.running.insert(.terminal) }
                sinceBusy = lastBusy[pid].map { WallClock.elapsed(since: $0.date, uptime: $0.uptime, now: date, nowUptime: now) }
                // On the uptime clock, so hours asleep don't count as seen quiet. Not measured yet
                // (Wakey just started, or this app isn't watched): not seen quiet at all.
                quietFor = lastBusy[pid].map { now - $0.uptime } ?? watchedSince[pid].map { now - $0 } ?? 0
            }
            if ClaudeHooks.markerCounts(markerAge: age, sinceBusy: sinceBusy) {
                if watch[app] { status.working.insert(app) }
            } else if removesMarkers, ClaudeHooks.markerIsStale(markerAge: age, quietFor: quietFor) {
                ClaudeHookInstaller.removeMarker(marker)
            }
        }

        markerUptimes = uptimes
        tracker.forget(except: tracked)
        lastBusy = lastBusy.filter { tracked.contains($0.key) }
        watchedSince = watchedSince.filter { tracked.contains($0.key) }
        return (status, measured)
    }

    private static func app(for kind: AgentProcess.Kind) -> AIApp {
        switch kind {
        case .antigravity: return .antigravity
        case .terminal: return .terminal
        case .claudeApp: return .claude
        case .codexApp: return .chatGPT
        }
    }

    /// CPU seconds used by a process and everything it started: running descendants,
    /// plus children that already finished (counted in their parent's rusage).
    private func treeCPUSeconds(_ root: pid_t, children: [pid_t: [pid_t]]) -> Double {
        var total = 0.0
        var stack = [root]
        var seen: Set<pid_t> = [root]
        while let pid = stack.popLast() {
            total += cpuSeconds(pid)
            for child in children[pid] ?? [] where seen.insert(child).inserted {
                stack.append(child)
            }
        }
        return total
    }

    private func cpuSeconds(_ pid: pid_t) -> Double {
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
            }
        }
        guard result == 0 else { return 0 }
        let ticks = info.ri_user_time + info.ri_system_time + info.ri_child_user_time + info.ri_child_system_time
        return Double(ticks) * Double(timebase.numer) / Double(timebase.denom) / 1e9
    }

    /// Command-line arguments of one of the user's own processes (others can't be read).
    private static func arguments(of pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return [] }
        return AgentProcess.parseArguments(Array(buffer.prefix(size)))
    }

    /// Every process with its parent, executable path (nil when it can't be read) and start time.
    private static func processes() -> [(pid: pid_t, parent: pid_t, path: String?, started: Date)] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 32)
        size = list.count * stride
        guard sysctl(&mib, 4, &list, &size, nil, 0) == 0 else { return [] }
        var buffer = [CChar](repeating: 0, count: 4096)
        var result: [(pid: pid_t, parent: pid_t, path: String?, started: Date)] = []
        for entry in list.prefix(size / stride) {
            let pid = entry.kp_proc.p_pid
            guard pid > 0 else { continue }
            let path = proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
            let start = entry.kp_proc.p_un.__p_starttime
            let started = Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000)
            result.append((pid, entry.kp_eproc.e_ppid, path, started))
        }
        return result
    }

    private static func bundleIDsHoldingIdleSleep() -> Set<String> {
        var unmanaged: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&unmanaged) == kIOReturnSuccess,
              let byPID = unmanaged?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        let idleTypes: Set<String> = ["PreventUserIdleSystemSleep", "NoIdleSleepAssertion", "PreventSystemSleep"]
        var result = Set<String>()
        for (pid, assertions) in byPID {
            let holdsIdle = assertions.contains { idleTypes.contains(($0[kIOPMAssertionTypeKey] as? String) ?? "") }
            if holdsIdle, let bundleID = NSRunningApplication(processIdentifier: pid.int32Value)?.bundleIdentifier {
                result.insert(bundleID)
            }
        }
        return result
    }
}
