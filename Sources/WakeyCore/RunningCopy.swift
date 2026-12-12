import Foundation

/// Another Wakey of this user is up when this one starts. Normally this one leaves it in charge and
/// opens it again, which shows its Settings. A running copy older than this one is the exception:
/// versions before this check show nothing when opened again, so an update would seem to do nothing.
public enum RunningCopy {
    /// Whether the running copy is older than this one, so the user is offered to replace it.
    /// - Parameters:
    ///   - build: `CFBundleVersion` in the running copy's bundle on disk, if it can be read.
    ///   - ownBuild: this copy's `CFBundleVersion`.
    ///   - executableChanged: when the running copy's executable file last changed (its status change time).
    ///   - launched: when the running copy launched.
    public static func isOlder(build: String?, ownBuild: String?, executableChanged: Date?, launched: Date?) -> Bool {
        if let build, let ownBuild, isLower(build, than: ownBuild) { return true }
        return replacedAfterLaunch(executableChanged: executableChanged, launched: launched)
    }

    /// Whether opening the running copy again started yet another one: the running copy was quitting
    /// and had gone by the time macOS handled the request. The new copy takes over, so this one leaves.
    /// - Parameters:
    ///   - opened: the process macOS reports it opened, if it said.
    ///   - running: the running copy's process.
    ///   - own: this process, which macOS may count as the copy at that path while it starts.
    public static func anotherCopyOpened(opened: Int32?, running: Int32, own: Int32) -> Bool {
        guard let opened else { return false }
        return opened != running && opened != own
    }

    /// An update dragged over the running copy: its bundle on disk is the new one by then, so only the
    /// file tells. A copied file keeps its modification date but gets a new status change time. The
    /// margin leaves room for Gatekeeper, which can still mark a new download's files as it first opens.
    static func replacedAfterLaunch(executableChanged: Date?, launched: Date?) -> Bool {
        guard let executableChanged, let launched else { return false }
        return executableChanged.timeIntervalSince(launched) > 60
    }

    /// Compares build numbers ("10", "1.2.3") part by part. False unless both are build numbers.
    static func isLower(_ build: String, than other: String) -> Bool {
        func parts(_ text: String) -> [Int]? {
            let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
            return parts.contains(nil) ? nil : parts.compactMap { $0 }
        }
        guard let left = parts(build), let right = parts(other) else { return false }
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a < b }
        }
        return false
    }
}
