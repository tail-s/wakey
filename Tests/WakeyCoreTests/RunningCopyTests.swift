import Foundation
import Testing
@testable import WakeyCore

@Suite struct RunningCopyTests {
    let launched = Date(timeIntervalSince1970: 100_000)
    private var installedLongBefore: Date { launched.addingTimeInterval(-86_400) }

    @Test func buildNumbersCompareAsNumbers() {
        #expect(RunningCopy.isLower("3", than: "10"))
        #expect(!RunningCopy.isLower("10", than: "3"))
        #expect(!RunningCopy.isLower("10", than: "10"))
        #expect(RunningCopy.isLower("1.2", than: "1.10"))
        #expect(RunningCopy.isLower("1", than: "1.0.1"))
        #expect(!RunningCopy.isLower("1.0", than: "1"))
        // Not build numbers: never older, so Wakey leaves the running copy in charge as before.
        #expect(!RunningCopy.isLower("", than: "10"))
        #expect(!RunningCopy.isLower("3", than: "dev"))
        #expect(!RunningCopy.isLower("3a", than: "10"))
        #expect(!RunningCopy.isLower("1..2", than: "10"))
    }

    /// 0.1.0 (build 3) runs from /Applications while a newer copy opens from its disk image.
    @Test func aLowerBuildOnDiskIsOlder() {
        #expect(RunningCopy.isOlder(build: "3", ownBuild: "11", executableChanged: installedLongBefore, launched: launched))
        #expect(!RunningCopy.isOlder(build: "11", ownBuild: "11", executableChanged: installedLongBefore, launched: launched))
        #expect(!RunningCopy.isOlder(build: "12", ownBuild: "11", executableChanged: installedLongBefore, launched: launched))
        // A bundle that can't be read, or a copy without a build number.
        #expect(!RunningCopy.isOlder(build: nil, ownBuild: "11", executableChanged: nil, launched: launched))
        #expect(!RunningCopy.isOlder(build: "3", ownBuild: nil, executableChanged: nil, launched: launched))
    }

    /// This copy (pid 30) opened the running one (pid 10) again while that one was quitting.
    @Test func aCopyStartedForTheReopenTakesOver() {
        // The running copy got the request: this one waits for it to go, or leaves.
        #expect(!RunningCopy.anotherCopyOpened(opened: 10, running: 10, own: 30))
        // macOS didn't say, or handed the request to this copy, which then starts as before.
        #expect(!RunningCopy.anotherCopyOpened(opened: nil, running: 10, own: 30))
        #expect(!RunningCopy.anotherCopyOpened(opened: 30, running: 10, own: 30))
        // The running copy had gone, so macOS started a new one: two would run if this one started too.
        #expect(RunningCopy.anotherCopyOpened(opened: 40, running: 10, own: 30))
    }

    /// An update dragged over the running copy: the bundle on disk is already the new one.
    @Test func anExecutableReplacedAfterLaunchIsOlder() {
        let replaced = launched.addingTimeInterval(3600)
        #expect(RunningCopy.isOlder(build: "11", ownBuild: "11", executableChanged: replaced, launched: launched))
        // Gatekeeper may still mark the files while a new download opens for the first time.
        #expect(!RunningCopy.isOlder(build: "11", ownBuild: "11", executableChanged: launched.addingTimeInterval(5), launched: launched))
        // Without both times nothing can be told.
        #expect(!RunningCopy.isOlder(build: "11", ownBuild: "11", executableChanged: replaced, launched: nil))
        #expect(!RunningCopy.isOlder(build: "11", ownBuild: "11", executableChanged: nil, launched: launched))
    }
}
