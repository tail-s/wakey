import Testing
@testable import WakeyCore

@Suite struct LaunchCommandTests {
    @Test func noOptionStartsTheApp() {
        #expect(LaunchCommand.parse([]) == .app)
    }

    @Test func knownOptions() {
        #expect(LaunchCommand.parse(["--help"]) == .help)
        #expect(LaunchCommand.parse(["--version"]) == .version)
        #expect(LaunchCommand.parse(["--status"]) == .status)
        #expect(LaunchCommand.parse(["--snapshot", "/tmp/s"]) == .snapshot(directory: "/tmp/s"))
    }

    @Test func singleDashPreferencesAndTheirValuesPassThrough() {
        #expect(LaunchCommand.parse(["-autoEnabled", "YES"]) == .app)
        #expect(LaunchCommand.parse(["-AppleLanguages", "(ko)", "-psn_0_12345"]) == .app)
        #expect(LaunchCommand.parse(["--snapshot", "/tmp/s", "-autoEnabled", "YES"]) == .snapshot(directory: "/tmp/s"))
        #expect(LaunchCommand.parse(["-autoEnabled", "NO", "--status"]) == .status)
    }

    @Test func unknownOptionsAndAMissingFolderNeverStartTheApp() {
        #expect(LaunchCommand.parse(["--stauts"]) == .invalid("unknown option --stauts"))
        #expect(LaunchCommand.parse(["--"]) == .invalid("unknown option --"))
        #expect(LaunchCommand.parse(["--snapshot"]) == .invalid("--snapshot needs a folder"))
        #expect(LaunchCommand.parse(["--snapshot", "-autoEnabled", "YES"]) == .invalid("--snapshot needs a folder"))
        #expect(LaunchCommand.parse(["--status", "--verbose"]) == .invalid("unknown option --verbose"))
    }

    /// `Wakey -h` or `Wakey -status` is a typo, never a reason to start the menu bar app.
    @Test func singleDashLookAlikesOfTheOptionsNeverStartTheApp() {
        #expect(LaunchCommand.parse(["-h"]) == .help)
        #expect(LaunchCommand.parse(["-help"]) == .help)
        #expect(LaunchCommand.parse(["-version"]) == .version)
        #expect(LaunchCommand.parse(["-status"]) == .invalid("unknown option -status, did you mean --status?"))
        #expect(LaunchCommand.parse(["-snapshot", "/tmp/s"]) == .invalid("unknown option -snapshot, did you mean --snapshot?"))
        #expect(LaunchCommand.parse(["-autoEnabled", "YES", "-h"]) == .help)
    }

    @Test func helpAndVersionComeFirst() {
        #expect(LaunchCommand.parse(["--status", "--help"]) == .help)
        #expect(LaunchCommand.parse(["--snapshot", "/tmp/s", "--version"]) == .version)
        #expect(LaunchCommand.parse(["--snapshot", "/tmp/s", "--status"]) == .status)
    }
}
