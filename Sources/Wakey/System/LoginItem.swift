import ServiceManagement

/// "Launch at login" through SMAppService.mainApp.
enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Asks macOS for the change. Whether it happened is read from `isEnabled` afterwards:
    /// unregistering an item that is already gone throws, although the outcome is the one wanted.
    static func set(_ on: Bool) {
        if on {
            try? SMAppService.mainApp.register()
        } else {
            try? SMAppService.mainApp.unregister()
        }
    }
}
