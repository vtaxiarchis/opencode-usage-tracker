import XCTest
@testable import OpenCodeUsageCore

final class OpenCodeUsageTests: XCTestCase {
    func testParsesUsageCSV() throws {
        let csv = [
            "day,user_type,user_id,user_name,provider,model,requests,input_tokens,output_tokens,cache_read_tokens,cache_write_5m_tokens,cache_write_1h_tokens,cost_micro_cents,cost_usd",
            "2026-01-02,member,usr_1,\"Ada, Lovelace\",opencode,opencode-go/deepseek-v4-pro,3,100,50,20,10,5,0,0.125",
            "",
            "2026-01-03,member,usr_1,Ada,opencode,\"model \"\"quoted\"\"\",1,10,5,0,0,0,0,0.5"
        ].joined(separator: "\r\n") + "\r\n"

        let rows = OpenCodeClient.parseUsageCSV(csv)
        XCTAssertEqual(rows.count, 2)

        let first = try XCTUnwrap(rows.first)
        XCTAssertEqual(first.day, "2026-01-02")
        XCTAssertEqual(first.userName, "Ada, Lovelace")
        XCTAssertEqual(first.provider, "opencode")
        XCTAssertEqual(first.model, "opencode-go/deepseek-v4-pro")
        XCTAssertEqual(first.requests, 3)
        XCTAssertEqual(first.input, 100)
        XCTAssertEqual(first.output, 50)
        XCTAssertEqual(first.cacheRead, 20)
        XCTAssertEqual(first.cacheWrite, 15, "5-minute and 1-hour cache writes are summed")
        XCTAssertEqual(first.cost, 0.125, accuracy: 0.000001)

        XCTAssertEqual(rows[1].model, "model \"quoted\"")
    }

    func testCSVWithoutRowsIsEmpty() {
        XCTAssertTrue(OpenCodeClient.parseUsageCSV("").isEmpty)
        XCTAssertTrue(OpenCodeClient.parseUsageCSV("day,model,cost_usd\r\n").isEmpty)
    }

    func testSnapshotTotalsByPeriod() {
        let today = Snapshot.utcDay(offset: 0)
        let threeDaysAgo = Snapshot.utcDay(offset: -3)
        let tenDaysAgo = Snapshot.utcDay(offset: -10)
        let fortyDaysAgo = Snapshot.utcDay(offset: -40)

        let rows = [
            row(day: today, model: "a", requests: 1, cost: 0.10),
            row(day: threeDaysAgo, model: "a", requests: 2, cost: 0.20),
            row(day: tenDaysAgo, model: "b", requests: 4, cost: 0.30),
            row(day: fortyDaysAgo, model: "c", requests: 8, cost: 0.40)
        ]
        let snapshot = Snapshot(
            workspace: Workspace(id: "org_test", name: "Test", usageURL: nil),
            account: nil,
            limits: nil,
            rows: rows,
            usageError: nil,
            fetchedAt: Date()
        )

        XCTAssertEqual(snapshot.today.cost, 0.10, accuracy: 0.0001)
        XCTAssertEqual(snapshot.today.requests, 1)
        XCTAssertEqual(snapshot.last7.cost, 0.30, accuracy: 0.0001)
        XCTAssertEqual(snapshot.last7.requests, 3)
        XCTAssertEqual(snapshot.last30.cost, 0.60, accuracy: 0.0001)
        XCTAssertEqual(snapshot.last30.requests, 7)
    }

    func testTopModelsSortByCost() {
        let rows = [
            row(day: "2026-01-01", model: "cheap", requests: 10, cost: 0.10),
            row(day: "2026-01-01", model: "expensive", requests: 1, cost: 5.00),
            row(day: "2026-01-02", model: "cheap", requests: 10, cost: 0.10)
        ]
        let snapshot = Snapshot(
            workspace: Workspace(id: "org_test", name: nil, usageURL: nil),
            account: nil,
            limits: nil,
            rows: rows,
            usageError: nil,
            fetchedAt: Date()
        )

        let models = snapshot.topModels
        XCTAssertEqual(models.map(\.model), ["expensive", "cheap"])
        XCTAssertEqual(models[1].totals.requests, 20)
        XCTAssertEqual(models[1].totals.cost, 0.20, accuracy: 0.0001)
    }

    func testTotalsTokensIncludeCache() {
        let rows = [
            row(day: "2026-01-01", model: "a", requests: 1, cost: 0, input: 100, output: 50, cacheRead: 10, cacheWrite: 5)
        ]
        let totals = Totals.sum(rows)
        XCTAssertEqual(totals.tokens, 165)
    }

    func testFormatUSD() {
        XCTAssertEqual(Format.usd(0), "$0.00")
        XCTAssertEqual(Format.usd(0.005), "$0.0050")
        XCTAssertEqual(Format.usd(0.5), "$0.500")
        XCTAssertEqual(Format.usd(2.5), "$2.50")
        XCTAssertEqual(Format.usd(123.456), "$123.46")
    }

    func testFormatTokens() {
        XCTAssertEqual(Format.tokens(0), "0")
        XCTAssertEqual(Format.tokens(999), "999")
        XCTAssertEqual(Format.tokens(1_000), "1k")
        XCTAssertEqual(Format.tokens(1_500), "1.5k")
        XCTAssertEqual(Format.tokens(1_000_000), "1M")
        XCTAssertEqual(Format.tokens(2_300_000_000), "2.3B")
    }

    func testDecodesLimitsEnvelope() throws {
        let json = """
        {
          "data": {
            "workspace": { "id": "org_test", "name": "Test", "usageURL": "https://opencode.ai/console/org_test" },
            "go": {
              "rolling": { "percent": 0, "limited": false, "resetsAt": 1797215309353 },
              "weekly": { "percent": 22, "limited": false, "resetsAt": 1797206400000 },
              "monthly": { "percent": 52, "limited": true }
            },
            "budgets": [
              { "id": "monthly", "limit": 50, "spent": 12.5, "resetsAt": 1799003085000 }
            ]
          }
        }
        """
        let envelope = try JSONDecoder().decode(LimitsEnvelope.self, from: Data(json.utf8))
        let limits = try XCTUnwrap(envelope.data)
        XCTAssertEqual(limits.workspace.id, "org_test")
        XCTAssertEqual(limits.workspace.name, "Test")
        XCTAssertEqual(limits.go?.rolling.percent, 0)
        XCTAssertEqual(limits.go?.weekly.percent, 22)
        XCTAssertEqual(limits.go?.monthly.percent, 52)
        XCTAssertEqual(limits.go?.monthly.limited, true)
        XCTAssertEqual(limits.budgets.first?.id, "monthly")
        XCTAssertEqual(limits.budgets.first?.spent, 12.5)
    }

    func testDecodesMeResponse() throws {
        let json = """
        {
          "workspace": { "id": "org_test", "name": "Test" },
          "credential": { "user": { "id": "usr_1", "email": "person@example.com" } },
          "effective_role": "owner"
        }
        """
        let me = try JSONDecoder().decode(MeResponse.self, from: Data(json.utf8))
        XCTAssertEqual(me.workspace?.id, "org_test")
        XCTAssertEqual(me.credential?.user?.email, "person@example.com")
        XCTAssertEqual(me.effectiveRole, "owner")
    }

    // MARK: - Allowance alerts

    func testGoThresholdsAlertOncePerWindow() {
        let workspace = Workspace(id: "org_test", name: "Test", usageURL: nil)

        func snapshot(weeklyPercent: Double, reset: Double) -> Snapshot {
            let go = GoLimits(
                rolling: GoMeter(percent: 0, limited: false, resetsAt: 100),
                weekly: GoMeter(percent: weeklyPercent, limited: false, resetsAt: reset),
                monthly: GoMeter(percent: 0, limited: false, resetsAt: 500)
            )
            return Snapshot(
                workspace: workspace,
                account: nil,
                limits: Limits(workspace: workspace, go: go, budgets: []),
                rows: [],
                usageError: nil,
                fetchedAt: Date()
            )
        }

        var notified: Set<String> = []
        var result = AllowanceAlerts.evaluate(snapshot: snapshot(weeklyPercent: 79, reset: 1000), notified: notified)
        XCTAssertTrue(result.alerts.isEmpty)
        XCTAssertTrue(result.notified.isEmpty)

        result = AllowanceAlerts.evaluate(snapshot: snapshot(weeklyPercent: 80, reset: 1000), notified: notified)
        XCTAssertEqual(result.alerts.count, 1)
        XCTAssertTrue(result.alerts[0].key.hasSuffix(":80"))
        XCTAssertEqual(result.alerts[0].title, "Go weekly allowance at 80%")
        notified = result.notified

        // Same snapshot again must not repeat the alert.
        result = AllowanceAlerts.evaluate(snapshot: snapshot(weeklyPercent: 82, reset: 1000), notified: notified)
        XCTAssertTrue(result.alerts.isEmpty)
        notified = result.notified

        result = AllowanceAlerts.evaluate(snapshot: snapshot(weeklyPercent: 90, reset: 1000), notified: notified)
        XCTAssertEqual(result.alerts.count, 1)
        XCTAssertTrue(result.alerts[0].key.hasSuffix(":90"))
        notified = result.notified

        result = AllowanceAlerts.evaluate(snapshot: snapshot(weeklyPercent: 100, reset: 1000), notified: notified)
        XCTAssertEqual(result.alerts.count, 1)
        XCTAssertTrue(result.alerts[0].key.hasSuffix(":100"))
        XCTAssertEqual(result.alerts[0].title, "Go weekly allowance used up")
        notified = result.notified

        // A reset window re-arms the thresholds.
        result = AllowanceAlerts.evaluate(snapshot: snapshot(weeklyPercent: 85, reset: 2000), notified: notified)
        XCTAssertEqual(result.alerts.count, 1)
        XCTAssertTrue(result.alerts[0].key.contains(":2000:80"))
        XCTAssertFalse(result.notified.contains { $0.contains(":1000:") }, "old window keys are pruned")
    }

    func testJumpAcrossThresholdsSendsSingleAlert() {
        let workspace = Workspace(id: "org_test", name: "Test", usageURL: nil)
        let go = GoLimits(
            rolling: GoMeter(percent: 0, limited: false, resetsAt: 100),
            weekly: GoMeter(percent: 96, limited: false, resetsAt: 1000),
            monthly: GoMeter(percent: 0, limited: false, resetsAt: 500)
        )
        let snapshot = Snapshot(
            workspace: workspace,
            account: nil,
            limits: Limits(workspace: workspace, go: go, budgets: []),
            rows: [],
            usageError: nil,
            fetchedAt: Date()
        )

        let result = AllowanceAlerts.evaluate(snapshot: snapshot, notified: [])
        XCTAssertEqual(result.alerts.count, 1)
        XCTAssertTrue(result.alerts[0].key.hasSuffix(":90"))
        XCTAssertEqual(result.alerts[0].title, "Go weekly allowance at 96%")
        XCTAssertTrue(result.notified.contains { $0.hasSuffix(":80") })
        XCTAssertTrue(result.notified.contains { $0.hasSuffix(":90") })

        let again = AllowanceAlerts.evaluate(snapshot: snapshot, notified: result.notified)
        XCTAssertTrue(again.alerts.isEmpty)
    }

    func testBudgetReachedAlertOnce() {
        let workspace = Workspace(id: "org_test", name: "Test", usageURL: nil)

        func snapshot(spent: Double, reset: Double) -> Snapshot {
            let budget = Budget(id: "monthly", limit: 50, spent: spent, resetsAt: reset)
            return Snapshot(
                workspace: workspace,
                account: nil,
                limits: Limits(workspace: workspace, go: nil, budgets: [budget]),
                rows: [],
                usageError: nil,
                fetchedAt: Date()
            )
        }

        var result = AllowanceAlerts.evaluate(snapshot: snapshot(spent: 46.91, reset: 9000), notified: [])
        XCTAssertTrue(result.alerts.isEmpty)

        result = AllowanceAlerts.evaluate(snapshot: snapshot(spent: 50.01, reset: 9000), notified: result.notified)
        XCTAssertEqual(result.alerts.count, 1)
        XCTAssertEqual(result.alerts[0].title, "Budget reached: monthly")
        XCTAssertTrue(result.alerts[0].body.contains("$50.01 of $50.00"))
        XCTAssertTrue(result.alerts[0].key.hasSuffix(":limit"))

        let repeatResult = AllowanceAlerts.evaluate(snapshot: snapshot(spent: 55, reset: 9000), notified: result.notified)
        XCTAssertTrue(repeatResult.alerts.isEmpty)

        let nextWindow = AllowanceAlerts.evaluate(snapshot: snapshot(spent: 51, reset: 9500), notified: result.notified)
        XCTAssertEqual(nextWindow.alerts.count, 1)
    }

    func testNoLimitsKeepsNotifiedState() {
        let workspace = Workspace(id: "org_test", name: "Test", usageURL: nil)
        let snapshot = Snapshot(
            workspace: workspace,
            account: nil,
            limits: nil,
            rows: [],
            usageError: "offline",
            fetchedAt: Date()
        )
        let existing: Set<String> = ["go:weekly:1000:80"]
        let result = AllowanceAlerts.evaluate(snapshot: snapshot, notified: existing)
        XCTAssertTrue(result.alerts.isEmpty)
        XCTAssertEqual(result.notified, existing)
    }

    // MARK: - Menu bar selection

    func testMenuBarMoneyAndGoPercent() {
        let workspace = Workspace(id: "org_test", name: "Test", usageURL: nil)
        let go = GoLimits(
            rolling: GoMeter(percent: 4, limited: false, resetsAt: 100),
            weekly: GoMeter(percent: 22, limited: false, resetsAt: 200),
            monthly: GoMeter(percent: 52, limited: false, resetsAt: 300)
        )
        let rows = [
            row(day: Snapshot.utcDay(offset: 0), model: "a", requests: 1, cost: 0.10),
            row(day: Snapshot.utcDay(offset: -3), model: "a", requests: 2, cost: 0.20),
            row(day: Snapshot.utcDay(offset: -10), model: "a", requests: 4, cost: 0.30)
        ]
        let snapshot = Snapshot(
            workspace: workspace,
            account: nil,
            limits: Limits(workspace: workspace, go: go, budgets: []),
            rows: rows,
            usageError: nil,
            fetchedAt: Date()
        )

        XCTAssertEqual(MenuBarValue.text(snapshot: snapshot, isLoading: false, period: "today", unit: "usd"), "$0.100")
        XCTAssertEqual(MenuBarValue.text(snapshot: snapshot, isLoading: false, period: "7d", unit: "usd"), "$0.300")
        XCTAssertEqual(MenuBarValue.text(snapshot: snapshot, isLoading: false, period: "30d", unit: "usd"), "$0.600")

        XCTAssertEqual(MenuBarValue.text(snapshot: snapshot, isLoading: false, period: "today", unit: "percent"), "4%")
        XCTAssertEqual(MenuBarValue.text(snapshot: snapshot, isLoading: false, period: "7d", unit: "percent"), "22%")
        XCTAssertEqual(MenuBarValue.text(snapshot: snapshot, isLoading: false, period: "30d", unit: "percent"), "52%")

        XCTAssertEqual(MenuBarValue.ringProgress(snapshot: snapshot, period: "today"), 0.04)
        XCTAssertEqual(MenuBarValue.ringProgress(snapshot: snapshot, period: "7d"), 0.22)
        XCTAssertEqual(MenuBarValue.ringProgress(snapshot: snapshot, period: "30d"), 0.52)
    }

    func testBudgetsTakePrecedenceAndFallBackToGo() {
        let workspace = Workspace(id: "org_test", name: "Test", usageURL: nil)
        let go = GoLimits(
            rolling: GoMeter(percent: 4, limited: false, resetsAt: 100),
            weekly: GoMeter(percent: 22, limited: false, resetsAt: 200),
            monthly: GoMeter(percent: 52, limited: false, resetsAt: 300)
        )
        let budgets = [
            Budget(id: "daily-limit", limit: 10, spent: 2, resetsAt: nil),
            Budget(id: "Weekly Budget", limit: 40, spent: 10, resetsAt: nil),
            Budget(id: "monthly", limit: 50, spent: 30, resetsAt: nil),
            Budget(id: "monthly-extra", limit: 100, spent: 99, resetsAt: nil)
        ]
        let snapshot = Snapshot(
            workspace: workspace,
            account: nil,
            limits: Limits(workspace: workspace, go: go, budgets: budgets),
            rows: [],
            usageError: nil,
            fetchedAt: Date()
        )

        XCTAssertEqual(MenuBarValue.percent(snapshot: snapshot, period: "today"), 20)
        XCTAssertEqual(MenuBarValue.percent(snapshot: snapshot, period: "7d"), 25)
        XCTAssertEqual(MenuBarValue.percent(snapshot: snapshot, period: "30d"), 60)
        XCTAssertEqual(MenuBarValue.text(snapshot: snapshot, isLoading: false, period: "30d", unit: "percent"), "60%")
        XCTAssertEqual(MenuBarValue.ringProgress(snapshot: snapshot, period: "30d"), 0.60)
    }

    func testPercentFallsBackWhenNoMatchingBudgetOrMissingLimits() {
        let workspace = Workspace(id: "org_test", name: "Test", usageURL: nil)
        let go = GoLimits(
            rolling: GoMeter(percent: 4, limited: false, resetsAt: 100),
            weekly: GoMeter(percent: 22, limited: false, resetsAt: 200),
            monthly: GoMeter(percent: 52, limited: false, resetsAt: 300)
        )
        let onlyMonthlyBudget = [
            Budget(id: "monthly", limit: 50, spent: 25, resetsAt: 300)
        ]
        let withPartialBudget = Snapshot(
            workspace: workspace,
            account: nil,
            limits: Limits(workspace: workspace, go: go, budgets: onlyMonthlyBudget),
            rows: [],
            usageError: nil,
            fetchedAt: Date()
        )
        XCTAssertEqual(MenuBarValue.percent(snapshot: withPartialBudget, period: "today"), 4)
        XCTAssertEqual(MenuBarValue.percent(snapshot: withPartialBudget, period: "7d"), 22)
        XCTAssertEqual(MenuBarValue.percent(snapshot: withPartialBudget, period: "30d"), 50)

        let zeroLimitBudget = Snapshot(
            workspace: workspace,
            account: nil,
            limits: Limits(workspace: workspace, go: go, budgets: [Budget(id: "monthly", limit: 0, spent: 10, resetsAt: nil)]),
            rows: [],
            usageError: nil,
            fetchedAt: Date()
        )
        XCTAssertEqual(MenuBarValue.percent(snapshot: zeroLimitBudget, period: "30d"), 52)

        let noLimits = Snapshot(
            workspace: workspace,
            account: nil,
            limits: nil,
            rows: [],
            usageError: nil,
            fetchedAt: Date()
        )
        XCTAssertEqual(MenuBarValue.text(snapshot: noLimits, isLoading: false, period: "30d", unit: "percent"), "—")
        XCTAssertNil(MenuBarValue.ringProgress(snapshot: noLimits, period: "30d"))
    }

    func testMenuBarPlaceholdersAndUsageErrors() {
        XCTAssertEqual(MenuBarValue.text(snapshot: nil, isLoading: true, period: "7d", unit: "usd"), "…")
        XCTAssertEqual(MenuBarValue.text(snapshot: nil, isLoading: false, period: "7d", unit: "usd"), "OpenCode")

        let workspace = Workspace(id: "org_test", name: "Acme", usageURL: nil)
        let errored = Snapshot(
            workspace: workspace,
            account: nil,
            limits: nil,
            rows: [],
            usageError: "offline",
            fetchedAt: Date()
        )
        XCTAssertEqual(MenuBarValue.text(snapshot: errored, isLoading: false, period: "7d", unit: "usd"), "Acme")
        XCTAssertEqual(MenuBarValue.text(snapshot: errored, isLoading: false, period: "30d", unit: "percent"), "Acme")

        let unnamed = Snapshot(
            workspace: Workspace(id: "org_test", name: nil, usageURL: nil),
            account: nil,
            limits: nil,
            rows: [],
            usageError: "offline",
            fetchedAt: Date()
        )
        XCTAssertEqual(MenuBarValue.text(snapshot: unnamed, isLoading: false, period: "7d", unit: "usd"), "OpenCode")
    }

    func testBudgetPeriodInferredFromResetTime() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func ms(_ interval: TimeInterval) -> Double { (now.timeIntervalSince1970 + interval) * 1000 }
        let budgets = [
            Budget(id: "groceries", limit: 10, spent: 5, resetsAt: ms(12 * 3600)),
            Budget(id: "travel", limit: 100, spent: 20, resetsAt: ms(3 * 86_400)),
            Budget(id: "rent", limit: 1000, spent: 200, resetsAt: ms(20 * 86_400)),
            Budget(id: "custom-zero", limit: 10, spent: 5, resetsAt: ms(2 * 3600)),
            Budget(id: "no-reset", limit: 10, spent: 5, resetsAt: nil),
            Budget(id: "expired", limit: 10, spent: 5, resetsAt: ms(-3600))
        ]

        XCTAssertEqual(MenuBarValue.matchingBudget(period: "today", in: budgets, now: now)?.id, "groceries")
        XCTAssertEqual(MenuBarValue.matchingBudget(period: "7d", in: budgets, now: now)?.id, "travel")
        XCTAssertEqual(MenuBarValue.matchingBudget(period: "30d", in: budgets, now: now)?.id, "rent")

        let zeroLimit = [Budget(id: "groceries", limit: 0, spent: 5, resetsAt: ms(12 * 3600))]
        XCTAssertNil(MenuBarValue.matchingBudget(period: "today", in: zeroLimit, now: now))

        let unknown = [
            Budget(id: "no-reset", limit: 10, spent: 5, resetsAt: nil),
            Budget(id: "expired", limit: 10, spent: 5, resetsAt: ms(-3600))
        ]
        XCTAssertNil(MenuBarValue.matchingBudget(period: "today", in: unknown, now: now))
    }

    func testNamedBudgetIdTakesPrecedenceOverResetTime() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let soonReset = (now.timeIntervalSince1970 + 2 * 3600) * 1000
        let budgets = [
            Budget(id: "monthly", limit: 50, spent: 25, resetsAt: soonReset)
        ]
        XCTAssertEqual(MenuBarValue.matchingBudget(period: "30d", in: budgets, now: now)?.id, "monthly")
        XCTAssertNil(MenuBarValue.matchingBudget(period: "today", in: budgets, now: now), "a named monthly budget does not become a daily budget from resetsAt")
    }

    func testCustomAlertThresholds() {
        XCTAssertEqual(AllowanceAlerts.parseThresholds(" 90%, 50, 90, 0, 150, abc "), [50, 90])
        XCTAssertEqual(AllowanceAlerts.parseThresholds("80 95;100"), [80, 95, 100])
        XCTAssertEqual(AllowanceAlerts.parseThresholds(""), [])
        XCTAssertEqual(AllowanceAlerts.parseThresholds(nil), [])

        let workspace = Workspace(id: "org_test", name: "Test", usageURL: nil)
        let go = GoLimits(
            rolling: GoMeter(percent: 55, limited: false, resetsAt: 100),
            weekly: GoMeter(percent: 60, limited: false, resetsAt: 1000),
            monthly: GoMeter(percent: 0, limited: false, resetsAt: 500)
        )
        let snapshot = Snapshot(
            workspace: workspace,
            account: nil,
            limits: Limits(workspace: workspace, go: go, budgets: []),
            rows: [],
            usageError: nil,
            fetchedAt: Date()
        )
        let result = AllowanceAlerts.evaluate(snapshot: snapshot, notified: [], thresholds: [50, 75])
        XCTAssertEqual(result.alerts.count, 2)
        XCTAssertTrue(result.alerts.allSatisfy { $0.key.hasSuffix(":50") })
    }

    // MARK: - Credential expiry

    func testCredentialExpiry() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let expired = Credential(token: "t", metadata: [:], expiresAt: now.addingTimeInterval(-1))
        let valid = Credential(token: "t", metadata: [:], expiresAt: now.addingTimeInterval(60))
        let unknown = Credential(token: "t", metadata: [:])

        XCTAssertTrue(expired.isExpired(at: now))
        XCTAssertFalse(valid.isExpired(at: now))
        XCTAssertFalse(unknown.isExpired(at: now))
        XCTAssertTrue(expired.isExpired(at: now.addingTimeInterval(1)))
        XCTAssertFalse(valid.isExpired(at: now.addingTimeInterval(59)))
    }

    // MARK: - Version & persistence

    func testVersionComparison() {
        XCTAssertTrue(Version.isNewer("v1.1.0", than: "1.0.0"))
        XCTAssertTrue(Version.isNewer("1.10.0", than: "1.9.9"))
        XCTAssertTrue(Version.isNewer("1.2", than: "1.2.0") == false)
        XCTAssertTrue(Version.isNewer("2", than: "1.9.9"))
        XCTAssertFalse(Version.isNewer("1.1.0", than: "1.1.0"))
        XCTAssertFalse(Version.isNewer("v1.0.9", than: "1.1.0"))
        XCTAssertFalse(Version.isNewer("not-a-version", than: "1.0.0"))
    }

    func testSnapshotCodableRoundTrip() throws {
        let workspace = Workspace(id: "org_test", name: "Test", usageURL: "https://opencode.ai/console/org_test")
        let go = GoLimits(
            rolling: GoMeter(percent: 1, limited: false, resetsAt: 100),
            weekly: GoMeter(percent: 22, limited: false, resetsAt: 200),
            monthly: GoMeter(percent: 52, limited: true, resetsAt: 300)
        )
        let budget = Budget(id: "monthly", limit: 50, spent: 26, resetsAt: 300)
        let snapshot = Snapshot(
            workspace: workspace,
            account: Account(id: "usr_1", email: "person@example.com", role: "owner"),
            limits: Limits(workspace: workspace, go: go, budgets: [budget]),
            rows: [row(day: "2026-01-01", model: "m", requests: 2, cost: 0.5, input: 10, output: 20, cacheRead: 30, cacheWrite: 40)],
            usageError: nil,
            fetchedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )

        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(Snapshot.self, from: data)

        XCTAssertEqual(decoded.workspace.id, "org_test")
        XCTAssertEqual(decoded.account?.email, "person@example.com")
        XCTAssertEqual(decoded.limits?.go?.monthly.percent, 52)
        XCTAssertEqual(decoded.limits?.go?.monthly.limited, true)
        XCTAssertEqual(decoded.limits?.budgets.first?.percent, 52)
        XCTAssertEqual(decoded.rows.count, 1)
        XCTAssertEqual(decoded.rows[0].cacheWrite, 40)
        XCTAssertEqual(decoded.rows[0].cost, 0.5, accuracy: 0.0001)
        XCTAssertEqual(decoded.fetchedAt.timeIntervalSince1970, 1_800_000_000, accuracy: 0.001)
    }

    private func row(
        day: String,
        model: String,
        requests: Int,
        cost: Double,
        input: Int = 0,
        output: Int = 0,
        cacheRead: Int = 0,
        cacheWrite: Int = 0
    ) -> UsageRow {
        UsageRow(
            day: day,
            provider: "opencode",
            model: model,
            requests: requests,
            input: input,
            output: output,
            cacheRead: cacheRead,
            cacheWrite: cacheWrite,
            cost: cost
        )
    }
}
