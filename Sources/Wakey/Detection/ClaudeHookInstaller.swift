import Foundation
import WakeyCore

/// Writes Wakey's hook script, adds or removes the hooks in `~/.claude/settings.json`
/// (only when the user asks in Settings) and reads the session markers the script writes.
enum ClaudeHookInstaller {
    /// A working session, as the hook script marked it at the last prompt.
    struct Marker {
        /// The Claude Code process that ran the hook, when the script found it.
        var pid: Int32?
        /// When the hook last wrote the marker.
        var written: Date
        var url: URL
    }

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    static var supportDirectory: URL { home.appendingPathComponent(ClaudeHooks.supportFolder) }
    static var scriptURL: URL { supportDirectory.appendingPathComponent(ClaudeHooks.scriptName) }
    /// The paths that run this Mac's script: the `$HOME` form Wakey writes, and the absolute one from 0.2.0 and earlier.
    static var scriptPaths: [String] { [ClaudeHooks.homeScriptPath, scriptURL.path] }
    static var sessionsDirectory: URL { supportDirectory.appendingPathComponent("claude-sessions") }
    static var settings: ClaudeSettingsFile {
        ClaudeSettingsFile(
            url: home.appendingPathComponent(".claude/settings.json"),
            backupURL: home.appendingPathComponent(".claude/settings.json.wakey-backup")
        )
    }

    /// True only for hooks that run this Mac's script, so hooks synced from a Mac with another user name show as not added.
    static func isInstalled() -> Bool {
        settings.isInstalled(scriptPaths: scriptPaths)
    }

    /// Claude Code has been used on this Mac, so offering its signals makes sense.
    static var claudeCodeFound: Bool {
        FileManager.default.fileExists(atPath: home.appendingPathComponent(".claude").path)
    }

    /// - Throws: `ClaudeSettingsError` when the settings file can't be parsed or its hooks can't take
    ///   Wakey's without losing some (it is left as it was).
    static func install() throws {
        try writeScript()
        try settings.install(scriptPath: ClaudeHooks.homeScriptPath)
    }

    static func remove() throws {
        try settings.remove()
        try? FileManager.default.removeItem(at: sessionsDirectory)
    }

    /// Rewrites the hook script when an earlier version of Wakey installed an older one, and writes it
    /// again when hooks that run this Mac's script are in the settings but the script is gone (Wakey's folder
    /// was deleted, or the settings came from another Mac), so they don't fail at every prompt while Settings
    /// shows them added. Hooks naming another user's home don't count as added (`isInstalled()`).
    /// Only touches Wakey's own script, never `~/.claude/settings.json`.
    static func updateScriptIfInstalled() {
        if FileManager.default.fileExists(atPath: scriptURL.path) {
            guard (try? String(contentsOf: scriptURL, encoding: .utf8)) != ClaudeHooks.script else { return }
        } else {
            guard isInstalled() else { return }
        }
        try? writeScript()
    }

    private static func writeScript() throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        try ClaudeHooks.script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
    }

    /// Every session marker. Whether one means work is for `AIDetector` to decide.
    static func markers() -> [Marker] {
        // The script never writes hidden names; Finder's .DS_Store would count as a session without a process.
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: sessionsDirectory, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles
        ) else { return [] }
        return files.map { file in
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            let contents = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            return Marker(pid: ClaudeHooks.agentPID(inMarker: contents), written: modified, url: file)
        }
    }

    static func removeMarker(_ marker: Marker) {
        try? FileManager.default.removeItem(at: marker.url)
    }
}
