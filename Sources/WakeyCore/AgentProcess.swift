import Foundation

/// Recognizes AI agent processes from their executable path (and, for agents that an
/// interpreter such as Node runs, their arguments). Wakey decides whether an agent is
/// working from the CPU its process tree uses, not from the apps' own sleep assertions:
/// the Claude and ChatGPT apps can hold those for days while their agents sit idle.
public enum AgentProcess {
    public enum Kind: Equatable, Sendable {
        case antigravity
        /// `claude` or `codex` started from a terminal, or a command the user added.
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
    /// - Parameter custom: command names the user added (Settings › Detection).
    public static func needsArguments(path: String, custom: Set<String> = []) -> Bool {
        let name = (path as NSString).lastPathComponent
        if name == "node" && !path.contains(".app/") { return true }
        return !custom.isEmpty && isInterpreter(path: path)
    }

    /// - Parameter custom: command names the user added (Settings › Detection); they count as terminal agents.
    public static func classify(path: String, arguments: [String] = [], custom: Set<String> = []) -> Kind? {
        let name = (path as NSString).lastPathComponent
        if path.contains("/Antigravity.app/") && name.hasPrefix("language_server") {
            return .antigravity
        }
        // The Claude app keeps its Claude Code builds in ~/Library/Application Support/Claude/, in a
        // folder it has already renamed once (claude-code/<version>/, then claude-code-fixed/a/).
        if path.contains("/Application Support/Claude/") && name == "claude" { return .claudeApp }
        // ChatGPT.app/Contents/Resources/codex-cli/…/codex, in whatever folder the app moves it to.
        // Only OpenAI's app: another app that bundles a codex is not the ChatGPT app working.
        if name == "codex", ["/ChatGPT.app/Contents/Resources/", "/Codex.app/Contents/Resources/"].contains(where: path.contains) {
            return .codexApp
        }
        if customName(path: path, arguments: arguments, custom: custom) != nil { return .terminal }
        guard !path.contains(".app/") else { return nil }
        // npm's Claude Code links its native binary as bin/claude.exe.
        if name == "claude" || name == "claude.exe" || name == "codex" { return .terminal }
        // Homebrew's Codex binary is named after the platform, e.g. codex-aarch64-apple-darwin.
        if name.hasPrefix("codex-") && name.hasSuffix("-apple-darwin") { return .terminal }
        // Claude Code's own installer keeps each version as ~/.local/share/claude/versions/<version>.
        if path.contains("/claude/versions/") { return .terminal }
        if name == "node" {
            if arguments.contains(where: { argument in nodePackages.contains { argument.contains($0) } }) {
                return .terminal
            }
            // Started through npm's link, `node <prefix>/bin/claude`.
            if let script = script(interpreter: path, arguments: arguments),
               ["claude", "codex"].contains((script as NSString).lastPathComponent) {
                return .terminal
            }
        }
        return nil
    }

    /// The name from `custom` that a process runs as, if any: its executable name (without `.exe`),
    /// or the script or module an interpreter runs. Case sensitive, and never inside an app bundle,
    /// where an app's main executable could share a command's name (Gemini.app's `Gemini`).
    public static func customName(path: String, arguments: [String], custom: Set<String>) -> String? {
        guard !custom.isEmpty else { return nil }
        if isInterpreter(path: path) {
            guard let script = script(interpreter: path, arguments: arguments) else { return nil }
            var name = (script as NSString).lastPathComponent
            for suffix in [".js", ".mjs", ".cjs", ".ts", ".mts", ".cts", ".py"] where name.hasSuffix(suffix) {
                name.removeLast(suffix.count)
                break
            }
            return custom.contains(name) ? name : nil
        }
        guard !path.contains(".app/") else { return nil }
        var name = (path as NSString).lastPathComponent
        if name.hasSuffix(".exe") { name.removeLast(4) }
        return custom.contains(name) ? name : nil
    }

    /// Interpreters that run agents as scripts. Homebrew's and Xcode's Python runs from inside a Python.app.
    static func isInterpreter(path: String) -> Bool {
        if path.hasSuffix("/Python.app/Contents/MacOS/Python") { return true }
        guard !path.contains(".app/") else { return false }
        let name = (path as NSString).lastPathComponent.lowercased()
        return ["node", "bun", "deno"].contains(name) || name.hasPrefix("python")
    }

    /// The script an interpreter runs (its first argument that is neither an option nor an option's
    /// value), or the module after `-m`.
    static func script(interpreter path: String, arguments: [String]) -> String? {
        let interpreter = (path as NSString).lastPathComponent.lowercased()
        var rest = arguments.dropFirst()
        var skippedRun = false
        while let argument = rest.popFirst() {
            if argument == "-m" { return rest.first }
            if argument.hasPrefix("-") {
                if takesValue(argument, interpreter: interpreter) { _ = rest.popFirst() }
                continue
            }
            // deno runs scripts through a subcommand, and bun can: `deno run -A agent.ts`.
            if argument == "run", !skippedRun, ["deno", "bun"].contains(interpreter) {
                skippedRun = true
                continue
            }
            return argument
        }
        return nil
    }

    /// Options of node and Python whose value is the next argument (`python3 -W ignore aider`).
    private static func takesValue(_ option: String, interpreter: String) -> Bool {
        if interpreter == "node" { return ["-r", "--require", "--import", "--loader"].contains(option) }
        return interpreter.hasPrefix("python") && ["-W", "-X"].contains(option)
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
