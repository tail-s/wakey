import Foundation
import Testing
@testable import WakeyCore

@Suite struct RemoteStandbyTests {
    let netstat = """
    Active Internet connections (including servers)
    Proto Recv-Q Send-Q  Local Address          Foreign Address        (state)
    tcp4       0      0  192.168.0.12.22        192.168.0.31.53122     ESTABLISHED
    tcp4       0      0  127.0.0.1.3742         127.0.0.1.59786        ESTABLISHED
    tcp4       0      0  192.168.0.12.61000     140.82.112.4.22        ESTABLISHED
    tcp46      0      0  *.22                   *.*                    LISTEN
    tcp6       0      0  fd7a:115c::5.5900      fd7a:115c::9.50211     ESTABLISHED
    tcp4       0      0  127.0.0.1.22           127.0.0.1.50000        ESTABLISHED
    tcp4       0      0  100.64.0.2.5900        100.64.0.7.50100       CLOSE_WAIT
    """

    @Test func findsIncomingSessionsOnly() {
        #expect(RemoteSessions.parse(netstat: netstat) == [.ssh, .screenSharing])
    }

    @Test func ignoresOutgoingLoopbackAndClosedConnections() {
        let lines = netstat.split(separator: "\n").filter { !$0.contains("192.168.0.31") && !$0.contains("fd7a:115c::9") }
        #expect(RemoteSessions.parse(netstat: lines.joined(separator: "\n")).isEmpty)
    }

    @Test func remoteSessionsAreWatchedOnlyWhenTheyCanMatter() {
        #expect(Standby.watchesRemoteSessions(standbyOn: true, scope: .whileConnected, autoEnabled: true))
        #expect(!Standby.watchesRemoteSessions(standbyOn: false, scope: .whileConnected, autoEnabled: true))
        #expect(!Standby.watchesRemoteSessions(standbyOn: true, scope: .always, autoEnabled: true))
        #expect(!Standby.watchesRemoteSessions(standbyOn: true, scope: .upTo1Hour, autoEnabled: true))
        #expect(!Standby.watchesRemoteSessions(standbyOn: true, scope: .whileConnected, autoEnabled: false))
    }

    /// Why the battery pause doesn't stop the probe: a remote session it leaves without a hold is news.
    @Test func aRemoteSessionPausedOnBatteryIsAnnounced() {
        var input = EngineInput()
        input.remoteStandby = true
        let onPower = input
        let holding = Engine.decide(input)
        input.onBattery = true
        input.batteryPercent = 80
        let paused = Engine.decide(input)
        #expect(paused.reason == .pausedOnBattery)
        #expect(SleepNotice.between(holding, paused, previousInput: onPower, input: input) == .onBattery)
        // Without the session, the same unplugging is not a pause of anything.
        input.remoteStandby = false
        #expect(SleepNotice.between(holding, Engine.decide(input), previousInput: onPower, input: input) == nil)
    }

    @Test func standbyScopes() {
        let now = Date(timeIntervalSince1970: 100_000)
        let twoHoursAgo = now.addingTimeInterval(-2 * 3600)
        #expect(Standby.isActive(scope: .always, remoteConnected: false, lastActivity: nil, now: now))
        #expect(Standby.isActive(scope: .whileConnected, remoteConnected: true, lastActivity: nil, now: now))
        #expect(!Standby.isActive(scope: .whileConnected, remoteConnected: false, lastActivity: now, now: now))
        #expect(!Standby.isActive(scope: .upTo1Hour, remoteConnected: false, lastActivity: twoHoursAgo, now: now))
        #expect(Standby.isActive(scope: .upTo3Hours, remoteConnected: false, lastActivity: twoHoursAgo, now: now))
        #expect(!Standby.isActive(scope: .upTo3Hours, remoteConnected: true, lastActivity: nil, now: now))
    }
}
