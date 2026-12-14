import AppKit
import Foundation
import OpenCodeUsageCore

/// Menu bar settings. The period picks the spend window, the unit picks
/// whether it renders as dollars or as a percentage of the Go allowance.
enum MenuBarSetting {
    static let periodKey = "menuBarPeriod"
    static let unitKey = "menuBarUnit"

    /// The pre-period/unit build stored a single `menuBarMetric` value. Split
    /// it into the new pair once, then drop the old key.
    static func migrateLegacyDefaults() {
        let defaults = UserDefaults.standard
        guard let legacy = defaults.string(forKey: "menuBarMetric") else { return }

        let mapped: (period: String, unit: String)
        switch legacy {
        case "today": mapped = ("today", "usd")
        case "30d": mapped = ("30d", "usd")
        case "goMonthly": mapped = ("30d", "percent")
        case "go": mapped = ("7d", "percent")
        default: mapped = ("7d", "usd")
        }

        if defaults.string(forKey: periodKey) == nil {
            defaults.set(mapped.period, forKey: periodKey)
        }
        if defaults.string(forKey: unitKey) == nil {
            defaults.set(mapped.unit, forKey: unitKey)
        }
        defaults.removeObject(forKey: "menuBarMetric")
    }
}

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var isLoading = false
    @Published private(set) var isSpinning = false
    @Published private(set) var error: String?
    @Published private(set) var alertsEnabled = false
    @Published private(set) var alertNotice: String?
    @Published private(set) var launchAtLogin = false
    @Published private(set) var loginNotice: String?
    /// Preview stores render fixed data (used for documentation screenshots)
    /// and never hit the network or the local OpenCode service.
    let isPreview: Bool

    private var loop: Task<Void, Never>?

    init(preview: Snapshot? = nil) {
        snapshot = preview
        isPreview = preview != nil
        alertsEnabled = preview == nil && UserDefaults.standard.bool(forKey: AlertSetting.enabledKey)
        if preview == nil {
            switch LoginItem.state {
            case .on:
                launchAtLogin = true
            case .requiresApproval:
                loginNotice = "Allow OpenCode Usage in System Settings → General → Login Items."
            case .off, .unavailable:
                break
            }
        }
    }

    func start() {
        guard loop == nil, !isPreview else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let configured = UserDefaults.standard.integer(forKey: "refreshMinutes")
                let minutes = max(1, configured == 0 ? 5 : configured)
                try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
            }
        }
    }

    func refresh() async {
        guard !isLoading, !isPreview else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let next = try await OpenCodeClient.loadSnapshot(range: "30d")
            snapshot = next
            error = next.usageError
            await deliverAlertsIfNeeded(for: next)
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Turns allowance alerts on or off. Enabling asks macOS for notification
    /// permission; if it is denied the switch stays off and a notice is shown.
    func setAlertsEnabled(_ enabled: Bool) async {
        guard !isPreview else { return }

        if !enabled {
            alertsEnabled = false
            alertNotice = nil
            UserDefaults.standard.set(false, forKey: AlertSetting.enabledKey)
            return
        }

        let granted = await AlertNotifier.requestAuthorization()
        guard granted else {
            alertsEnabled = false
            alertNotice = "Notifications are disabled for OpenCode Usage in System Settings."
            UserDefaults.standard.set(false, forKey: AlertSetting.enabledKey)
            return
        }

        alertsEnabled = true
        alertNotice = nil
        UserDefaults.standard.set(true, forKey: AlertSetting.enabledKey)
        if let snapshot {
            await deliverAlertsIfNeeded(for: snapshot)
        }
    }

    /// Registers or unregisters the app as a login item via `SMAppService`.
    func setLaunchAtLogin(_ enabled: Bool) {
        guard !isPreview else { return }

        do {
            try LoginItem.setEnabled(enabled)
            applyLoginItemState()
            if LoginItem.state != .requiresApproval {
                loginNotice = nil
            }
        } catch {
            applyLoginItemState()
            loginNotice = "Could not update launch at login: \(error.localizedDescription)"
        }
    }

    /// Picks up changes made in System Settings → General → Login Items.
    func refreshLoginItemState() {
        guard !isPreview else { return }
        applyLoginItemState()
    }

    private func applyLoginItemState() {
        let state = LoginItem.state
        launchAtLogin = state == .on
        if state == .requiresApproval {
            loginNotice = "Allow OpenCode Usage in System Settings → General → Login Items."
        } else if loginNotice?.hasPrefix("Allow OpenCode Usage in System Settings") == true {
            loginNotice = nil
        }
    }

    /// Checks the snapshot for newly crossed Go thresholds and reached budgets,
    /// persists the notified state, and posts one notification per event.
    private func deliverAlertsIfNeeded(for snapshot: Snapshot) async {
        guard alertsEnabled, !isPreview else { return }
        guard await AlertNotifier.isAuthorized() else { return }

        let defaults = UserDefaults.standard
        let stored = Set(defaults.stringArray(forKey: AlertSetting.notifiedKey) ?? [])
        let outcome = AllowanceAlerts.evaluate(snapshot: snapshot, notified: stored)
        guard outcome.notified != stored else { return }

        defaults.set(outcome.notified.sorted(), forKey: AlertSetting.notifiedKey)
        for alert in outcome.alerts {
            await AlertNotifier.post(alert)
        }
    }

    /// Refresh from a user action. Rotates the reload icon one full turn.
    func refreshAnimated() {
        guard !isSpinning else { return }
        isSpinning = true
        Task { await refresh() }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 650_000_000)
            isSpinning = false
        }
    }

    func menuBarText(period: String, unit: String) -> String {
        guard let snapshot else {
            return isLoading ? "…" : "OpenCode"
        }

        if snapshot.usageError != nil {
            return snapshot.workspace.name ?? "OpenCode"
        }

        if unit == "percent" {
            guard let meter = goMeter(period: period, in: snapshot) else { return "—" }
            return "\(Int(meter.percent.rounded()))%"
        }

        switch period {
        case "today":
            return Format.usd(snapshot.today.cost)
        case "30d":
            return Format.usd(snapshot.last30.cost)
        default:
            return Format.usd(snapshot.last7.cost)
        }
    }

    /// Fraction of the Go allowance for the menu bar ring, using the same
    /// window as the percentage text.
    func menuBarRing(period: String) -> Double? {
        guard let snapshot, let meter = goMeter(period: period, in: snapshot) else { return nil }
        return meter.percent / 100
    }

    /// The Go allowance window that matches the selected spend period. Go
    /// exposes a rolling 5-hour window rather than a daily one, so daily maps
    /// to that window.
    private func goMeter(period: String, in snapshot: Snapshot) -> GoMeter? {
        guard let go = snapshot.limits?.go else { return nil }
        switch period {
        case "today":
            return go.rolling
        case "7d":
            return go.weekly
        default:
            return go.monthly
        }
    }

    func openConsole() {
        let fallback = URL(string: "https://opencode.ai/console/")!
        let url = snapshot?.limits?.workspace.usageURL.flatMap(URL.init(string:))
            ?? snapshot?.workspace.usageURL.flatMap(URL.init(string:))
            ?? fallback
        NSWorkspace.shared.open(url)
    }

    func quit() {
        NSApplication.shared.terminate(nil)
    }
}
