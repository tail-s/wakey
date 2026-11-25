import Foundation
import WakeyCore

/// Looks for incoming SSH and Screen Sharing sessions. `netstat` lists every TCP
/// connection without admin rights and takes a few milliseconds.
enum RemoteProbe {
    static func read() -> Set<RemoteKind> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/netstat")
        process.arguments = ["-an", "-p", "tcp"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return []
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return RemoteSessions.parse(netstat: String(decoding: data, as: UTF8.self))
    }
}
