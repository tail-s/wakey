import Foundation

/// Where the running copy of Wakey sits. Launch at login and the lid mode helper are registered for
/// this copy, so a copy on a disk image or in Downloads can stop working later.
public enum InstallLocation: String, Sendable {
    /// /Applications, or a folder inside it.
    case applications
    /// ~/Applications, or a folder inside it.
    case userApplications
    case elsewhere

    public init(bundlePath: String, home: String) {
        let home = home.hasSuffix("/") ? String(home.dropLast()) : home
        if bundlePath.hasPrefix("/Applications/") {
            self = .applications
        } else if !home.isEmpty, bundlePath.hasPrefix(home + "/Applications/") {
            self = .userApplications
        } else {
            self = .elsewhere
        }
    }

    public var isApplicationsFolder: Bool { self != .elsewhere }
}
