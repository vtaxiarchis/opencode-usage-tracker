import Foundation

/// A notification-worthy usage event. `key` identifies the meter, its reset
/// window and the threshold, so the same alert is not delivered twice.
public struct UsageAlert: Equatable {
    public let key: String
    public let title: String
    public let body: String

    public init(key: String, title: String, body: String) {
        self.key = key
        self.title = title
        self.body = body
    }
}

public enum AllowanceAlerts {
    /// Default Go allowance thresholds, in ascending order.
    public static let defaultThresholds = [80, 90, 100]
    public static let thresholds = defaultThresholds

    /// Parses a comma/space separated list of percentages (1–100), accepting
    /// optional `%` suffixes. Returns sorted, unique values.
    public static func parseThresholds(_ raw: String?) -> [Int] {
        guard let raw else { return [] }
        let separators = CharacterSet(charactersIn: ",; \t\n")
        let values = raw
            .components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "%", with: "") }
            .compactMap { Int($0) }
            .filter { (1...100).contains($0) }
        return Array(Set(values)).sorted()
    }

    /// Returns alerts newly crossed in `snapshot` and the updated set of
    /// already-notified keys. A jump past several thresholds produces a single
    /// alert for the highest one, and each window re-arms when it resets.
    public static func evaluate(
        snapshot: Snapshot,
        notified: Set<String>,
        thresholds: [Int] = AllowanceAlerts.defaultThresholds
    ) -> (alerts: [UsageAlert], notified: Set<String>) {
        var state = notified
        var alerts: [UsageAlert] = []
        let activeThresholds = Array(Set(thresholds.filter { (1...100).contains($0) })).sorted()

        guard let limits = snapshot.limits else {
            return (alerts, state)
        }

        var goPrefixes: [String] = []
        if let go = limits.go {
            let windows: [(id: String, label: String, meter: GoMeter)] = [
                ("rolling", "5-hour", go.rolling),
                ("weekly", "weekly", go.weekly),
                ("monthly", "monthly", go.monthly)
            ]

            for window in windows {
                let prefix = "go:\(window.id):\(resetIdentifier(window.meter.resetsAt)):"
                goPrefixes.append(prefix)

                let pending = activeThresholds.filter { threshold in
                    window.meter.percent >= Double(threshold) && !state.contains(prefix + "\(threshold)")
                }
                guard let highest = pending.last else { continue }
                for threshold in pending {
                    state.insert(prefix + "\(threshold)")
                }

                let rounded = Int(window.meter.percent.rounded())
                let shown = highest >= 100 || window.meter.limited ? max(100, rounded) : min(99, rounded)
                let title: String
                let lead: String
                if highest >= 100 || window.meter.limited {
                    title = "Go \(window.label) allowance used up"
                    lead = "You've used \(shown)% of the \(window.label) allowance."
                } else {
                    title = "Go \(window.label) allowance at \(shown)%"
                    lead = "Crossed \(highest)% of the \(window.label) allowance."
                }
                alerts.append(UsageAlert(
                    key: prefix + "\(highest)",
                    title: title,
                    body: appendReset(lead, to: window.meter.resetsAt)
                ))
            }
        }

        var budgetPrefixes: [String] = []
        for budget in limits.budgets where budget.limit > 0 {
            let prefix = "budget:\(budget.id):\(resetIdentifier(budget.resetsAt)):"
            budgetPrefixes.append(prefix)
            guard budget.spent >= budget.limit, !state.contains(prefix + "limit") else { continue }
            state.insert(prefix + "limit")

            let percent = Int(((budget.spent / budget.limit) * 100).rounded())
            let lead = "\(Format.usd(budget.spent)) of \(Format.usd(budget.limit)) used (\(percent)%)."
            alerts.append(UsageAlert(
                key: prefix + "limit",
                title: "Budget reached: \(budget.id)",
                body: appendReset(lead, to: budget.resetsAt)
            ))
        }

        // Drop keys from finished reset windows so the stored set stays small.
        state = state.filter { key in
            if key.hasPrefix("go:") {
                guard limits.go != nil else { return true }
                return goPrefixes.contains { key.hasPrefix($0) }
            }
            if key.hasPrefix("budget:") {
                return budgetPrefixes.contains { key.hasPrefix($0) }
            }
            return false
        }

        return (alerts, state)
    }

    private static func resetIdentifier(_ milliseconds: Double?) -> String {
        guard let milliseconds, milliseconds > 0 else { return "none" }
        return String(Int(milliseconds))
    }

    private static func appendReset(_ text: String, to milliseconds: Double?) -> String {
        guard let milliseconds, milliseconds > 0 else { return text }
        let date = Date(timeIntervalSince1970: milliseconds / 1000)
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return "\(text) Resets \(formatter.localizedString(for: date, relativeTo: Date()))."
    }
}
