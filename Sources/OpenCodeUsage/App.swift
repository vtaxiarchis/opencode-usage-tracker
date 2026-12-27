import AppKit
import Combine
import SwiftUI
import UserNotifications
import OpenCodeUsageCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private let store: UsageStore
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var cancellables = Set<AnyCancellable>()

    override init() {
        MenuBarSetting.migrateLegacyDefaults()
        store = UsageStore()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
        }
        setupStatusItem()
        observeChanges()
        Task { @MainActor in store.start() }
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp])
            button.imagePosition = .imageLeading
        }
        statusItem = item

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        let hosting = NSHostingController(rootView: UsageMenuView(store: store))
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        self.popover = popover
        updateStatusItem()
    }

    private func observeChanges() {
        store.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.updateStatusItem() }
            }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateStatusItem()
        }
    }

    @MainActor
    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let defaults = UserDefaults.standard
        let period = defaults.string(forKey: MenuBarSetting.periodKey) ?? "7d"
        let unit = defaults.string(forKey: MenuBarSetting.unitKey) ?? "usd"
        let text = store.menuBarText(period: period, unit: unit)
        let hasUpdate = store.availableUpdate != nil

        button.image = OpenCodeIcon.mark(
            progress: unit == "percent" ? store.menuBarRing(period: period) : nil,
            size: 14
        )
        let fontSize = NSFont.menuBarFont(ofSize: 0).pointSize
        button.font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
        button.title = text + (hasUpdate ? " ●" : "")
        button.toolTip = hasUpdate ? "Update available — click the dot to open the release page" : nil
        button.setAccessibilityLabel(hasUpdate ? "\(text), update available" : text)
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .leftMouseUp,
           store.availableUpdate != nil,
           isClickOnUpdateDot(event, in: sender) {
            store.openUpdate()
            return
        }
        togglePopover(sender)
    }

    private func isClickOnUpdateDot(_ event: NSEvent, in button: NSStatusBarButton) -> Bool {
        let point = button.convert(event.locationInWindow, from: nil)
        let font = button.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let dotWidth = (" ●" as NSString).size(withAttributes: [.font: font]).width
        return point.x >= button.bounds.width - max(16, dotWidth + 4)
    }

    private func togglePopover(_ sender: NSStatusBarButton) {
        guard let popover else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }

    /// Show allowance alerts as banners even while the panel is open.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// Clicking an allowance alert opens the OpenCode Console (or whatever URL
    /// the notification carried).
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard let raw = response.notification.request.content.userInfo["url"] as? String,
              let url = URL(string: raw) else { return }
        await MainActor.run {
            NSWorkspace.shared.open(url)
        }
    }
}
