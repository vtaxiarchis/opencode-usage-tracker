import Foundation

// MARK: - Console API

struct Workspace: Decodable {
    let id: String
    let name: String?
    let usageURL: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case usageURL
    }
}

struct Account {
    let id: String?
    let email: String?
    let role: String?
}

struct MeResponse: Decodable {
    struct Credential: Decodable {
        struct User: Decodable {
            let id: String?
            let email: String?
        }

        let user: User?
    }

    let workspace: Workspace?
    let credential: Credential?
    let effectiveRole: String?

    enum CodingKeys: String, CodingKey {
        case workspace
        case credential
        case effectiveRole = "effective_role"
    }
}

// MARK: - Local usage limits

struct GoMeter: Decodable {
    let percent: Double
    let limited: Bool
    let resetsAt: Double?
}

struct GoLimits: Decodable {
    let rolling: GoMeter
    let weekly: GoMeter
    let monthly: GoMeter
}

struct Budget: Decodable, Identifiable {
    let id: String
    let limit: Double
    let spent: Double
    let resetsAt: Double?
}

struct Limits: Decodable {
    let workspace: Workspace
    let go: GoLimits?
    let budgets: [Budget]
}

struct LimitsEnvelope: Decodable {
    let data: Limits?
}

// MARK: - Usage

struct UsageRow {
    let day: String
    let userType: String
    let userID: String
    let userName: String
    let provider: String
    let model: String
    let requests: Int
    let input: Int
    let output: Int
    let cacheRead: Int
    let cacheWrite: Int
    let cost: Double
}

struct Totals {
    var requests = 0
    var input = 0
    var output = 0
    var cacheRead = 0
    var cacheWrite = 0
    var cost = 0.0

    var tokens: Int { input + output + cacheRead + cacheWrite }

    static func sum(_ rows: [UsageRow]) -> Totals {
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

struct ModelUsage: Identifiable {
    let id: String
    let model: String
    let provider: String
    let totals: Totals
}

struct Snapshot {
    let workspace: Workspace
    let account: Account?
    let limits: Limits?
    let rows: [UsageRow]
    let usageError: String?
    let fetchedAt: Date

    var today: Totals { totals(lastDays: 1) }
    var last7: Totals { totals(lastDays: 7) }
    var last30: Totals { totals(lastDays: 30) }

    var topModels: [ModelUsage] {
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

    static func utcDay(offset days: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let date = calendar.date(byAdding: .day, value: days, to: Date()) ?? Date()
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

// MARK: - Formatting

enum Format {
    static func usd(_ value: Double) -> String {
        guard value.isFinite, value != 0 else { return "$0.00" }
        if abs(value) < 0.01 { return String(format: "$%.4f", value) }
        if abs(value) < 1 { return String(format: "$%.3f", value) }
        return String(format: "$%.2f", value)
    }

    static func tokens(_ value: Int) -> String {
        let double = Double(value)
        if double >= 1_000_000_000 { return trim(double / 1_000_000_000) + "B" }
        if double >= 1_000_000 { return trim(double / 1_000_000) + "M" }
        if double >= 1_000 { return trim(double / 1_000) + "k" }
        return String(value)
    }

    static func int(_ value: Int) -> String {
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
