import Foundation
import OpenCodeUsageCore

/// Deterministic, fictional data used by `--snapshot --demo` to render the
/// documentation screenshots without exposing a real workspace or account.
enum DemoData {
    static func snapshot(now: Date = Date()) -> Snapshot {
        let workspace = Workspace(
            id: "org_demo",
            name: "Acme Engineering",
            usageURL: "https://opencode.ai/console/org_demo/activity/overview"
        )
        let account = Account(id: "usr_demo", email: "dev@acme.example", role: "owner")

        let models: [(provider: String, model: String, weight: Double)] = [
            ("opencode", "deepseek-v4-pro", 0.55),
            ("anthropic", "claude-sonnet-4-5", 0.20),
            ("openai", "gpt-5", 0.12),
            ("google", "gemini-2.5-pro", 0.08),
            ("moonshot", "kimi-k2", 0.05)
        ]

        var rows: [UsageRow] = []
        for offset in -29...0 {
            let day = Snapshot.utcDay(offset: offset, from: now)
            let dayFactor = 1.0 + Double((abs(offset) * 37) % 11) * 0.12
            let scale = offset == 0 ? 0.45 : 1.0

            for item in models {
                let cost = (scale * dayFactor * item.weight * 100).rounded() / 100
                guard cost > 0 else { continue }
                let requests = max(1, Int(cost * 28))
                rows.append(UsageRow(
                    day: day,
                    userType: "member",
                    provider: item.provider,
                    model: item.model,
                    requests: requests,
                    input: requests * 9_000,
                    output: requests * 750,
                    cacheRead: requests * 42_000,
                    cacheWrite: requests * 1_200,
                    cost: cost
                ))
            }
        }

        let spent = Totals.sum(rows).cost
        let limits = Limits(
            workspace: workspace,
            go: GoLimits(
                rolling: GoMeter(percent: 4, limited: false, resetsAt: milliseconds(from: now, hours: 3)),
                weekly: GoMeter(percent: 22, limited: false, resetsAt: milliseconds(from: now, days: 2)),
                monthly: GoMeter(percent: 48, limited: false, resetsAt: milliseconds(from: now, days: 15))
            ),
            budgets: [
                Budget(id: "monthly", limit: 50, spent: (spent * 100).rounded() / 100, resetsAt: milliseconds(from: now, days: 15))
            ]
        )

        return Snapshot(
            workspace: workspace,
            account: account,
            limits: limits,
            rows: rows,
            usageError: nil,
            fetchedAt: now
        )
    }

    private static func milliseconds(from date: Date, hours: Int = 0, days: Int = 0) -> Double {
        date.addingTimeInterval(TimeInterval(hours * 3600 + days * 86_400)).timeIntervalSince1970 * 1000
    }
}
