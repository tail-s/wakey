import Foundation

/// Command names of agents Wakey doesn't know, as the user types them into one
/// text field in Settings › Detection (see `AgentProcess.customName`).
public enum CustomAgents {
    public static let limit = 20

    /// Shells and the processes that start them. Everything the user runs is in their process
    /// trees, so as agents they would keep the Mac awake for good.
    static let ignored: Set<String> = [
        "sh", "bash", "zsh", "fish", "dash", "ksh", "csh", "tcsh",
        "login", "launchd", "sshd", "sshd-session", "tmux", "screen"
    ]

    /// The names in `text`: runs of ASCII letters, digits, `.`, `_` and `-` with at least
    /// one letter or digit. Anything else separates names. Repeats and `ignored` names are
    /// dropped, and only the first `limit` names count.
    public static func names(in text: String) -> [String] {
        var names: [String] = []
        let runs = text.split { !isAllowed($0) }.map(String.init)
        for name in runs where name.contains(where: { $0.isLetter || $0.isNumber })
            && !ignored.contains(name) && !names.contains(name) {
            names.append(name)
            if names.count == limit { break }
        }
        return names
    }

    /// The text to save and show: the names, separated by commas.
    public static func normalized(_ text: String) -> String {
        names(in: text).joined(separator: ", ")
    }

    private static func isAllowed(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber || "._-".contains(character))
    }
}
