import Observation
import ServiceManagement

/// Peel's login item. The truth lives in System Settings › General › Login Items,
/// where the user can also change it, so it is read from there rather than stored.
@MainActor @Observable
final class LaunchAtLogin {
    private(set) var isEnabled = false
    /// macOS registered Peel but wants the user to allow it in System Settings.
    private(set) var needsApproval = false
    private(set) var error: String?

    init() {
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled
        needsApproval = status == .requiresApproval
    }

    func set(_ enabled: Bool) {
        error = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            self.error = "Couldn't change this: \(error.localizedDescription)"
        }
        refresh()
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
