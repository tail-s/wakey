import Foundation
import WakeyCore

/// Looks for incoming SSH and Screen Sharing sessions. `netstat` lists every TCP
/// connection without admin rights and takes a few milliseconds.
/// Reading the output to its end is the wait: `waitUntilExit` would add about 65 ms on the main thread.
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
        return RemoteSessions.parse(netstat: String(decoding: data, as: UTF8.self))
    }
}
