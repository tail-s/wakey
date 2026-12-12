import Foundation

/// Why Wakey left `~/.claude/settings.json` as it was.
public enum ClaudeSettingsError: Error, Equatable {
    /// The file couldn't be parsed.
    case invalidJSON
    /// Its "hooks" aren't in the shape Claude Code uses, so adding Wakey's would drop some of them.
    case unexpectedHooks
}

/// Adds and removes Wakey's hooks in Claude Code's settings file on disk.
///
/// Many people keep the file in a dotfiles repository and link to it, so a
/// symlink is written through and stays a link. Writes keep the file's permissions.
public struct ClaudeSettingsFile {
    public let url: URL
    public let backupURL: URL

    public init(url: URL, backupURL: URL) {
        self.url = url
        self.backupURL = backupURL
    }

    /// The file to read and write: the one a symlink points to, or the link's own
    /// path when it points nowhere (writing then replaces the link).
    public var resolvedURL: URL {
        let resolved = url.resolvingSymlinksInPath()
        return FileManager.default.fileExists(atPath: resolved.path) ? resolved : url
    }

    /// The parsed settings; empty when there is no file yet.
    public func read() throws -> [String: Any] {
        try parse(contents() ?? Data())
    }

    /// See `ClaudeHooks.isInstalled(in:scriptPaths:)`.
    public func isInstalled(scriptPaths: [String]) -> Bool {
        (try? read()).map { ClaudeHooks.isInstalled(in: $0, scriptPaths: scriptPaths) } ?? false
    }

    /// Adds the hooks. While the file holds none of them (or there is no backup yet), its bytes
    /// are copied to `backupURL` first, so the backup is the state just before Wakey changed it.
    public func install(scriptPath: String) throws {
        let data = try contents()
        let settings = try parse(data ?? Data())
        guard ClaudeHooks.canInstall(into: settings) else { throw ClaudeSettingsError.unexpectedHooks }
        // Some of Wakey's hooks left (one removed by hand): the backup from before them is still the one to keep.
        // Hooks that came with a synced file from another Mac have no backup here, so the file as it is gets one.
        if !ClaudeHooks.containsAnyHook(in: settings) || !FileManager.default.fileExists(atPath: backupURL.path) {
            if let data, !data.isEmpty {
                try writeBackup(data)
            } else {
                // There was nothing to keep, so a backup from an earlier install would restore old settings.
                try? FileManager.default.removeItem(at: backupURL)
            }
        }
        try write(ClaudeHooks.installing(into: settings, scriptPath: scriptPath))
    }

    public func remove() throws {
        guard let data = try contents() else { return }
        let settings = try parse(data)
        // Without Wakey's hooks there is nothing to take out, and the file keeps its bytes.
        guard ClaudeHooks.containsAnyHook(in: settings) else { return }
        try write(ClaudeHooks.removing(from: settings))
    }

    /// The file's bytes, or nil when it doesn't exist. Other read errors are thrown,
    /// so a file Wakey can't read is never taken for an empty one and overwritten.
    private func contents() throws -> Data? {
        let target = resolvedURL
        guard FileManager.default.fileExists(atPath: target.path) else { return nil }
        return try Data(contentsOf: target)
    }

    private func parse(_ data: Data) throws -> [String: Any] {
        guard !data.isEmpty else { return [:] }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClaudeSettingsError.invalidJSON
        }
        return object
    }

    private func write(_ settings: [String: Any]) throws {
        let fileManager = FileManager.default
        let target = resolvedURL
        try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        // The settings can hold API keys, so a new file (or one replacing a link that points nowhere) is the owner's only.
        var permissions: NSNumber = 0o600
        if fileManager.fileExists(atPath: target.path),
           let existing = (try? fileManager.attributesOfItem(atPath: target.path))?[.posixPermissions] as? NSNumber {
            permissions = existing
        }
        // Sorted keys, so the order doesn't change from one write to the next.
        let data = try JSONSerialization.data(
            withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try data.write(to: target, options: .atomic)
        try fileManager.setAttributes([.posixPermissions: permissions], ofItemAtPath: target.path)
    }

    /// Writes the backup to a new file that is the owner's only from its first byte (the settings
    /// can hold API keys), then moves it into place. A link left at `backupURL` is replaced, not followed.
    private func writeBackup(_ data: Data) throws {
        let temporary = backupURL.deletingLastPathComponent()
            .appendingPathComponent(".\(backupURL.lastPathComponent)-\(UUID().uuidString)")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        do {
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            try handle.write(contentsOf: data)
            try handle.close()
            guard rename(temporary.path, backupURL.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }
}
