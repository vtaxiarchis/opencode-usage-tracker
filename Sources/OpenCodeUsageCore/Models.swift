import Foundation

// MARK: - Console API

public struct Workspace: Codable {
    public let id: String
    public let name: String?
    public let usageURL: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case usageURL
    }

    public init(id: String, name: String?, usageURL: String?) {
        self.id = id
        self.name = name
        self.usageURL = usageURL
    }
}

public struct Account: Codable {
    public let id: String?
    public let email: String?
    public let role: String?

    public init(id: String?, email: String?, role: String?) {
        self.id = id
        self.email = email
        self.role = role
    }
}

public struct MeResponse: Decodable {
    public struct Credential: Decodable {
        public struct User: Decodable {
            public let id: String?
            public let email: String?
        }

        public let user: User?
    }

    public let workspace: Workspace?
    public let credential: Credential?
    public let effectiveRole: String?

    enum CodingKeys: String, CodingKey {
        case workspace
        case credential
        case effectiveRole = "effective_role"
    }
}

// MARK: - Local usage limits

public struct GoMeter: Codable {
    public let percent: Double
    public let limited: Bool
    public let resetsAt: Double?

    public init(percent: Double, limited: Bool, resetsAt: Double?) {
        self.percent = percent
        self.limited = limited
        self.resetsAt = resetsAt
    }
}

public struct GoLimits: Codable {
    public let rolling: GoMeter
    public let weekly: GoMeter
    public let monthly: GoMeter

    public init(rolling: GoMeter, weekly: GoMeter, monthly: GoMeter) {
        self.rolling = rolling
        self.weekly = weekly
        self.monthly = monthly
    }
}

public struct Budget: Codable, Identifiable {
    public let id: String
    public let limit: Double
    public let spent: Double
    public let resetsAt: Double?

    public init(id: String, limit: Double, spent: Double, resetsAt: Double?) {
        self.id = id
        self.limit = limit
        self.spent = spent
        self.resetsAt = resetsAt
    }

    /// Fraction of the budget used, as a percentage (can exceed 100).
    public var percent: Double {
        limit > 0 ? spent / limit * 100 : 0
    }
}

public struct Limits: Codable {
    public let workspace: Workspace
    public let go: GoLimits?
    public let budgets: [Budget]

    public init(workspace: Workspace, go: GoLimits?, budgets: [Budget]) {
        self.workspace = workspace
        self.go = go
        self.budgets = budgets
    }
}

public struct LimitsEnvelope: Decodable {
    public let data: Limits?
}

// MARK: - Usage

public struct UsageRow: Codable {
    public let day: String
    public let userType: String
    public let userID: String
    public let userName: String
    public let provider: String
    public let model: String
    public let requests: Int
    public let input: Int
    public let output: Int
    public let cacheRead: Int
    public let cacheWrite: Int
    public let cost: Double

    public init(
        day: String,
        userType: String = "",
        userID: String = "",
        userName: String = "",
        provider: String,
        model: String,
        requests: Int,
        input: Int,
        output: Int,
        cacheRead: Int,
        cacheWrite: Int,
        cost: Double
    ) {
        self.day = day
        self.userType = userType
        self.userID = userID
        self.userName = userName
        self.provider = provider
        self.model = model
        self.requests = requests
        self.input = input
        self.output = output
        self.cacheRead = cacheRead
        self.cacheWrite = cacheWrite
        self.cost = cost
    }
}

public struct Totals {
    public var requests = 0
    public var input = 0
    public var output = 0
    public var cacheRead = 0
    public var cacheWrite = 0
    public var cost = 0.0

    public init() {}

    public var tokens: Int { input + output + cacheRead + cacheWrite }

    public static func sum(_ rows: [UsageRow]) -> Totals {
        var totals = Totals()
        for row in rows {
            totals.requests += row.requests
            totals.input += row.input
            totals.output += row.output
            totals.cacheRead += row.cacheRead
            totals.cacheWrite += row.cacheWrite
            totals.cost += row.cost
        }
        return totals
    }
}

public struct ModelUsage: Identifiable {
    public let id: String
    public let model: String
    public let provider: String
    public let totals: Totals
}

public struct Snapshot: Codable {
    public let workspace: Workspace
    public let account: Account?
    public let limits: Limits?
    public let rows: [UsageRow]
    public let usageError: String?
    public let fetchedAt: Date

    public init(
        workspace: Workspace,
        account: Account?,
        limits: Limits?,
        rows: [UsageRow],
        usageError: String?,
        fetchedAt: Date
    ) {
        self.workspace = workspace
        self.account = account
        self.limits = limits
        self.rows = rows
        self.usageError = usageError
        self.fetchedAt = fetchedAt
    }

    public var today: Totals { totals(lastDays: 1) }
    public var last7: Totals { totals(lastDays: 7) }
    public var last30: Totals { totals(lastDays: 30) }

    public var topModels: [ModelUsage] {
        let grouped = Dictionary(grouping: rows) { "\($0.provider)/\($0.model)" }
        return grouped.map { key, group in
            let first = group[0]
            return ModelUsage(id: key, model: first.model, provider: first.provider, totals: .sum(group))
        }
        .sorted { left, right in
            left.totals.cost == right.totals.cost
                ? left.totals.requests > right.totals.requests
                : left.totals.cost > right.totals.cost
        }
    }

    private func totals(lastDays days: Int) -> Totals {
        let cutoff = Self.utcDay(offset: -(days - 1))
        return .sum(rows.filter { $0.day >= cutoff })
    }

    public static func utcDay(offset days: Int, from date: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let day = calendar.date(byAdding: .day, value: days, to: date) ?? date
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: day)
    }
}

// MARK: - Formatting

public enum Format {
    public static func usd(_ value: Double) -> String {
        guard value.isFinite, value != 0 else { return "$0.00" }
        if abs(value) < 0.01 { return String(format: "$%.4f", value) }
        if abs(value) < 1 { return String(format: "$%.3f", value) }
        return String(format: "$%.2f", value)
    }

    public static func tokens(_ value: Int) -> String {
        let double = Double(value)
        if double >= 1_000_000_000 { return trim(double / 1_000_000_000) + "B" }
        if double >= 1_000_000 { return trim(double / 1_000_000) + "M" }
        if double >= 1_000 { return trim(double / 1_000) + "k" }
        return String(value)
    }

    public static func int(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    private static func trim(_ value: Double) -> String {
        let text = String(format: "%.1f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }
}
