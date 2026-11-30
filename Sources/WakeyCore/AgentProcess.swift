import Foundation

/// Recognizes AI agent processes from their executable path (and, for Node-based
/// installs, their arguments). Wakey decides whether an agent is working from the
/// CPU its process tree uses, not from the apps' own sleep assertions: the Claude
/// and ChatGPT apps can hold those for days while their agents sit idle.
public enum AgentProcess {
    public enum Kind: Equatable, Sendable {
        case antigravity
        /// `claude` or `codex` started from a terminal.
        case terminal
        /// Claude Code sessions run by the Claude app.
        case claudeApp
        /// Codex run by the ChatGPT (Codex) app.
        case codexApp

        /// Average CPU use of one core, in percent over `ActivityTracker`'s window,
        /// from which the agent counts as working. Idle Claude Code and Codex
        /// processes measured 0–0.9%; working ones 1.5% and up.
        public var workingThreshold: Double {
            self == .antigravity ? 3 : 1
        }
    }

    /// Node-based installs run as `node …/<package>/cli.js`; these package names identify them.
    static let nodePackages = ["@anthropic-ai/claude-code", "@openai/codex"]

    /// True for processes whose arguments are worth reading to classify them.
    public static func needsArguments(path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        return name == "node" && !path.contains(".app/")
    }

    public static func classify(path: String, arguments: [String] = []) -> Kind? {
        let name = (path as NSString).lastPathComponent
        if path.contains("/Antigravity.app/") && name.hasPrefix("language_server") {
            return .antigravity
        }
        // The Claude app keeps its Claude Code builds in ~/Library/Application Support/Claude/claude-code/.
        if path.contains("/Application Support/Claude/claude-code/") && name == "claude" { return .claudeApp }
        // ChatGPT.app/Contents/Resources/codex-cli/…/codex
        if path.contains(".app/Contents/Resources/codex-cli/") && name == "codex" { return .codexApp }
        guard !path.contains(".app/") else { return nil }
        if name == "claude" || name == "codex" { return .terminal }
        // Homebrew's Codex binary is named after the platform, e.g. codex-aarch64-apple-darwin.
        if name.hasPrefix("codex-") && name.hasSuffix("-apple-darwin") { return .terminal }
        // Claude Code's own installer keeps each version as ~/.local/share/claude/versions/<version>.
        if path.contains("/claude/versions/") { return .terminal }
        if name == "node", arguments.contains(where: { argument in nodePackages.contains { argument.contains($0) } }) {
            return .terminal
        }
        return nil
    }

    /// Parses the buffer returned by `sysctl(KERN_PROCARGS2)`: argc, the executable
    /// path, padding, then argc null-terminated arguments (environment follows).
    public static func parseArguments(_ buffer: [UInt8]) -> [String] {
        guard buffer.count > 4 else { return [] }
        let argc = buffer.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        guard argc > 0 else { return [] }
        var index = 4
        // Skip the executable path and the nulls after it.
        while index < buffer.count, buffer[index] != 0 { index += 1 }
        while index < buffer.count, buffer[index] == 0 { index += 1 }
        var arguments: [String] = []
        while index < buffer.count, arguments.count < argc {
            let start = index
            while index < buffer.count, buffer[index] != 0 { index += 1 }
            arguments.append(String(decoding: buffer[start..<index], as: UTF8.self))
            index += 1
        }
        return arguments
    }
}
