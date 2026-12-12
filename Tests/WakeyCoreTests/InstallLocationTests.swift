import Testing
@testable import WakeyCore

@Suite struct InstallLocationTests {
    let home = "/Users/someone"

    @Test func applicationsFolders() {
        #expect(InstallLocation(bundlePath: "/Applications/Wakey.app", home: home) == .applications)
        #expect(InstallLocation(bundlePath: "/Applications/Utilities/Wakey.app", home: home) == .applications)
        #expect(InstallLocation(bundlePath: "/Users/someone/Applications/Wakey.app", home: home) == .userApplications)
        #expect(InstallLocation(bundlePath: "/Users/someone/Applications/Wakey.app", home: home + "/") == .userApplications)
    }

    @Test func elsewhere() {
        for path in [
            "/Volumes/Wakey/Wakey.app",
            "/private/var/folders/xy/T/AppTranslocation/1234/d/Wakey.app",
            "/Users/someone/Downloads/Wakey.app",
            "/Users/other/Applications/Wakey.app",
            "/ApplicationsOld/Wakey.app",
            "/Users/someone/Projects/Wakey/build/Wakey.app"
        ] {
            #expect(InstallLocation(bundlePath: path, home: home) == .elsewhere, "\(path)")
            #expect(!InstallLocation(bundlePath: path, home: home).isApplicationsFolder)
        }
    }
}
