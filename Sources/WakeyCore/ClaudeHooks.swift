import Foundation

/// Adds and removes Wakey's Claude Code hooks in a parsed `~/.claude/settings.json`.
///
/// The hooks run a small script that writes one marker file per working
/// session (on `UserPromptSubmit`) and deletes it when Claude finishes
/// (`Stop`) or the session ends (`SessionEnd`). Stop doesn't run when the user
/// interrupts, on API errors or while a permission prompt waits, so a marker
/// only counts for a while (see `markerCounts`).
public enum ClaudeHooks {
    /// Every command Wakey adds contains this, so it can find its own hooks again.
    public static let scriptName = "wakey-claude-hook.sh"

    /// Wakey's folder inside the home folder. The app writes the script there, and the script writes its markers there.
    public static let supportFolder = "Library/Application Support/Wakey"

    /// The script as the hooks Wakey adds name it. Claude Code runs hook commands in a shell, which expands
    /// `$HOME`, so settings synced to a Mac with another user name run that Mac's copy of the script.
    public static let homeScriptPath = "$HOME/\(supportFolder)/\(scriptName)"

    public static let events: [(event: String, action: String)] = [
        ("UserPromptSubmit", "start"),
        ("Stop", "stop"),
        ("SessionEnd", "stop")
    ]

    public static func command(scriptPath: String, action: String) -> String {
        "\"\(scriptPath)\" \(action)"
    }

    /// Whether every event runs the script at one of `scriptPaths`: on this Mac, `homeScriptPath` and the
    /// absolute path that Wakey 0.2.0 and earlier wrote. Hooks synced from a Mac with another user name
    /// name a script that doesn't exist here, so they don't count; adding the hooks replaces them.
    public static func isInstalled(in settings: [String: Any], scriptPaths: [String]) -> Bool {
        guard let hooks = settings["hooks"] as? [String: Any] else { return false }
        return events.allSatisfy { entry in
            guard let groups = hooks[entry.event] as? [[String: Any]] else { return false }
            return groups.contains { group in
                commands(in: group).contains { command in scriptPaths.contains { command.contains($0) } }
            }
        }
    }

    /// True when any hook runs Wakey's script, even when some of its events are missing.
    public static func containsAnyHook(in settings: [String: Any]) -> Bool {
        guard let hooks = settings["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { value in
            (value as? [[String: Any]] ?? []).contains { group in
                commands(in: group).contains { $0.contains(scriptName) }
            }
        }
    }

    /// False when `installing(into:scriptPath:)` would drop some of the user's settings: it replaces
    /// a "hooks" value that isn't an object, and an event of Wakey's that isn't a list of objects.
    public static func canInstall(into settings: [String: Any]) -> Bool {
        guard let value = settings["hooks"] else { return true }
        guard let hooks = value as? [String: Any] else { return false }
        return events.allSatisfy { hooks[$0.event] == nil || hooks[$0.event] is [[String: Any]] }
    }

    public static func installing(into settings: [String: Any], scriptPath: String) -> [String: Any] {
        var result = removing(from: settings)
        var hooks = result["hooks"] as? [String: Any] ?? [:]
        for entry in events {
            var groups = hooks[entry.event] as? [[String: Any]] ?? []
            groups.append([
                "hooks": [["type": "command", "command": command(scriptPath: scriptPath, action: entry.action)]]
            ])
            hooks[entry.event] = groups
        }
        result["hooks"] = hooks
        return result
    }

    /// Removes only Wakey's hooks and leaves everything else as it was.
    public static func removing(from settings: [String: Any]) -> [String: Any] {
        var result = settings
        guard var hooks = settings["hooks"] as? [String: Any] else { return result }
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            var kept: [[String: Any]] = []
            for var group in groups {
                guard let entries = group["hooks"] as? [[String: Any]] else {
                    kept.append(group)
                    continue
                }
                let others = entries.filter { !(($0["command"] as? String) ?? "").contains(scriptName) }
                if others.isEmpty { continue }
                group["hooks"] = others
                kept.append(group)
            }
            hooks[event] = kept.isEmpty ? nil : kept
        }
        result["hooks"] = hooks.isEmpty ? nil : hooks
        return result
    }

    private static func commands(in group: [String: Any]) -> [String] {
        (group["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String }
    }

    /// The script the hooks run. It only writes and deletes marker files.
    /// A marker holds the process ID of the Claude Code process that ran the hook,
    /// so Wakey can drop the marker as soon as that process is gone.
    public static let script = """
    #!/bin/sh
    # Wakey: marks a Claude Code session as working (start) or finished (stop).
    # It reads the hook input only to find the session id.
    dir="$HOME/Library/Application Support/Wakey/claude-sessions"
    mkdir -p "$dir"
    id=$(sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\\([^"]*\\)".*/\\1/p' | head -n 1 | tr -cd 'A-Za-z0-9._-')
    [ -n "$id" ] || id="unknown"
    case "$1" in
      start)
        # Walk up from the hook's shell to the Claude Code process.
        # npm's older Claude Code runs in a node that its shebang started, shown as plain "node".
        agent=""
        pid=$PPID
        while [ -n "$pid" ] && [ "$pid" -gt 1 ] 2>/dev/null; do
          case "$(ps -o comm= -p "$pid" 2>/dev/null)" in
            *claude*|node|*/node) agent=$pid; break ;;
          esac
          pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
        done
        echo "$agent" > "$dir/$id" ;;
      stop) rm -f "$dir/$id" ;;
    esac
    exit 0

    """

    /// How long a marker counts as working without a new prompt and without its
    /// process tree working. Claude Code's foreground commands time out after at
    /// most 10 minutes, so a turn that stays quiet longer is almost always waiting
    /// for the user (an interrupt, a permission prompt, an API error).
    public static let quietLimit: TimeInterval = 15 * 60

    /// Whether a session marker means Claude Code is working.
    /// - Parameters:
    ///   - markerAge: seconds since the hook last wrote the marker (the last prompt).
    ///   - sinceBusy: seconds since the marker's process tree last worked, or nil when
    ///     Wakey hasn't seen it work (or the marker names no process).
    public static func markerCounts(markerAge: TimeInterval, sinceBusy: TimeInterval?) -> Bool {
        min(markerAge, sinceBusy ?? .infinity) < quietLimit
    }

    /// Clean-up only: a marker this old that no longer counts lost its Stop hook.
    public static let staleAfter: TimeInterval = 6 * 60 * 60

    /// Whether a marker that no longer counts can be deleted. A long turn can still be busy hours
    /// after its prompt, and right after Wakey starts it hasn't measured the session yet, so the
    /// marker must also have been seen quiet for `quietLimit`.
    /// - Parameter quietFor: how long Wakey has watched the marker's process tree stay quiet
    ///   (`.infinity` when the marker names no process).
    public static func markerIsStale(markerAge: TimeInterval, quietFor: TimeInterval) -> Bool {
        markerAge > staleAfter && quietFor >= quietLimit
    }

    /// True when the process a marker names started after the marker was written:
    /// the session's process is gone and macOS gave its ID to another one.
    /// Clocks and file times are coarse, so a couple of seconds are allowed.
    public static func processIDReused(processStarted: Date, markerWritten: Date) -> Bool {
        processStarted.timeIntervalSince(markerWritten) > 2
    }

    /// The Claude Code process ID a marker file holds, if the hook found one.
    /// Markers from Wakey 0.1.0 hold a timestamp instead, which is never a valid
    /// process ID on macOS (those stay below 100000).
    public static func agentPID(inMarker contents: String) -> Int32? {
        guard let pid = Int32(contents.trimmingCharacters(in: .whitespacesAndNewlines)),
              pid > 1, pid < 100_000 else { return nil }
        return pid
    }
}
