import Foundation

/// What the command line asks for. Arguments with one dash (`-autoEnabled YES`, `-AppleLanguages (ko)`)
/// set preferences for one run and are left to UserDefaults, together with their values.
public enum LaunchCommand: Equatable, Sendable {
    /// No option: the menu bar app.
    case app
    case status
    case snapshot(directory: String)
    case help
    case version
    /// An option Wakey doesn't know, or `--snapshot` without a folder: never start the app for a typo.
    case invalid(String)

    /// - Parameter arguments: without the program's own path.
    public static func parse(_ arguments: [String]) -> LaunchCommand {
        var found: [LaunchCommand] = []
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            index += 1
            switch argument {
            case "--help", "-h", "-help": found.append(.help)
            case "--version", "-version": found.append(.version)
            case "--status": found.append(.status)
            // Typos of the options above, not preferences: Wakey has no such keys.
            case "-status", "-snapshot": return .invalid("unknown option \(argument), did you mean -\(argument)?")
            case "--snapshot":
                guard index < arguments.count, !arguments[index].hasPrefix("-") else {
                    return .invalid("--snapshot needs a folder")
                }
                found.append(.snapshot(directory: arguments[index]))
                index += 1
            default:
                if argument.hasPrefix("--") { return .invalid("unknown option \(argument)") }
            }
        }
        // The informational options win, then the status report (as before `--snapshot` existed).
        for wanted in [LaunchCommand.help, .version, .status] where found.contains(wanted) { return wanted }
        return found.first ?? .app
    }

    public static let usage = """
        Usage: Wakey [--status | --snapshot <folder> | --version | --help]

          (no option)          Start Wakey in the menu bar.
          --status             Print what Wakey detects and decides, then quit. Changes nothing.
          --snapshot <folder>  Draw the menu and the windows to PNG files in <folder>, then quit.
          --version            Print the version and quit.
          --help               Print this help and quit.

        Options with one dash set a preference for this run only, for example -autoEnabled YES.
        """
}
