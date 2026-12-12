import AppKit
import Security
import ServiceManagement
import WakeyCore

/// Installs the privileged helper and asks it to turn lid mode on and off.
///
/// A failed request (an error, a refusal, or no answer within 5 seconds) is never followed straight
/// by the next one: `failing` keeps the engine from asking (see `AppModel.refresh`) until a backoff
/// that grows with every failure in a row has passed (`LidRetry`).
@MainActor
final class LidController: ObservableObject {
    @Published private(set) var status: HelperStatus = .unavailable
    /// The helper confirmed lid mode on for Wakey.
    @Published private(set) var isOn = false
    /// The last request failed or got no answer. Nothing is sent until the backoff ends, except the
    /// off when Wakey quits or uninstalls the helper.
    @Published private(set) var failing = false
    @Published private(set) var lastError: String?
    /// The last error's domain and code, for diagnostics: `lastError` is in the Mac's language and
    /// doesn't say which error it was. Nil for the helper's own messages, which are in English.
    private(set) var lastErrorCode: String?
    /// Uninstall turns lid mode off and then unregisters the helper; nothing may turn it on meanwhile.
    private(set) var uninstalling = false

    private let service = SMAppService.daemon(plistName: wakeyHelperPlistName)
    private var connection: NSXPCConnection?
    /// Counts connections, so the handlers of one that was closed or replaced can tell it isn't current.
    private var connectionNumber = 0
    /// The request waiting for its answer. Answers to older requests are ignored.
    private var pending: (on: Bool, id: Int)?
    private var lastRequestID = 0
    /// Failures in a row, for the backoff, and what the last one asked for. Published for `lastRequestFailed`.
    @Published private var failures = LidFailures()
    private var retry: Task<Void, Never>?
    /// `uninstall()` waits here for the answer to its "off".
    private var offWaiter: CheckedContinuation<Void, Never>?
    /// A made-up state for `--snapshot` (see `freeze`): the system is never asked.
    private var frozen = false

    private static let replyTimeout: UInt64 = 5_000_000_000
    private static let uninstallWait: UInt64 = 2_000_000_000

    var onStateChange: (() -> Void)?
    /// The helper confirmed lid mode off (see `LidOwnership`).
    var onTurnedOff: (() -> Void)?

    var requestPending: Bool { pending != nil }
    /// See `LidFailures.lastFailedRequest`.
    var lastFailedRequest: Bool? { failures.lastFailedRequest }
    /// The last request failed and none has succeeded since: unlike `failing`, this outlasts the backoff.
    var lastRequestFailed: Bool { failures.lastFailedRequest != nil }

    func refreshStatus() {
        guard !frozen else { return }
        let newStatus: HelperStatus
        switch service.status {
        case .enabled: newStatus = .ready
        case .requiresApproval: newStatus = .needsApproval
        case .notRegistered: newStatus = .notInstalled
        // macOS also reports notFound for a daemon that was never registered.
        case .notFound: newStatus = Self.helperIsBundled ? .notInstalled : .unavailable
        @unknown default: newStatus = .unavailable
        }
        guard newStatus != status else { return }
        status = newStatus
        if newStatus == .ready {
            setError(nil)
            // A helper that was just installed or approved gets a fresh start.
            clearFailure()
        }
        onStateChange?()
    }

    /// Only for models that never apply anything (`AppModel.freeze`): shows a helper state without
    /// asking the system, and keeps it.
    func freeze(status: HelperStatus, failing: Bool, lastError: String? = nil) {
        frozen = true
        self.status = status
        self.failing = failing
        failures = LidFailures()
        if failing { _ = failures.failed(asking: true) }
        setError(lastError)
    }

    func install() {
        setError(nil)
        var registerError: Error?
        do {
            try service.register()
        } catch {
            registerError = error
        }
        refreshStatus()
        // The first register() of a daemon throws "Operation not permitted" while it waits for
        // approval: that is the normal path, not an error to show.
        if status == .notInstalled || status == .unavailable, let registerError { setError(registerError) }
        if status == .needsApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    /// - Parameter mayHaveDisabledSleep: Wakey may have left sleep disabled (`LidOwnership`).
    func uninstall(mayHaveDisabledSleep: Bool) {
        guard !uninstalling else { return }
        uninstalling = true
        Task {
            // Unregistering stops the helper. Lid mode goes off first if it may be Wakey's, even when
            // this run never turned it on: a helper from before the SIGTERM handler would leave sleep
            // disabled. Otherwise nothing is sent, so a `pmset disablesleep 1` the user ran stays.
            if status == .ready, mayHaveDisabledSleep || isOn || pending?.on == true { await turnOffAndWait() }
            do {
                try await service.unregister()
            } catch {
                setError(error)
            }
            uninstalling = false
            refreshStatus()
        }
    }

    func openLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// Turns lid mode on or off through the helper. Safe to call on every pass.
    func set(_ on: Bool) {
        guard status == .ready else {
            // A helper that is still running ends Wakey's session when the connection closes, and
            // turns lid mode off.
            if !on { dropConnection() }
            return
        }
        // After a failure nothing is sent until the backoff ends; then the engine asks again.
        guard !failing, !(on && uninstalling) else { return }
        // A failure from before lid mode was wanted the other way isn't blamed on the next request.
        changeFailures { $0.wanted(on) }
        // An off while an on waits goes out once that answer is in: `finish` asks for a new pass.
        guard on != isOn, pending?.on != on else { return }
        send(on)
    }

    /// Turns lid mode off even if this run never turned it on: left over from a crash, a helper that
    /// launchd stopped, or a restart.
    func forceOff() {
        guard status == .ready, pending == nil else { return }
        send(false)
    }

    /// Turns lid mode off before Wakey quits. Waits briefly for the helper; if Wakey is gone first,
    /// the helper turns lid mode off when the connection closes.
    func turnOffSynchronously() {
        guard isOn || pending?.on == true, status == .ready else { return }
        let done = DispatchSemaphore(value: 0)
        // Signalled by a successful answer only; a semaphore, because the answer arrives on another thread.
        let confirmed = DispatchSemaphore(value: 0)
        let proxy = helperConnection().remoteObjectProxyWithErrorHandler { _ in done.signal() } as? WakeyHelperProtocol
        proxy?.setLidMode(false) { ok, _ in
            if ok { confirmed.signal() }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 2)
        isOn = false
        // Saved before Wakey exits, so a `pmset disablesleep 1` the user runs later is left alone.
        if confirmed.wait(timeout: .now()) == .success { onTurnedOff?() }
    }

    private func send(_ on: Bool) {
        lastRequestID += 1
        let id = lastRequestID
        pending = (on, id)
        let proxy = helperConnection().remoteObjectProxyWithErrorHandler { [weak self] error in
            Task { @MainActor in self?.finish(id, ok: false, error: error) }
        } as? WakeyHelperProtocol
        proxy?.setLidMode(on) { [weak self] ok, message in
            Task { @MainActor in self?.finish(id, ok: ok, message: message) }
        }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.replyTimeout)
            self?.timedOut(id)
        }
    }

    /// - Parameter error: why the connection failed; `message` is the helper's own answer otherwise.
    private func finish(_ id: Int, ok: Bool, message: String? = nil, error: Error? = nil) {
        guard let request = pending, request.id == id else { return }
        pending = nil
        if ok {
            isOn = request.on
            setError(nil)
            clearFailure()
            if !request.on {
                // Nothing to keep alive; dropping the connection is harmless.
                dropConnection()
                onTurnedOff?()
            }
        } else {
            if let error { setError(error) } else if let message { setError(message) }
            fail(asking: request.on)
        }
        resumeOffWaiter()
        onStateChange?()
    }

    /// No answer in time. Wakey gives up on the connection: a helper that is still running then ends
    /// the session and turns lid mode off, so lid mode counts as off and the request as failed.
    private func timedOut(_ id: Int) {
        guard let request = pending, request.id == id else { return }
        dropConnection()
        fail(asking: request.on)
        onStateChange?()
    }

    /// Holds requests back for `LidRetry.delay`, then lets the engine ask again.
    private func fail(asking on: Bool) {
        failing = true
        let delay = failures.failed(asking: on)
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.failing = false
            self.onStateChange?()
        }
    }

    private func setError(_ message: String?) {
        lastError = message
        lastErrorCode = nil
    }

    private func setError(_ error: Error) {
        let error = error as NSError
        lastError = error.localizedDescription
        lastErrorCode = "\(error.domain) \(error.code)"
    }

    private func clearFailure() {
        retry?.cancel()
        retry = nil
        changeFailures { $0.succeeded() }
        if failing { failing = false }
    }

    /// Publishes only a real change: `set` runs on every pass.
    private func changeFailures(_ change: (inout LidFailures) -> Void) {
        var changed = failures
        change(&changed)
        if changed != failures { failures = changed }
    }

    /// Closes the connection and forgets the request in flight. A helper that is still running ends
    /// Wakey's session and turns lid mode off, unless another session wants it.
    private func dropConnection() {
        connection?.invalidate()
        connection = nil
        pending = nil
        if isOn { isOn = false }
        resumeOffWaiter()
    }

    private func turnOffAndWait() async {
        await withCheckedContinuation { continuation in
            offWaiter = continuation
            send(false)
            Task {
                try? await Task.sleep(nanoseconds: Self.uninstallWait)
                self.resumeOffWaiter()
            }
        }
    }

    private func resumeOffWaiter() {
        offWaiter?.resume()
        offWaiter = nil
    }

    private func helperConnection() -> NSXPCConnection {
        if let connection { return connection }
        let connection = NSXPCConnection(machServiceName: wakeyHelperMachService, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: WakeyHelperProtocol.self)
        connection.setCodeSigningRequirement(
            wakeyPeerRequirement(identifier: wakeyHelperIdentifier, teamID: Self.ownTeamIdentifier())
        )
        connectionNumber += 1
        let number = connectionNumber
        let lost: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in
                // Only the current connection counts: one that Wakey closed on purpose ends up here too.
                guard let self, self.connection != nil, self.connectionNumber == number else { return }
                self.connectionLost()
            }
        }
        connection.invalidationHandler = lost
        connection.interruptionHandler = lost
        connection.resume()
        self.connection = connection
        return connection
    }

    /// The helper went away or turned the connection down. A helper that ends cleanly turns lid mode
    /// off (see WakeyHelper); `LidOwnership` catches one that didn't.
    private func connectionLost() {
        connection?.invalidate()
        connection = nil
        if isOn { isOn = false }
        // A request in flight settles through its error handler or the timeout, as a failure, so a
        // helper that turns every connection down isn't asked again at once.
        if pending == nil { onStateChange?() }
    }

    /// The helper and its launchd plist exist only in the assembled app bundle.
    private static var helperIsBundled: Bool {
        let contents = Bundle.main.bundleURL.appendingPathComponent("Contents")
        let fileManager = FileManager.default
        return fileManager.fileExists(atPath: contents.appendingPathComponent("Library/LaunchDaemons/\(wakeyHelperPlistName)").path)
            && fileManager.fileExists(atPath: contents.appendingPathComponent("MacOS/WakeyHelper").path)
    }

    private static func ownTeamIdentifier() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dictionary = info as? [String: Any] else { return nil }
        return dictionary[kSecCodeInfoTeamIdentifier as String] as? String
    }
}
