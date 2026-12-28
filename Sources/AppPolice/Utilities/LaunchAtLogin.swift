import Foundation
import ServiceManagement

/// Thin wrapper around `SMAppService.mainApp` (the modern replacement for the
/// deprecated Shared File List login items API used in v1.1).
enum LaunchAtLogin {
    static var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    static var isEnabled: Bool {
        let status = SMAppService.mainApp.status
        return status == .enabled || status == .requiresApproval
    }

    static func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            if service.status == .notRegistered || service.status == .notFound {
                try service.register()
            }
        } else {
            if service.status != .notRegistered {
                try service.unregister()
            }
        }
    }
}
