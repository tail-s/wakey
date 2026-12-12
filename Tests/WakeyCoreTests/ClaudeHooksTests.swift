import Foundation
import Testing
@testable import WakeyCore

@Suite struct ClaudeHooksTests {
    let script = "/Users/me/Library/Application Support/Wakey/wakey-claude-hook.sh"

    @Test func installsIntoEmptySettings() {
        let result = ClaudeHooks.installing(into: ["skipWorkflowUsageWarning": true], scriptPath: script)
        #expect(ClaudeHooks.isInstalled(in: result, scriptPaths: [script]))
        #expect(result["skipWorkflowUsageWarning"] as? Bool == true)
        let stop = (result["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]]
        let command = (stop?.first?["hooks"] as? [[String: Any]])?.first?["command"] as? String
        #expect(command == "\"\(script)\" stop")
    }

    @Test func keepsOtherHooksAndDoesNotDuplicate() {
        let existing: [String: Any] = [
            "hooks": [
                "Stop": [["hooks": [["type": "command", "command": "afplay /System/Library/Sounds/Glass.aiff"]]]],
                "PreToolUse": [["matcher": "Bash", "hooks": [["type": "command", "command": "echo hi"]]]]
            ]
        ]
        let once = ClaudeHooks.installing(into: existing, scriptPath: script)
        let twice = ClaudeHooks.installing(into: once, scriptPath: script)
        let hooks = twice["hooks"] as? [String: Any]
        #expect((hooks?["Stop"] as? [[String: Any]])?.count == 2)
        #expect((hooks?["PreToolUse"] as? [[String: Any]])?.count == 1)
        #expect((hooks?["UserPromptSubmit"] as? [[String: Any]])?.count == 1)
    }

    @Test func removingRestoresOriginal() {
        let original: [String: Any] = [
            "model": "opus",
            "hooks": ["Stop": [["hooks": [["type": "command", "command": "echo done"]]]]]
        ]
        let installed = ClaudeHooks.installing(into: original, scriptPath: script)
        let removed = ClaudeHooks.removing(from: installed)
        #expect(!ClaudeHooks.isInstalled(in: removed, scriptPaths: [script]))
        #expect(NSDictionary(dictionary: removed).isEqual(to: original))
    }

    @Test func removingFromSettingsWithoutHooksLeavesNoHooksKey() {
        let installed = ClaudeHooks.installing(into: [:], scriptPath: script)
        let removed = ClaudeHooks.removing(from: installed)
        #expect(removed["hooks"] == nil)
    }

    @Test func readsAgentPIDFromMarkers() {
        #expect(ClaudeHooks.agentPID(inMarker: "4821\n") == 4821)
        #expect(ClaudeHooks.agentPID(inMarker: "\n") == nil)
        // Wakey 0.1.0 wrote a timestamp; that must not be taken for a process ID.
        #expect(ClaudeHooks.agentPID(inMarker: "1762358400\n") == nil)
        #expect(ClaudeHooks.agentPID(inMarker: "1") == nil)
    }

    @Test func scriptRecordsTheAgentProcess() {
        #expect(ClaudeHooks.script.contains("ps -o comm="))
        #expect(ClaudeHooks.script.contains("echo \"$agent\""))
        // A node started through a shebang shows up without a path.
        #expect(ClaudeHooks.script.contains("*claude*|node|*/node)"))
    }

    @Test func markerCountsWhileTheSessionIsFreshOrBusy() {
        // Just prompted.
        #expect(ClaudeHooks.markerCounts(markerAge: 60, sinceBusy: nil))
        // Prompted an hour ago, but the session worked two minutes ago.
        #expect(ClaudeHooks.markerCounts(markerAge: 3600, sinceBusy: 120))
        // Interrupted, waiting for permission or stopped by an API error: quiet since.
        #expect(!ClaudeHooks.markerCounts(markerAge: 3600, sinceBusy: 16 * 60))
        #expect(!ClaudeHooks.markerCounts(markerAge: 15 * 60, sinceBusy: nil))
        #expect(ClaudeHooks.markerCounts(markerAge: 15 * 60 - 1, sinceBusy: nil))
    }
    @Test func deletesAMarkerOnlyOnceItsSessionWasSeenQuiet() {
        let old = ClaudeHooks.staleAfter + 60
        // Wakey just started and hasn't measured the session: a long turn may still be running.
        #expect(!ClaudeHooks.markerIsStale(markerAge: old, quietFor: 0))
        #expect(!ClaudeHooks.markerIsStale(markerAge: old, quietFor: 5))
        #expect(ClaudeHooks.markerIsStale(markerAge: old, quietFor: ClaudeHooks.quietLimit))
        // No process to watch.
        #expect(ClaudeHooks.markerIsStale(markerAge: old, quietFor: .infinity))
        #expect(!ClaudeHooks.markerIsStale(markerAge: 3600, quietFor: .infinity))
    }

    @Test func findsAnyOfWakeysHooks() {
        let installed = ClaudeHooks.installing(into: [:], scriptPath: script)
        #expect(ClaudeHooks.containsAnyHook(in: installed))
        // The user deleted some of them by hand.
        var partial = installed
        partial["hooks"] = (installed["hooks"] as? [String: Any])?.filter { $0.key == "Stop" }
        #expect(!ClaudeHooks.isInstalled(in: partial, scriptPaths: [script]))
        #expect(ClaudeHooks.containsAnyHook(in: partial))
        #expect(!ClaudeHooks.containsAnyHook(in: ["hooks": ["Stop": [["hooks": [["type": "command", "command": "echo done"]]]]]]))
        #expect(!ClaudeHooks.containsAnyHook(in: ["hooks": []]))
    }

    @Test func newHooksRunTheScriptFromTheHomeFolder() {
        #expect(ClaudeHooks.homeScriptPath == "$HOME/Library/Application Support/Wakey/wakey-claude-hook.sh")
        #expect(ClaudeHooks.command(scriptPath: ClaudeHooks.homeScriptPath, action: "start")
            == #""$HOME/Library/Application Support/Wakey/wakey-claude-hook.sh" start"#)
    }

    /// The settings came through dotfiles from alice's Mac, where Wakey 0.2.0 wrote her home into the
    /// hooks, to bob's Mac, where they run a script that doesn't exist.
    @Test func hooksThatNameAnotherUsersHomeDoNotCount() {
        let alice = "/Users/alice/Library/Application Support/Wakey/wakey-claude-hook.sh"
        let onAlicesMac = [ClaudeHooks.homeScriptPath, alice]
        let onBobsMac = [ClaudeHooks.homeScriptPath, "/Users/bob/Library/Application Support/Wakey/wakey-claude-hook.sh"]
        let fromAlice = ClaudeHooks.installing(into: [:], scriptPath: alice)
        #expect(ClaudeHooks.isInstalled(in: fromAlice, scriptPaths: onAlicesMac))
        #expect(!ClaudeHooks.isInstalled(in: fromAlice, scriptPaths: onBobsMac))
        #expect(!ClaudeHooks.isInstalled(in: fromAlice, scriptPaths: [ClaudeHooks.homeScriptPath, "/Users/al/Library/Application Support/Wakey/wakey-claude-hook.sh"]))
        // They are still Wakey's, so adding the hooks on bob's Mac replaces them, and the result works on both Macs.
        #expect(ClaudeHooks.containsAnyHook(in: fromAlice))
        let added = ClaudeHooks.installing(into: fromAlice, scriptPath: ClaudeHooks.homeScriptPath)
        #expect(ClaudeHooks.isInstalled(in: added, scriptPaths: onBobsMac))
        #expect(ClaudeHooks.isInstalled(in: added, scriptPaths: onAlicesMac))
        let commands = ((added["hooks"] as? [String: Any]) ?? [:]).values
            .flatMap { ($0 as? [[String: Any]]) ?? [] }
            .flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }
            .compactMap { $0["command"] as? String }
        #expect(commands.count == ClaudeHooks.events.count)
        #expect(!commands.contains { $0.contains("/Users/alice") })
    }

    @Test func installsOnlyWhereNoneOfTheUsersHooksWouldBeDropped() {
        let sayDone: [String: Any] = ["hooks": [["type": "command", "command": "say done"]]]
        #expect(ClaudeHooks.canInstall(into: [:]))
        #expect(ClaudeHooks.canInstall(into: ["hooks": [String: Any]()]))
        #expect(ClaudeHooks.canInstall(into: ["hooks": ["Stop": [sayDone], "Stop2": "anything"]]))
        #expect(ClaudeHooks.canInstall(into: ClaudeHooks.installing(into: [:], scriptPath: script)))
        // installing(into:) would replace these with Wakey's hooks alone.
        #expect(!ClaudeHooks.canInstall(into: ["hooks": "off"]))
        #expect(!ClaudeHooks.canInstall(into: ["hooks": [sayDone]]))
        #expect(!ClaudeHooks.canInstall(into: ["hooks": ["Stop": sayDone]]))
        #expect(!ClaudeHooks.canInstall(into: ["hooks": ["UserPromptSubmit": [sayDone, "say done"]]]))
    }

    @Test func noticesAReusedProcessID() {
        let written = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(!ClaudeHooks.processIDReused(processStarted: written.addingTimeInterval(-600), markerWritten: written))
        // File and process times aren't exact.
        #expect(!ClaudeHooks.processIDReused(processStarted: written.addingTimeInterval(1.5), markerWritten: written))
        #expect(ClaudeHooks.processIDReused(processStarted: written.addingTimeInterval(30), markerWritten: written))
    }
}

/// Runs the hook script with /bin/sh the way Claude Code does, with a temporary folder as HOME
/// (never the real one). The marker's process ID is checked by `startWritesTheAgentsProcessID`,
/// which gives the walk a `node` to find; elsewhere it depends on what runs the tests.
@Suite final class ClaudeHookScriptTests {
    let home: URL
    let scriptURL: URL
    let sessions: URL

    init() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("wakey-hook-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        scriptURL = home.appendingPathComponent(ClaudeHooks.scriptName)
        try Data(ClaudeHooks.script.utf8).write(to: scriptURL)
        sessions = home.appendingPathComponent("Library/Application Support/Wakey/claude-sessions")
    }

    deinit {
        try? FileManager.default.removeItem(at: home)
    }

    /// Runs `sh` with the hook input on stdin (from a file, so a script that stops early can't break a pipe).
    private func sh(_ arguments: [String], input: String = "") throws -> Int32 {
        let inputURL = home.appendingPathComponent("input-\(UUID().uuidString).json")
        try Data(input.utf8).write(to: inputURL)
        defer { try? FileManager.default.removeItem(at: inputURL) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = arguments
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        process.standardInput = try FileHandle(forReadingFrom: inputURL)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    private func hook(_ action: String, sessionID: String?) throws -> Int32 {
        let input = sessionID.map { #"{"session_id": "\#($0)", "hook_event_name": "Stop"}"# } ?? #"{"cwd": "/tmp"}"#
        return try sh([scriptURL.path, action], input: input)
    }

    private func markers() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: sessions.path).sorted()
    }

    @Test func isValidShell() throws {
        #expect(try sh(["-n", scriptURL.path]) == 0)
    }

    @Test func startWritesTheSessionsMarkerAndStopRemovesIt() throws {
        #expect(try hook("start", sessionID: "abc-123") == 0)
        #expect(try markers() == ["abc-123"])
        #expect(try hook("stop", sessionID: "abc-123") == 0)
        #expect(try markers() == [])
    }

    /// The marker names the Claude Code process, so Wakey can drop it when that process exits.
    /// A shell started through a link named `node` stands in for npm's Claude Code. (A copy of
    /// /bin/bash would be killed by code signing.) It is the hook's nearest match, so the walk
    /// stops there whatever runs the tests.
    @Test func startWritesTheAgentsProcessID() throws {
        let node = home.appendingPathComponent("node")
        try FileManager.default.createSymbolicLink(at: node, withDestinationURL: URL(fileURLWithPath: "/bin/bash"))
        let inputURL = home.appendingPathComponent("input.json")
        try Data(#"{"session_id": "abc-123"}"#.utf8).write(to: inputURL)
        let process = Process()
        process.executableURL = node
        // `; true` keeps bash from replacing itself with sh, which would leave no `node` to find.
        process.arguments = ["-c", "/bin/sh '\(scriptURL.path)' start < '\(inputURL.path)'; true"]
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        let marker = try String(contentsOf: sessions.appendingPathComponent("abc-123"), encoding: .utf8)
        #expect(marker.trimmingCharacters(in: .whitespacesAndNewlines) == String(process.processIdentifier))
        #expect(ClaudeHooks.agentPID(inMarker: marker) == process.processIdentifier)
    }

    /// The id is only used as a file name: a path in it can't reach outside the sessions folder.
    @Test func anIDWithAPathStaysInsideTheFolder() throws {
        #expect(try hook("start", sessionID: "../evil/x") == 0)
        #expect(try markers() == ["..evilx"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: sessions.deletingLastPathComponent().path) == ["claude-sessions"])
        #expect(try hook("stop", sessionID: "../evil/x") == 0)
        #expect(try markers() == [])
    }

    /// Claude Code runs a hook's command in a shell, which finds the script through $HOME on any Mac.
    @Test func theHookCommandFindsTheScriptThroughHome() throws {
        let installed = home.appendingPathComponent(ClaudeHooks.supportFolder).appendingPathComponent(ClaudeHooks.scriptName)
        try FileManager.default.createDirectory(at: installed.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(ClaudeHooks.script.utf8).write(to: installed)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: installed.path)
        let input = #"{"session_id": "abc-123"}"#
        #expect(try sh(["-c", ClaudeHooks.command(scriptPath: ClaudeHooks.homeScriptPath, action: "start")], input: input) == 0)
        #expect(try markers() == ["abc-123"])
        #expect(try sh(["-c", ClaudeHooks.command(scriptPath: ClaudeHooks.homeScriptPath, action: "stop")], input: input) == 0)
        #expect(try markers() == [])
    }

    @Test func inputWithoutASessionIDStillMarksTheSession() throws {
        #expect(try hook("start", sessionID: nil) == 0)
        #expect(try markers() == ["unknown"])
        #expect(try hook("stop", sessionID: nil) == 0)
        #expect(try markers() == [])
    }
}
