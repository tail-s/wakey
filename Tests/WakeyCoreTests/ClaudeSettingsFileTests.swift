import Foundation
import Testing
@testable import WakeyCore

/// Runs `ClaudeSettingsFile` against real files in a temporary folder.
@Suite final class ClaudeSettingsFileTests {
    let folder: URL
    let file: ClaudeSettingsFile
    let script = "/Users/me/Library/Application Support/Wakey/wakey-claude-hook.sh"
    let original = #"{"model": "opus", "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "echo done"}]}]}}"#

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("wakey-settings-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        file = ClaudeSettingsFile(
            url: folder.appendingPathComponent(".claude/settings.json"),
            backupURL: folder.appendingPathComponent(".claude/settings.json.wakey-backup")
        )
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func permissions(_ url: URL) throws -> Int {
        try (FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? -1
    }

    private func json(_ url: URL) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] ?? [:]
    }

    /// Links `.claude/settings.json` to a file in a dotfiles folder, as many people keep it, and returns that file.
    private func linkToDotfiles() throws -> URL {
        let dotfiles = folder.appendingPathComponent("dotfiles")
        try FileManager.default.createDirectory(at: dotfiles, withIntermediateDirectories: true)
        let target = dotfiles.appendingPathComponent("settings.json")
        try Data(original.utf8).write(to: target)
        try FileManager.default.createSymbolicLink(atPath: file.url.path, withDestinationPath: "../dotfiles/settings.json")
        return target
    }

    @Test func writesThroughASymlinkAndKeepsIt() throws {
        let target = try linkToDotfiles()

        try file.install(scriptPath: script)

        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.url.path) == "../dotfiles/settings.json")
        #expect(ClaudeHooks.isInstalled(in: try json(target), scriptPaths: [script]))
        #expect(file.isInstalled(scriptPaths: [script]))
        // The backup holds the bytes, not another link to the file Wakey just changed.
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: file.backupURL.path)) == nil)
        #expect(try String(contentsOf: file.backupURL, encoding: .utf8) == original)
    }

    /// The mode is the linked file's, not the link's own (0755): a dotfiles file that holds API keys stays private.
    @Test(arguments: [0o600, 0o644])
    func keepsTheLinkedFilesPermissions(mode: Int) throws {
        let target = try linkToDotfiles()
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: target.path)
        try file.install(scriptPath: script)
        #expect(try permissions(target) == mode)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.url.path) == "../dotfiles/settings.json")
        try file.remove()
        #expect(try permissions(target) == mode)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.url.path) == "../dotfiles/settings.json")
    }

    @Test func linkToNothingIsReplacedByAFile() throws {
        try FileManager.default.createSymbolicLink(atPath: file.url.path, withDestinationPath: "../dotfiles/missing.json")
        try file.install(scriptPath: script)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: file.url.path)) == nil)
        #expect(ClaudeHooks.isInstalled(in: try json(file.url), scriptPaths: [script]))
        #expect(try permissions(file.url) == 0o600)
    }

    @Test(arguments: [0o644, 0o600])
    func keepsPermissions(mode: Int) throws {
        try Data(original.utf8).write(to: file.url)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.url.path)
        try file.install(scriptPath: script)
        #expect(try permissions(file.url) == mode)
        try file.remove()
        #expect(try permissions(file.url) == mode)
    }

    @Test func newFileIsTheOwnersOnly() throws {
        try file.install(scriptPath: script)
        #expect(try permissions(file.url) == 0o600)
        // Nothing to back up.
        #expect(!FileManager.default.fileExists(atPath: file.backupURL.path))
    }

    @Test func createsAMissingFolder() throws {
        let elsewhere = ClaudeSettingsFile(
            url: folder.appendingPathComponent("new/.claude/settings.json"),
            backupURL: folder.appendingPathComponent("new/.claude/settings.json.wakey-backup")
        )
        try elsewhere.install(scriptPath: script)
        #expect(elsewhere.isInstalled(scriptPaths: [script]))
        #expect(try permissions(elsewhere.url) == 0o600)
        #expect(!FileManager.default.fileExists(atPath: elsewhere.backupURL.path))
    }

    @Test func emptyFileGetsTheHooksAndKeepsItsMode() throws {
        try Data().write(to: file.url)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.url.path)
        try file.install(scriptPath: script)
        #expect(file.isInstalled(scriptPaths: [script]))
        #expect(try permissions(file.url) == 0o644)
        #expect(!FileManager.default.fileExists(atPath: file.backupURL.path))
    }

    @Test(arguments: [false, true])
    func oldBackupDoesNotOutliveAnInstallWithNothingToKeep(emptyFile: Bool) throws {
        try Data(#"{"model": "haiku"}"#.utf8).write(to: file.backupURL)
        if emptyFile { try Data().write(to: file.url) }
        try file.install(scriptPath: script)
        #expect(file.isInstalled(scriptPaths: [script]))
        #expect(!FileManager.default.fileExists(atPath: file.backupURL.path))
    }

    @Test func backupIsTakenBeforeEachChangeFromWithoutHooks() throws {
        try Data(original.utf8).write(to: file.url)
        try file.install(scriptPath: script)
        #expect(try permissions(file.backupURL) == 0o600)
        // Installing again over Wakey's own hooks keeps the backup from before them.
        try file.install(scriptPath: script)
        #expect(try String(contentsOf: file.backupURL, encoding: .utf8) == original)

        try file.remove()
        let edited = #"{"model": "sonnet"}"#
        try Data(edited.utf8).write(to: file.url)
        try file.install(scriptPath: script)
        #expect(try String(contentsOf: file.backupURL, encoding: .utf8) == edited)
    }

    @Test func backupReplacesALinkInsteadOfWritingThroughIt() throws {
        let elsewhere = folder.appendingPathComponent("elsewhere.json")
        try Data("keep".utf8).write(to: elsewhere)
        try FileManager.default.createSymbolicLink(atPath: file.backupURL.path, withDestinationPath: elsewhere.path)
        try Data(original.utf8).write(to: file.url)
        try file.install(scriptPath: script)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: file.backupURL.path)) == nil)
        #expect(try String(contentsOf: file.backupURL, encoding: .utf8) == original)
        #expect(try String(contentsOf: elsewhere, encoding: .utf8) == "keep")
        #expect(try permissions(file.backupURL) == 0o600)
    }

    @Test func leavesInvalidJSONUntouched() throws {
        let broken = #"{"model": "opus""#
        try Data(broken.utf8).write(to: file.url)
        #expect(throws: ClaudeSettingsError.invalidJSON) { try file.install(scriptPath: script) }
        #expect(throws: ClaudeSettingsError.invalidJSON) { try file.remove() }
        #expect(try String(contentsOf: file.url, encoding: .utf8) == broken)
        #expect(!FileManager.default.fileExists(atPath: file.backupURL.path))
        #expect(!file.isInstalled(scriptPaths: [script]))
    }

    @Test(arguments: ["[]", "null", #""opus""#, "42"])
    func leavesJSONThatIsNotAnObjectUntouched(text: String) throws {
        try Data(text.utf8).write(to: file.url)
        #expect(throws: ClaudeSettingsError.invalidJSON) { try file.install(scriptPath: script) }
        #expect(throws: ClaudeSettingsError.invalidJSON) { try file.remove() }
        #expect(try String(contentsOf: file.url, encoding: .utf8) == text)
        #expect(!FileManager.default.fileExists(atPath: file.backupURL.path))
    }

    @Test func removeLeavesAFileWithoutWakeysHooksAsItWas() throws {
        // Rewriting would sort the keys, change the spacing and write 0.1 as 0.10000000000000001.
        let text = #"{"model": "opus", "temperature": 0.1, "hooks": {"Stop": [], "PreToolUse": [{"hooks": [{"type": "command", "command": "echo hi"}]}]}}"#
        try Data(text.utf8).write(to: file.url)
        try file.remove()
        #expect(try String(contentsOf: file.url, encoding: .utf8) == text)
    }

    @Test func backupFromBeforeWakeySurvivesAnInstallOverSomeOfItsHooks() throws {
        try Data(original.utf8).write(to: file.url)
        try file.install(scriptPath: script)
        // The user takes out one of Wakey's events by hand; Settings offers Add again.
        var settings = try json(file.url)
        var hooks = try #require(settings["hooks"] as? [String: Any])
        hooks["UserPromptSubmit"] = nil
        settings["hooks"] = hooks
        try JSONSerialization.data(withJSONObject: settings).write(to: file.url)
        #expect(!file.isInstalled(scriptPaths: [script]))

        try file.install(scriptPath: script)
        #expect(file.isInstalled(scriptPaths: [script]))
        #expect(try String(contentsOf: file.backupURL, encoding: .utf8) == original)
    }

    /// The file came through dotfiles from alice's Mac, where Wakey 0.2.0 wrote her home into the hooks.
    /// On this Mac they run nothing, so they show as not added, and adding them makes them work on both Macs.
    @Test func hooksFromAnotherUsersMacAreReplacedAndTheFileBackedUp() throws {
        let alice = "/Users/alice/Library/Application Support/Wakey/wakey-claude-hook.sh"
        let here = [ClaudeHooks.homeScriptPath, script]
        try Data(original.utf8).write(to: file.url)
        try file.install(scriptPath: alice)
        // The backup stayed on alice's Mac.
        try FileManager.default.removeItem(at: file.backupURL)
        let synced = try Data(contentsOf: file.url)
        #expect(!file.isInstalled(scriptPaths: here))

        try file.install(scriptPath: ClaudeHooks.homeScriptPath)
        #expect(file.isInstalled(scriptPaths: here))
        #expect(file.isInstalled(scriptPaths: [ClaudeHooks.homeScriptPath, alice]))
        #expect(!(try String(contentsOf: file.url, encoding: .utf8)).contains("/Users/alice"))
        #expect(try Data(contentsOf: file.backupURL) == synced)

        try file.remove()
        #expect(NSDictionary(dictionary: try json(file.url)).isEqual(to: try JSONSerialization.jsonObject(with: Data(original.utf8)) as? [String: Any] ?? [:]))
    }

    @Test(arguments: [
        #"{"hooks": "off"}"#,
        #"{"hooks": ["say done"]}"#,
        #"{"hooks": {"Stop": {"hooks": [{"type": "command", "command": "say done"}]}}}"#,
        #"{"hooks": {"SessionEnd": ["say done"]}}"#
    ])
    func leavesHooksItCannotAddToUntouched(text: String) throws {
        try Data(text.utf8).write(to: file.url)
        #expect(throws: ClaudeSettingsError.unexpectedHooks) { try file.install(scriptPath: script) }
        #expect(try String(contentsOf: file.url, encoding: .utf8) == text)
        #expect(!FileManager.default.fileExists(atPath: file.backupURL.path))
        // Nothing of Wakey's in there, so removing leaves the bytes as they are.
        try file.remove()
        #expect(try String(contentsOf: file.url, encoding: .utf8) == text)
    }

    @Test func removeCreatesNothingWhenThereIsNoFile() throws {
        try file.remove()
        #expect(!FileManager.default.fileExists(atPath: file.url.path))

        let elsewhere = ClaudeSettingsFile(
            url: folder.appendingPathComponent("new/.claude/settings.json"),
            backupURL: folder.appendingPathComponent("new/.claude/settings.json.wakey-backup")
        )
        try elsewhere.remove()
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("new").path))
    }

    @Test func removeLeavesALinkToNothing() throws {
        try FileManager.default.createSymbolicLink(atPath: file.url.path, withDestinationPath: "../dotfiles/missing.json")
        try file.remove()
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.url.path) == "../dotfiles/missing.json")
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("dotfiles").path))
    }

    @Test func removeWritesThroughASymlinkAndKeepsIt() throws {
        let target = try linkToDotfiles()

        try file.install(scriptPath: script)
        try file.remove()

        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.url.path) == "../dotfiles/settings.json")
        let settings = try json(target)
        #expect(!ClaudeHooks.containsAnyHook(in: settings))
        let stop = (settings["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]]
        let commands = (stop ?? []).flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }.compactMap { $0["command"] as? String }
        #expect(commands == ["echo done"])
        #expect(settings["model"] as? String == "opus")
    }

    @Test func installThenRemoveKeepsEverythingElse() throws {
        try Data(original.utf8).write(to: file.url)
        try file.install(scriptPath: script)
        try file.remove()
        let settings = try json(file.url)
        #expect(!ClaudeHooks.isInstalled(in: settings, scriptPaths: [script]))
        #expect(NSDictionary(dictionary: settings).isEqual(to: try json(file.backupURL)))
    }
}
