import Testing
@testable import WakeyCore

@Suite struct CustomAgentsTests {
    @Test func splitsOnCommasSpacesAndAnythingElse() {
        #expect(CustomAgents.names(in: "aider, opencode agy") == ["aider", "opencode", "agy"])
        #expect(CustomAgents.names(in: " aider;opencode、agy\n") == ["aider", "opencode", "agy"])
        #expect(CustomAgents.names(in: "my-agent_2.1") == ["my-agent_2.1"])
        #expect(CustomAgents.names(in: "") == [])
    }

    @Test func dropsRepeatsAndNamesWithoutLettersOrDigits() {
        #expect(CustomAgents.names(in: "aider, aider, . , --, ..") == ["aider"])
        // Case sensitive, like the process names they match.
        #expect(CustomAgents.names(in: "Aider aider") == ["Aider", "aider"])
    }

    @Test func ignoresShellsAndSessionProcesses() {
        // Their process trees hold everything the user runs.
        #expect(CustomAgents.names(in: "zsh, aider, launchd bash tmux sshd-session") == ["aider"])
        #expect(CustomAgents.normalized("sh, opencode") == "opencode")
    }

    @Test func keepsAtMostTwentyNames() {
        let text = (1...30).map { "agent\($0)" }.joined(separator: ",")
        let names = CustomAgents.names(in: text)
        #expect(names.count == CustomAgents.limit)
        #expect(names.last == "agent20")
    }

    @Test func normalizesForSaving() {
        #expect(CustomAgents.normalized("aider,opencode  agy,") == "aider, opencode, agy")
    }
}
