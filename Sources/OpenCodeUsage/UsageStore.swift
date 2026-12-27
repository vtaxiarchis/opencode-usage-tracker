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
    @Published private(set) var updateNotificationsEnabled = false
    @Published private(set) var updateNotificationNotice: String?
    @Published private(set) var launchAtLogin = false
    @Published private(set) var loginNotice: String?
    @Published private(set) var availableUpdate: AvailableUpdate?
    @Published private(set) var updateCheckState: UpdateCheckState = .idle
    @Published private(set) var homebrewInstalled = false
    @Published private(set) var homebrewUpgradeState: HomebrewUpgradeState = .idle
    @Published var hoveredChartDate: Date?
    @Published var showSettings = false
    /// Preview stores render fixed data (used for documentation screenshots)
    /// and never hit the network or the local OpenCode service.
    let isPreview: Bool

    private var loop: Task<Void, Never>?
    private var updateLoop: Task<Void, Never>?

    init(preview: Snapshot? = nil) {
        snapshot = preview ?? SnapshotCache.load()
        isPreview = preview != nil
        alertsEnabled = preview == nil && UserDefaults.standard.bool(forKey: AlertSetting.enabledKey)
        updateNotificationsEnabled = preview == nil
            && UserDefaults.standard.bool(forKey: UpdateSetting.notificationKey)
        if preview == nil {
            availableUpdate = UpdateChecker.cachedUpdate()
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
        Task { [weak self] in
            await self?.refreshHomebrewInstall()
        }
        updateLoop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkForUpdates(force: false)
                try? await Task.sleep(nanoseconds: 86_400_000_000_000)
            }
        }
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
            if next.usageError == nil {
                SnapshotCache.save(next)
            }
            await deliverAlertsIfNeeded(for: next)
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Refreshes on panel open only when there is no usable cached snapshot or
    /// it is older than `maxAge`. A manual reload still forces a fetch.
    func refreshIfStale(maxAge: TimeInterval = 30) async {
        guard !isLoading, !isPreview else { return }
        if let snapshot, snapshot.usageError == nil, error == nil,
           Date().timeIntervalSince(snapshot.fetchedAt) < maxAge {
            return
        }
        await refresh()
    }

    /// Daily silent update check against the latest GitHub release.
    func checkForUpdates(force: Bool = false) async {
        guard !isPreview else { return }
        let defaults = UserDefaults.standard
        let now = Date()
        if !force, let last = defaults.object(forKey: UpdateSetting.lastCheckKey) as? Date,
           now.timeIntervalSince(last) < 86_400 {
            return
        }
        defaults.set(now, forKey: UpdateSetting.lastCheckKey)

        do {
            let release = try await UpdateChecker.fetchLatest()
            let update = UpdateChecker.availableUpdate(from: release)
            availableUpdate = update
            UpdateChecker.storeUpdate(update)
            await notifyUpdateIfNeeded(update)
        } catch {
            // Quiet: update checks never surface as usage errors.
        }
    }

    /// One optional notification per newly discovered update version, gated by
    /// the separate Update notifications preference.
    private func notifyUpdateIfNeeded(_ update: AvailableUpdate?, force: Bool = false) async {
        guard updateNotificationsEnabled, let update else { return }
        let defaults = UserDefaults.standard
        if !force, defaults.string(forKey: UpdateSetting.notifiedTagKey) == update.tagName { return }
        guard await AlertNotifier.isAuthorized() else { return }
        defaults.set(update.tagName, forKey: UpdateSetting.notifiedTagKey)
        let alert = UsageAlert(
            key: "update-\(update.tagName)",
            title: "OpenCode Usage update available",
            body: "Version \(update.tagName) is ready — click to download."
        )
        await AlertNotifier.post(alert, url: update.url)
    }

    /// Turns update notifications on or off independently of allowance alerts.
    /// Enabling asks macOS for notification permission if it has not already
    /// been granted.
    func setUpdateNotificationsEnabled(_ enabled: Bool) async {
        guard !isPreview else { return }

        if !enabled {
            updateNotificationsEnabled = false
            updateNotificationNotice = nil
            UserDefaults.standard.set(false, forKey: UpdateSetting.notificationKey)
            return
        }

        let granted = await AlertNotifier.requestAuthorization()
        guard granted else {
            updateNotificationsEnabled = false
            updateNotificationNotice = "Notifications are disabled for OpenCode Usage in System Settings."
            UserDefaults.standard.set(false, forKey: UpdateSetting.notificationKey)
            return
        }

        updateNotificationsEnabled = true
        updateNotificationNotice = nil
        UserDefaults.standard.set(true, forKey: UpdateSetting.notificationKey)
        if let update = availableUpdate {
            await notifyUpdateIfNeeded(update, force: true)
        }
    }

    /// User-initiated check with visible checking, up-to-date, and failure states.
    func checkForUpdatesManually() async {
        guard !isPreview, updateCheckState != .checking else { return }
        updateCheckState = .checking
        do {
            let release = try await UpdateChecker.fetchLatest()
            let update = UpdateChecker.availableUpdate(from: release)
            availableUpdate = update
            UpdateChecker.storeUpdate(update)
            UserDefaults.standard.set(Date(), forKey: UpdateSetting.lastCheckKey)
            updateCheckState = update == nil ? .upToDate : .idle
        } catch {
            updateCheckState = .failed
        }
    }

    func openUpdate() {
        guard let url = availableUpdate?.url else { return }
        NSWorkspace.shared.open(url)
    }

    func refreshHomebrewInstall() async {
        guard !isPreview else { return }
        homebrewInstalled = await HomebrewCask.isInstalled()
    }

    /// Upgrades the installed Homebrew cask in place. The running process keeps
    /// its old binary until the user restarts.
    func upgradeViaHomebrew() async {
        guard !isPreview, homebrewUpgradeState != .running else { return }
        homebrewUpgradeState = .running
        switch await HomebrewCask.upgrade() {
        case .success:
            homebrewUpgradeState = .succeeded
            await refreshHomebrewInstall()
        case .failure(let error):
            homebrewUpgradeState = .failed(error.message)
        }
    }

    func restartApplication() {
        let url = Bundle.main.bundleURL
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in
            Task { @MainActor in
                NSApplication.shared.terminate(nil)
            }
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
        let url = consoleURL(for: snapshot)
        for alert in outcome.alerts {
            await AlertNotifier.post(alert, url: url)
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
            guard let percent = percentValue(period: period, in: snapshot) else { return "—" }
            return "\(Int(percent.rounded()))%"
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

    /// Fraction of the allowance or budget for the menu bar gauge, using the
    /// same value as the percentage text.
    func menuBarRing(period: String) -> Double? {
        guard let snapshot, let percent = percentValue(period: period, in: snapshot) else { return nil }
        return percent / 100
    }

    /// A Console budget matching the selected period takes precedence over the
    /// Go allowance when one is defined.
    private func percentValue(period: String, in snapshot: Snapshot) -> Double? {
        if let budget = budget(for: period, in: snapshot) {
            return budget.percent
        }
        return goMeter(period: period, in: snapshot)?.percent
    }

    private func budget(for period: String, in snapshot: Snapshot) -> Budget? {
        guard let budgets = snapshot.limits?.budgets else { return nil }
        let tokens: [String]
        switch period {
        case "today":
            tokens = ["day", "daily", "today"]
        case "7d":
            tokens = ["week", "weekly"]
        default:
            tokens = ["month", "monthly"]
        }
        return budgets.first { budget in
            let id = budget.id.lowercased()
            return budget.limit > 0 && tokens.contains { id.contains($0) }
        }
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

    private func consoleURL(for snapshot: Snapshot) -> URL {
        snapshot.limits?.workspace.usageURL.flatMap(URL.init(string:))
            ?? snapshot.workspace.usageURL.flatMap(URL.init(string:))
            ?? URL(string: "https://opencode.ai/console/")!
    }

    func openConsole() {
        let url = snapshot.map(consoleURL(for:)) ?? URL(string: "https://opencode.ai/console/")!
        NSWorkspace.shared.open(url)
    }

    func quit() {
        NSApplication.shared.terminate(nil)
    }
}
