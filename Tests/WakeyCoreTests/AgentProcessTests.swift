import Foundation
import Testing
@testable import WakeyCore

@Suite struct AgentProcessTests {
    @Test(arguments: [
        "/opt/homebrew/bin/claude",
        "/Users/me/.local/share/claude/versions/2.1.330",
        "/opt/homebrew/Caskroom/codex/0.98.0/codex-aarch64-apple-darwin",
        "/usr/local/lib/node_modules/@openai/codex/vendor/x86_64-apple-darwin/codex/codex",
        // npm's Claude Code hard-links its native binary under this name.
        "/Users/me/.nvm/versions/node/v24.15.0/lib/node_modules/@anthropic-ai/claude-code/bin/claude.exe"
    ])
    func recognizesTerminalAgents(path: String) {
        #expect(AgentProcess.classify(path: path) == .terminal)
    }

    @Test func recognizesNodeInstalls() {
        let node = "/Users/me/.nvm/versions/node/v22.4.0/bin/node"
        #expect(AgentProcess.needsArguments(path: node))
        let claude = ["node", "/Users/me/.nvm/versions/node/v22.4.0/lib/node_modules/@anthropic-ai/claude-code/cli.js"]
        #expect(AgentProcess.classify(path: node, arguments: claude) == .terminal)
        #expect(AgentProcess.classify(path: node, arguments: ["node", "server.js"]) == nil)
        // Started through npm's link: the kernel records the link, not the package.
        let linked = ["node", "/Users/me/.nvm/versions/node/v24.15.0/bin/claude"]
        #expect(AgentProcess.classify(path: node, arguments: linked) == .terminal)
        let withOptions = ["node", "--no-warnings", "/usr/local/bin/codex"]
        #expect(AgentProcess.classify(path: node, arguments: withOptions) == .terminal)
        // Only the script counts, not a later argument.
        #expect(AgentProcess.classify(path: node, arguments: ["node", "server.js", "claude"]) == nil)
    }

    @Test func recognizesAgentsRunByApps() {
        let claude = "/Users/me/Library/Application Support/Claude/claude-code/2.1.330/abc/claude.app/Contents/MacOS/claude"
        #expect(AgentProcess.classify(path: claude) == .claudeApp)
        // Since December 2026 the Claude app runs it from a folder with another name.
        let moved = "/Users/me/Library/Application Support/Claude/claude-code-fixed/a/claude.app/Contents/MacOS/claude"
        #expect(AgentProcess.classify(path: moved) == .claudeApp)
        let codex = "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
        #expect(AgentProcess.classify(path: codex) == .codexApp)
        #expect(AgentProcess.classify(path: "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex") == .codexApp)
        // The folder may be renamed, as the Claude app's was.
        #expect(AgentProcess.classify(path: "/Applications/ChatGPT.app/Contents/Resources/codex/bin/codex") == .codexApp)
        // The app's bundle ID is com.openai.codex, so it may be named Codex.app.
        #expect(AgentProcess.classify(path: "/Applications/Codex.app/Contents/Resources/codex-cli/bin/codex") == .codexApp)
        // A codex that another app bundles is not the ChatGPT app working.
        #expect(AgentProcess.classify(path: "/Applications/Foo.app/Contents/Resources/bin/codex") == nil)
        // Other parts of the apps aren't agents.
        #expect(AgentProcess.classify(path: "/Applications/Claude.app/Contents/MacOS/Claude") == nil)
        #expect(AgentProcess.classify(path: "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex-code-mode-host") == nil)
        #expect(!AgentProcess.needsArguments(path: "/Applications/Cursor.app/Contents/Resources/node"))
    }

    @Test func recognizesAntigravity() {
        let path = "/Applications/Antigravity.app/Contents/Resources/bin/language_server_macos_arm"
        #expect(AgentProcess.classify(path: path) == .antigravity)
    }

    @Test func ignoresOtherProcesses() {
        #expect(AgentProcess.classify(path: "/usr/bin/codesign") == nil)
        #expect(AgentProcess.classify(path: "/Users/me/bin/codex-notes") == nil)
        #expect(AgentProcess.classify(path: "/opt/homebrew/bin/node") == nil)
    }

    @Test func recognizesCustomAgentsByName() {
        // Not built in: its idle CPU hasn't been measured.
        #expect(AgentProcess.classify(path: "/Users/me/.local/bin/agy") == nil)
        #expect(AgentProcess.classify(path: "/Users/me/.local/bin/agy", custom: ["agy"]) == .terminal)
        #expect(AgentProcess.classify(path: "/opt/homebrew/lib/node_modules/opencode-ai/bin/opencode.exe", custom: ["opencode"]) == .terminal)
        #expect(AgentProcess.customName(path: "/opt/homebrew/bin/opencode.exe", arguments: [], custom: ["opencode"]) == "opencode")
        // Case sensitive, and never inside an app bundle: Gemini.app is a chat app.
        #expect(AgentProcess.classify(path: "/usr/local/bin/Aider", custom: ["aider"]) == nil)
        #expect(AgentProcess.classify(path: "/Applications/Gemini.app/Contents/MacOS/Gemini", custom: ["gemini"]) == nil)
        #expect(AgentProcess.classify(path: "/Applications/Gemini.app/Contents/MacOS/Gemini", custom: ["Gemini"]) == nil)
    }

    @Test func recognizesCustomAgentsRunByInterpreters() {
        let node = "/opt/homebrew/bin/node"
        #expect(AgentProcess.classify(path: node, arguments: ["node", "/opt/homebrew/bin/gemini"], custom: ["gemini"]) == .terminal)
        #expect(AgentProcess.customName(path: node, arguments: ["node", "/opt/x/bundle/gemini.js"], custom: ["gemini"]) == "gemini")
        // An interpreter's own name doesn't make every script an agent.
        #expect(AgentProcess.classify(path: node, arguments: ["node", "server.js"], custom: ["node"]) == nil)

        // Homebrew's Python runs from inside a Python.app.
        let python = "/opt/homebrew/Cellar/python@3.14/3.14.5/Frameworks/Python.framework/Versions/3.14/Resources/Python.app/Contents/MacOS/Python"
        #expect(AgentProcess.needsArguments(path: python, custom: ["aider"]))
        #expect(!AgentProcess.needsArguments(path: python))
        #expect(AgentProcess.classify(path: python, arguments: ["Python", "/opt/homebrew/bin/aider"], custom: ["aider"]) == .terminal)
        let python3 = "/usr/local/bin/python3.12"
        #expect(AgentProcess.classify(path: python3, arguments: ["python3.12", "-u", "-m", "aider"], custom: ["aider"]) == .terminal)
        #expect(AgentProcess.classify(path: python3, arguments: ["python3.12", "/Users/me/tools/aider.py"], custom: ["aider"]) == .terminal)
        #expect(AgentProcess.classify(path: python3, arguments: ["python3.12", "manage.py"], custom: ["aider"]) == nil)
        #expect(AgentProcess.classify(path: "/Users/me/.bun/bin/bun", arguments: ["bun", "/Users/me/.bun/bin/amp"], custom: ["amp"]) == .terminal)

        // Arguments are only read for interpreters while there are names to look for.
        #expect(!AgentProcess.needsArguments(path: python3))
        #expect(AgentProcess.needsArguments(path: python3, custom: ["aider"]))
        #expect(!AgentProcess.needsArguments(path: "/Applications/Cursor.app/Contents/Resources/node", custom: ["aider"]))
        #expect(!AgentProcess.needsArguments(path: "/Users/me/.local/bin/agy", custom: ["agy"]))
    }

    @Test func findsTheScriptPastSubcommandsAndOptionValues() {
        let deno = "/Users/me/.deno/bin/deno"
        let denoRun = ["deno", "run", "-A", "/Users/me/tools/agent.ts"]
        #expect(AgentProcess.classify(path: deno, arguments: denoRun, custom: ["agent"]) == .terminal)
        // `run` is the subcommand, not a script.
        #expect(AgentProcess.classify(path: deno, arguments: denoRun, custom: ["run"]) == nil)
        // deno's -r (reload) has no value.
        #expect(AgentProcess.customName(path: deno, arguments: ["deno", "run", "-r", "/x/agent.ts"], custom: ["agent"]) == "agent")
        let bun = "/Users/me/.bun/bin/bun"
        #expect(AgentProcess.classify(path: bun, arguments: ["bun", "run", "/Users/me/tools/agent.ts"], custom: ["agent"]) == .terminal)
        // Only deno and bun have the subcommand: node would run a file named run.
        #expect(AgentProcess.customName(path: "/opt/homebrew/bin/node", arguments: ["node", "run"], custom: ["run"]) == "run")

        let python = "/usr/local/bin/python3"
        let warnings = ["python3", "-W", "ignore", "/Users/me/.local/bin/aider"]
        #expect(AgentProcess.classify(path: python, arguments: warnings, custom: ["aider"]) == .terminal)
        #expect(AgentProcess.classify(path: python, arguments: warnings, custom: ["ignore"]) == nil)
        let node = "/opt/homebrew/bin/node"
        #expect(AgentProcess.classify(path: node, arguments: ["node", "--require", "/x/setup.js", "/usr/local/bin/claude"]) == .terminal)
    }

    @Test func parsesProcessArguments() {
        var buffer = withUnsafeBytes(of: Int32(2)) { Array($0) }
        buffer += Array("/usr/local/bin/node".utf8) + [0, 0, 0]
        buffer += Array("node".utf8) + [0] + Array("cli.js".utf8) + [0]
        buffer += Array("HOME=/Users/me".utf8) + [0]
        #expect(AgentProcess.parseArguments(buffer) == ["node", "cli.js"])
        #expect(AgentProcess.parseArguments([1, 0]) == [])
    }
}
