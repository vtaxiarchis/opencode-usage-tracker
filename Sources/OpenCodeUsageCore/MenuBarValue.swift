import Foundation

/// Pure selection logic for the menu bar readout, shared by the app and tests.
public enum MenuBarValue {
    public static func text(snapshot: Snapshot?, isLoading: Bool, period: String, unit: String) -> String {
        guard let snapshot else {
            return isLoading ? "…" : "OpenCode"
        }

        if snapshot.usageError != nil {
            return snapshot.workspace.name ?? "OpenCode"
        }

        if unit == "percent" {
            guard let percent = percent(snapshot: snapshot, period: period) else { return "—" }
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

    /// Fraction for the menu bar gauge, matching the percentage value.
    public static func ringProgress(snapshot: Snapshot?, period: String) -> Double? {
        guard let snapshot, let percent = percent(snapshot: snapshot, period: period) else { return nil }
        return percent / 100
    }

    /// A Console budget matching the selected period takes precedence over the
    /// Go allowance when one is defined.
    public static func percent(snapshot: Snapshot, period: String) -> Double? {
        if let budget = matchingBudget(period: period, in: snapshot.limits?.budgets ?? []) {
            return budget.percent
        }
        guard let go = snapshot.limits?.go else { return nil }
        return goMeter(period: period, in: go).percent
    }

    public static func matchingBudget(period: String, in budgets: [Budget]) -> Budget? {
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

    /// Go exposes a rolling 5-hour window rather than a daily one, so daily
    /// maps to that window; weekly and monthly use their own windows.
    public static func goMeter(period: String, in go: GoLimits) -> GoMeter {
        switch period {
        case "today":
            return go.rolling
        case "7d":
            return go.weekly
        default:
            return go.monthly
        }
    }
}
