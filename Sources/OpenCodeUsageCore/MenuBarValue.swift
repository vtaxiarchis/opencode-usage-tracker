import Foundation

/// Pure selection logic for the menu bar readout, shared by the app and tests.
public enum MenuBarValue {
    public static func text(
        snapshot: Snapshot?,
        isLoading: Bool,
        period: String,
        unit: String,
        now: Date = Date()
    ) -> String {
        guard let snapshot else {
            return isLoading ? "…" : "OpenCode"
        }

        if snapshot.usageError != nil {
            return snapshot.workspace.name ?? "OpenCode"
        }

        if unit == "percent" {
            guard let percent = percent(snapshot: snapshot, period: period, now: now) else { return "—" }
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
    public static func ringProgress(snapshot: Snapshot?, period: String, now: Date = Date()) -> Double? {
        guard let snapshot, let percent = percent(snapshot: snapshot, period: period, now: now) else { return nil }
        return percent / 100
    }

    /// A Console budget matching the selected period takes precedence over the
    /// Go allowance when one is defined.
    public static func percent(snapshot: Snapshot, period: String, now: Date = Date()) -> Double? {
        if let budget = matchingBudget(period: period, in: snapshot.limits?.budgets ?? [], now: now) {
            return budget.percent
        }
        guard let go = snapshot.limits?.go else { return nil }
        return goMeter(period: period, in: go).percent
    }

    public static func matchingBudget(period: String, in budgets: [Budget], now: Date = Date()) -> Budget? {
        let target = normalizedPeriod(period)
        return budgets
            .filter { $0.limit > 0 }
            .first { budget in
                if let namedPeriod = periodFromIdentifier(budget.id) {
                    return namedPeriod == target
                }
                // Arbitrary budget ids fall back to the reset timestamp.
                return inferredPeriod(from: budget.resetsAt, now: now) == target
            }
    }

    private static func periodFromIdentifier(_ id: String) -> String? {
        let lower = id.lowercased()
        if ["day", "daily", "today"].contains(where: lower.contains) { return "today" }
        if ["week", "weekly"].contains(where: lower.contains) { return "7d" }
        if ["month", "monthly"].contains(where: lower.contains) { return "30d" }
        return nil
    }

    /// Infers Daily/Weekly/Monthly from how far away a budget resets.
    public static func inferredPeriod(from resetsAt: Double?, now: Date = Date()) -> String? {
        guard let resetsAt, resetsAt > 0 else { return nil }
        let secondsUntilReset = resetsAt / 1000 - now.timeIntervalSince1970
        guard secondsUntilReset > 0 else { return nil }
        if secondsUntilReset <= 36 * 3600 { return "today" }
        if secondsUntilReset <= 8 * 86_400 { return "7d" }
        if secondsUntilReset <= 32 * 86_400 { return "30d" }
        return nil
    }

    private static func normalizedPeriod(_ period: String) -> String {
        switch period {
        case "today": return "today"
        case "7d": return "7d"
        default: return "30d"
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
