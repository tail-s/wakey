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
    /// Highest average CPU use of each app's agents, in percent (for `--status`).
    var activity: [AIApp: Double] = [:]

    var isWorking: Bool { !working.isEmpty }
}

/// Decides whether AI agents are working, from:
/// 1. Claude Code hook markers (exact start and finish), when the user added them,
/// 2. the CPU that each agent process and the commands it runs use, averaged over a minute.
///
/// The apps' own sleep assertions only show up as "holding sleep": the Claude and
/// ChatGPT apps can hold them for days while their agents sit idle.
final class AIDetector {
    static let claudeBundleID = "com.anthropic.claudefordesktop"
    static let chatGPTBundleID = "com.openai.codex"
    static let antigravityBundleID = "com.google.antigravity"

    private var activity = ActivityTracker(window: 60)
    private let timebase: mach_timebase_info_data_t

    init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        timebase = info
    }

    func sample(watch: WatchSettings) -> AIStatus {
        var status = AIStatus()

        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        if running.contains(Self.claudeBundleID) { status.running.insert(.claude) }
        if running.contains(Self.chatGPTBundleID) { status.running.insert(.chatGPT) }
        if running.contains(Self.antigravityBundleID) { status.running.insert(.antigravity) }

        let holders = Self.bundleIDsHoldingIdleSleep()
        if holders.contains(Self.claudeBundleID) { status.holdingSleep.insert(.claude) }
        if holders.contains(Self.chatGPTBundleID) { status.holdingSleep.insert(.chatGPT) }
        if watch.claude, ClaudeHookInstaller.hasActiveSession() {
            status.working.insert(.claude)
        }

        let now = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9
        let table = Self.processes()
        var children: [pid_t: [pid_t]] = [:]
        for process in table { children[process.parent, default: []].append(process.pid) }
        var tracked = Set<Int32>()
        for process in table {
            let arguments = AgentProcess.needsArguments(path: process.path) ? Self.arguments(of: process.pid) : []
            guard let kind = AgentProcess.classify(path: process.path, arguments: arguments) else { continue }
            let app = Self.app(for: kind)
            if kind == .terminal { status.running.insert(.terminal) }
            guard watch[app] else { continue }
            activity.record(process.pid, time: now, cpu: treeCPUSeconds(process.pid, children: children))
            tracked.insert(process.pid)
            guard let percent = activity.averagePercent(process.pid) else { continue }
            status.activity[app] = max(status.activity[app] ?? 0, percent)
            if percent >= kind.workingThreshold { status.working.insert(app) }
        }
        activity.forget(except: tracked)
        return status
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

    /// Every process with its parent and executable path.
    private static func processes() -> [(pid: pid_t, parent: pid_t, path: String, name: String)] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 32)
        size = list.count * stride
        guard sysctl(&mib, 4, &list, &size, nil, 0) == 0 else { return [] }
        var buffer = [CChar](repeating: 0, count: 4096)
        var result: [(pid: pid_t, parent: pid_t, path: String, name: String)] = []
        for entry in list.prefix(size / stride) {
            let pid = entry.kp_proc.p_pid
            guard pid > 0, proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { continue }
            let path = String(cString: buffer)
            result.append((pid, entry.kp_eproc.e_ppid, path, (path as NSString).lastPathComponent))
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
