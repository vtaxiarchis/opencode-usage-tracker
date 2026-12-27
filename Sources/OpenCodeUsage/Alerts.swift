import Foundation
import UserNotifications
import OpenCodeUsageCore

enum AlertSetting {
    static let enabledKey = "allowanceAlerts"
    static let notifiedKey = "allowanceAlertsNotified"
    static let thresholdsKey = "alertThresholds"
}

/// Thin wrapper around UserNotifications. System notifications need a real app
/// bundle, so these helpers no-op when the binary runs outside one (for example
/// `--selftest` or `--snapshot` from the build directory).
enum AlertNotifier {
    private static var hasBundle: Bool { Bundle.main.bundleIdentifier != nil }

    static func requestAuthorization() async -> Bool {
        guard hasBundle else { return false }
        return (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func isAuthorized() async -> Bool {
        guard hasBundle else { return false }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional:
            return true
        default:
            return false
        }
    }

    static func post(_ alert: UsageAlert, url: URL? = nil) async {
        guard hasBundle else { return }
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        content.sound = .default
        if let url {
            content.userInfo = ["url": url.absoluteString]
        }
        let request = UNNotificationRequest(identifier: alert.key, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
