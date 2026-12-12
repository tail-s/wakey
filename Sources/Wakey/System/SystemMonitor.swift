import AppKit
import CoreGraphics
import IOKit
import IOKit.ps

/// What Wakey knows about the Mac's lid, displays, power and temperature.
struct SystemState: Equatable {
    /// The Mac has a lid (a laptop). True until the system says otherwise, so lid controls never
    /// vanish from a laptop because a read failed.
    var hasLid = true
    var lidClosed = false
    var externalDisplay = false
    var hasBattery = false
    var onBattery = false
    var batteryPercent: Int?
    var thermalHot = false
    /// Sleep is disabled system-wide (`pmset disablesleep 1`, lid mode), whoever turned it on.
    var sleepDisabled = false
}

enum SystemProbe {
    static func read() -> SystemState {
        var state = SystemState()
        readRootDomain(into: &state)
        state.externalDisplay = hasExternalDisplay()
        readPower(into: &state)
        state.thermalHot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        return state
    }

    /// When the Mac last woke from sleep (`kern.waketime`), or nil if it hasn't slept since it started.
    static func lastWake() -> Date? {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.waketime", &time, &size, nil, 0) == 0, time.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_usec) / 1_000_000)
    }

    /// Boolean properties of IOPMrootDomain, readable without privileges and without launching `pmset`.
    private static func readRootDomain(into state: inout SystemState) {
        let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard rootDomain != 0 else { return }
        defer { IOObjectRelease(rootDomain) }
        func property(_ key: String) -> CFTypeRef? {
            IORegistryEntryCreateCFProperty(rootDomain, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        // Macs without a lid have no clamshell state at all (IOPM.h).
        let clamshell = property("AppleClamshellState")
        state.hasLid = clamshell != nil
        state.lidClosed = (clamshell as? Bool) ?? false
        state.sleepDisabled = (property("SleepDisabled") as? Bool) ?? false
    }

    /// Any online display that isn't the built-in panel, including sleeping ones.
    static func hasExternalDisplay() -> Bool {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return false }
        return displays.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    static func readPower(into state: inout SystemState) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return }
        let providing = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        state.onBattery = providing == kIOPMBatteryPowerKey
        guard let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (description[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            state.hasBattery = true
            if let current = description[kIOPSCurrentCapacityKey] as? Int,
               let max = description[kIOPSMaxCapacityKey] as? Int, max > 0 {
                state.batteryPercent = Int((Double(current) / Double(max) * 100).rounded())
            }
        }
    }
}

/// Calls `onChange` when anything in `SystemState` may have changed.
/// The lid has no public notification, so it is also polled.
final class SystemMonitor {
    private var observers: [NSObjectProtocol] = []
    private var powerSource: CFRunLoopSource?
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    func start() {
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.onChange() })
        observers.append(center.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.onChange() })
        observers.append(center.addObserver(forName: .wakeyPowerSourceChanged, object: nil, queue: .main) { [weak self] _ in self?.onChange() })
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.onChange() })

        if let source = IOPSNotificationCreateRunLoopSource({ _ in
            NotificationCenter.default.post(name: .wakeyPowerSourceChanged, object: nil)
        }, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            powerSource = source
        }
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .defaultMode) }
    }
}

extension Notification.Name {
    static let wakeyPowerSourceChanged = Notification.Name("WakeyPowerSourceChanged")
}
