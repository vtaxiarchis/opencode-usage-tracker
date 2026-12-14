import Foundation
import ServiceManagement

/// Wraps the main app's login item (`SMAppService.mainApp`, macOS 13+).
@MainActor
enum LoginItem {
    enum State: Equatable {
        case off
        case on
        case requiresApproval
        case unavailable
    }

    static var state: State {
        guard Bundle.main.bundleIdentifier != nil else { return .unavailable }
        switch SMAppService.mainApp.status {
        case .enabled:
            return .on
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered, .notFound:
            return .off
        @unknown default:
            return .off
        }
    }

    static func setEnabled(_ enabled: Bool) throws {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let service = SMAppService.mainApp

        if enabled {
            switch service.status {
            case .enabled, .requiresApproval:
                break
            default:
                try service.register()
            }
        } else if service.status == .enabled || service.status == .requiresApproval {
            try service.unregister()
        }
    }
}
