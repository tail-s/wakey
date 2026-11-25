import Foundation

/// How long "Stay awake between tasks" keeps the Mac awake.
public enum StandbyScope: String, CaseIterable, Identifiable, Sendable {
    /// Until turned off (the 0.1.0 behavior).
    case always
    /// Only while someone is connected over SSH or Screen Sharing.
    case whileConnected
    /// Up to an hour after the last AI task (or after turning it on).
    case upTo1Hour
    /// Up to three hours after the last AI task (or after turning it on).
    case upTo3Hours

    public var id: String { rawValue }

    public var hours: Int? {
        switch self {
        case .upTo1Hour: return 1
        case .upTo3Hours: return 3
        case .always, .whileConnected: return nil
        }
    }
}

public enum Standby {
    /// Whether "Stay awake between tasks" should hold right now.
    /// - Parameter lastActivity: the later of the last AI work and turning standby on.
    public static func isActive(scope: StandbyScope, remoteConnected: Bool, lastActivity: Date?, now: Date) -> Bool {
        switch scope {
        case .always:
            return true
        case .whileConnected:
            return remoteConnected
        case .upTo1Hour, .upTo3Hours:
            guard let lastActivity, let hours = scope.hours else { return false }
            return now.timeIntervalSince(lastActivity) < TimeInterval(hours * 3600)
        }
    }
}

/// Kinds of incoming remote sessions Wakey can see without special permissions.
public enum RemoteKind: String, CaseIterable, Sendable {
    case ssh
    case screenSharing
}

public enum RemoteSessions {
    /// Local ports of incoming sessions: SSH (Remote Login) and Screen Sharing (VNC).
    public static let ports: [Int: RemoteKind] = [22: .ssh, 5900: .screenSharing]

    /// Finds established incoming SSH and Screen Sharing connections in the output
    /// of `netstat -an -p tcp`. Connections from this Mac to itself don't count.
    public static func parse(netstat output: String) -> Set<RemoteKind> {
        var kinds = Set<RemoteKind>()
        for line in output.split(separator: "\n") {
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.count >= 6, fields[0].hasPrefix("tcp"), fields[5] == "ESTABLISHED" else { continue }
            let local = fields[3]
            guard let dot = local.lastIndex(of: "."), let port = Int(local[local.index(after: dot)...]),
                  let kind = ports[port] else { continue }
            let address = local[..<dot]
            if address.hasPrefix("127.") || address == "::1" { continue }
            kinds.insert(kind)
        }
        return kinds
    }
}
