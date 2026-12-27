import Foundation

public enum UsageError: LocalizedError {
    case notSignedIn(String)
    case http(Int, String)
    case network(String)
    case parse(String)

    public var errorDescription: String? {
        switch self {
        case .notSignedIn(let message):
            return message
        case .http(let status, let detail):
            return detail.isEmpty ? "OpenCode Console returned HTTP \(status)." : detail
        case .network(let message):
            return message
        case .parse(let message):
            return message
        }
    }
}

public struct Credential {
    public let token: String
    public let metadata: [String: String]
    public let expiresAt: Date?

    public init(token: String, metadata: [String: String], expiresAt: Date? = nil) {
        self.token = token
        self.metadata = metadata
        self.expiresAt = expiresAt
    }

    public func isExpired(at date: Date = Date()) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt <= date
    }
}

public enum OpenCodeClient {
    private static let consoleAPI = URL(string: "https://opencode.ai/console/api/v2")!

    public static let expiredSignInMessage = "Your OpenCode sign-in expired. Open OpenCode to refresh it, or run `opencode auth login` → OpenCode, then reload."

    public static func loadSnapshot(range: String = "30d") async throws -> Snapshot {
        let credential: Credential?
        var credentialError: String?
        do {
            credential = try loadCredential()
        } catch {
            credential = nil
            credentialError = error.localizedDescription
        }

        let expired = credential?.isExpired() ?? false

        async let meResult: MeResponse? = {
            guard let credential, !expired else { return nil }
            return try? await fetchMe(credential.token)
        }()
        async let limitsResult = fetchLimits()

        var rows: [UsageRow] = []
        var usageError: String?

        if let credential {
            if expired {
                usageError = expiredSignInMessage
            } else {
                do {
                    rows = try await fetchUsage(credential.token, range: range)
                } catch {
                    if case UsageError.http(401, _) = error {
                        usageError = expiredSignInMessage
                    } else {
                        usageError = error.localizedDescription
                    }
                }
            }
        } else {
            usageError = credentialError ?? "No OpenCode account credential was found. Sign in with `opencode auth login` → OpenCode."
        }

        let me = await meResult
        let limits = await limitsResult

        // Even without a valid token, cached credential metadata still tells us
        // which workspace/account the panel belongs to.
        let metadataWorkspace: Workspace? = credential.flatMap { credential in
            guard let id = credential.metadata["orgID"], !id.isEmpty else { return nil }
            return Workspace(
                id: id,
                name: credential.metadata["orgName"],
                usageURL: "https://opencode.ai/console/\(id)/activity/overview"
            )
        }

        guard let workspace = limits?.workspace ?? me?.workspace ?? metadataWorkspace else {
            if let usageError {
                throw UsageError.notSignedIn(usageError)
            }
            throw UsageError.notSignedIn("Not signed in to OpenCode. Run `opencode auth login` and choose OpenCode.")
        }

        let account = Account(
            id: me?.credential?.user?.id ?? credential?.metadata["accountID"],
            email: me?.credential?.user?.email ?? credential?.metadata["email"],
            role: me?.effectiveRole
        )

        if usageError == nil, me == nil, limits == nil, rows.isEmpty, credential == nil {
            usageError = "OpenCode Console returned no data."
        }

        return Snapshot(
            workspace: workspace,
            account: account,
            limits: limits,
            rows: rows,
            usageError: usageError,
            fetchedAt: Date()
        )
    }

    // MARK: - Credential

    public static func loadCredential() throws -> Credential {
        if let key = ProcessInfo.processInfo.environment["OPENCODE_API_KEY"], !key.isEmpty {
            return Credential(token: key, metadata: [:])
        }

        let database = ("~/.local/share/opencode/opencode.db" as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: database) else {
            throw UsageError.notSignedIn("OpenCode has not been signed in on this Mac yet.")
        }

        let sql = "select value from credential where integration_id='opencode' and active=1 order by time_updated desc limit 1;"
        let output = try runSQLite(database: database, sql: sql)
        guard !output.isEmpty,
              let data = output.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = object["access"] as? String,
              !access.isEmpty
        else {
            throw UsageError.notSignedIn("No active OpenCode account credential was found. Sign in with `opencode auth login` → OpenCode.")
        }

        var metadata: [String: String] = [:]
        if let raw = object["metadata"] as? [String: Any] {
            for (key, value) in raw {
                if let value = value as? String { metadata[key] = value }
            }
        }

        var expiresAt: Date?
        let rawExpiry: Double?
        if let ms = object["expires"] as? Double {
            rawExpiry = ms
        } else if let text = object["expires"] as? String {
            rawExpiry = Double(text)
        } else {
            rawExpiry = nil
        }
        if let rawExpiry, rawExpiry > 0 {
            let seconds = rawExpiry > 100_000_000_000 ? rawExpiry / 1000 : rawExpiry
            expiresAt = Date(timeIntervalSince1970: seconds)
        }

        return Credential(token: access, metadata: metadata, expiresAt: expiresAt)
    }

    private static func runSQLite(database: String, sql: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        process.arguments = ["-readonly", "-cmd", ".timeout 3000", database, sql]

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            throw UsageError.notSignedIn("Could not read the OpenCode account database: \(error.localizedDescription)")
        }

        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        let errorOutput = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let message = String(data: errorOutput, encoding: .utf8) ?? ""
            throw UsageError.notSignedIn("Could not read the OpenCode account database. \(message.trimmingCharacters(in: .whitespacesAndNewlines))")
        }

        return String(data: output, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    // MARK: - Console API

    public static func fetchMe(_ token: String) async throws -> MeResponse {
        let data = try await get(token, path: "/me", accept: "application/json")
        return try JSONDecoder().decode(MeResponse.self, from: data)
    }

    public static func fetchUsage(_ token: String, range: String) async throws -> [UsageRow] {
        let data = try await get(token, path: "/usage/export?range=\(range)", accept: "text/csv")
        let text = String(data: data, encoding: .utf8) ?? ""
        return parseUsageCSV(text)
    }

    private static func get(_ token: String, path: String, accept: String) async throws -> Data {
        guard let url = URL(string: consoleAPI.absoluteString + path) else {
            throw UsageError.parse("Invalid Console API URL.")
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("opencode-usage-menubar", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw UsageError.network("Could not reach OpenCode Console: \(error.localizedDescription)")
        }

        guard let http = response as? HTTPURLResponse else {
            throw UsageError.network("OpenCode Console returned an invalid response.")
        }

        guard (200..<300).contains(http.statusCode) else {
            throw mapFailure(status: http.statusCode, data: data)
        }

        return data
    }

    private static func mapFailure(status: Int, data: Data) -> UsageError {
        struct Envelope: Decodable {
            struct Body: Decodable {
                let code: String?
                let message: String?
                let hint: String?
            }
            let error: Body?
        }

        let envelope = try? JSONDecoder().decode(Envelope.self, from: data)
        let detail = [envelope?.error?.message, envelope?.error?.hint].compactMap { $0 }.joined(separator: " ")
        let code = envelope?.error?.code.map { " (\($0))" } ?? ""

        switch status {
        case 401:
            return .http(401, "OpenCode rejected the sign-in token. Open OpenCode to refresh your sign-in, or run `opencode auth login` → OpenCode, then reload.")
        case 403:
            return .http(403, detail.isEmpty ? "This account cannot read workspace usage. Usage export needs an owner or admin." : detail)
        case 429:
            return .http(429, "OpenCode Console rate limited the request. Try again shortly.")
        case 503:
            return .http(503, "OpenCode Console usage totals are not ready yet. Try again shortly.")
        default:
            let message = detail.isEmpty ? "" : " \(detail)"
            return .http(status, "OpenCode Console request failed (HTTP \(status)\(code)).\(message)")
        }
    }

    // MARK: - Local usage limits

    public static func fetchLimits() async -> Limits? {
        let candidates = [
            "~/.local/state/opencode/service.json",
            "~/.config/opencode/service.json"
        ]

        for path in candidates {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            guard let data = try? Data(contentsOf: url),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let base = object["url"] as? String,
                  let endpoint = URL(string: base)?.appendingPathComponent("api/experimental/usage/limits")
            else {
                continue
            }

            var request = URLRequest(url: endpoint)
            request.timeoutInterval = 1.5
            if let password = object["password"] as? String, !password.isEmpty {
                let basic = Data("opencode:\(password)".utf8).base64EncodedString()
                request.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
            }

            guard let (body, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode)
            else {
                continue
            }

            if let envelope = try? JSONDecoder().decode(LimitsEnvelope.self, from: body) {
                if let limits = envelope.data { return limits }
            }
        }

        return nil
    }

    // MARK: - CSV

    public static func parseUsageCSV(_ text: String) -> [UsageRow] {
        let table = parseCSV(text)
        guard let header = table.first else { return [] }

        let names = header.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var index: [String: Int] = [:]
        for (position, name) in names.enumerated() { index[name] = position }

        func cell(_ row: [String], _ name: String) -> String {
            guard let position = index[name], position < row.count else { return "" }
            return row[position]
        }

        func number(_ row: [String], _ name: String) -> Int {
            Int(Double(cell(row, name)) ?? 0)
        }

        func money(_ row: [String], _ name: String) -> Double {
            Double(cell(row, name)) ?? 0
        }

        var rows: [UsageRow] = []
        for line in table.dropFirst() {
            if line.isEmpty || line.allSatisfy({ $0.isEmpty }) { continue }
            rows.append(UsageRow(
                day: cell(line, "day"),
                userType: cell(line, "user_type"),
                userID: cell(line, "user_id"),
                userName: cell(line, "user_name"),
                provider: cell(line, "provider"),
                model: cell(line, "model"),
                requests: number(line, "requests"),
                input: number(line, "input_tokens"),
                output: number(line, "output_tokens"),
                cacheRead: number(line, "cache_read_tokens"),
                cacheWrite: number(line, "cache_write_5m_tokens") + number(line, "cache_write_1h_tokens"),
                cost: money(line, "cost_usd")
            ))
        }
        return rows
    }

    private static func parseCSV(_ text: String) -> [[String]] {
        // Swift treats CRLF as one Character, so normalize before scanning.
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        let characters = Array(normalized)
        var i = 0

        while i < characters.count {
            let char = characters[i]

            if quoted {
                if char == "\"" {
                    if i + 1 < characters.count, characters[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        quoted = false
                    }
                } else {
                    field.append(char)
                }
                i += 1
                continue
            }

            switch char {
            case "\"":
                quoted = true
            case ",":
                row.append(field)
                field = ""
            case "\n":
                row.append(field)
                field = ""
                rows.append(row)
                row = []
            case "\r":
                break
            default:
                field.append(char)
            }
            i += 1
        }

        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }

        return rows
    }
}
