import Foundation
import Testing
@testable import WakeyCore

@Suite struct AgentProcessTests {
    @Test(arguments: [
        "/opt/homebrew/bin/claude",
        "/Users/me/.local/share/claude/versions/2.1.330",
        "/opt/homebrew/Caskroom/codex/0.98.0/codex-aarch64-apple-darwin",
        "/usr/local/lib/node_modules/@openai/codex/vendor/x86_64-apple-darwin/codex/codex"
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
    }

    @Test func recognizesAgentsRunByApps() {
        let claude = "/Users/me/Library/Application Support/Claude/claude-code/2.1.330/abc/claude.app/Contents/MacOS/claude"
        #expect(AgentProcess.classify(path: claude) == .claudeApp)
        let codex = "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
        #expect(AgentProcess.classify(path: codex) == .codexApp)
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

    @Test func parsesProcessArguments() {
        var buffer = withUnsafeBytes(of: Int32(2)) { Array($0) }
        buffer += Array("/usr/local/bin/node".utf8) + [0, 0, 0]
        buffer += Array("node".utf8) + [0] + Array("cli.js".utf8) + [0]
        buffer += Array("HOME=/Users/me".utf8) + [0]
        #expect(AgentProcess.parseArguments(buffer) == ["node", "cli.js"])
        #expect(AgentProcess.parseArguments([1, 0]) == [])
    }
}
