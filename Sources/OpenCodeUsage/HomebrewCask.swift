import Foundation

enum HomebrewUpgradeState: Equatable {
    case idle
    case running
    case succeeded
    case failed(String)
}

/// Homebrew cask detection and in-place upgrade support.
enum HomebrewCask {
    static let caskToken = "opencode-usage-tracker"

    static var brewURL: URL? {
        let candidates = [
            "/opt/homebrew/bin/brew",
            "/usr/local/bin/brew"
        ]
        return candidates
            .map { URL(fileURLWithPath: $0) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private static func run(_ arguments: [String]) async -> (status: Int32, output: String) {
        guard let brewURL else {
            return (127, "Homebrew is not installed.")
        }

        return await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = brewURL
            process.arguments = arguments

            var environment = ProcessInfo.processInfo.environment
            let existingPath = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + existingPath
            environment["HOMEBREW_NO_COLOR"] = "1"
            process.environment = environment

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            do {
                try process.run()
            } catch {
                return (1, error.localizedDescription)
            }

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let output = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return (process.terminationStatus, output)
        }.value
    }

    static func installedVersion() async -> String? {
        let result = await run(["list", "--cask", "--versions", caskToken])
        guard result.status == 0 else { return nil }
        let parts = result.output.split(whereSeparator: \.isWhitespace)
        guard parts.count >= 2 else { return nil }
        return String(parts[1])
    }

    static func isInstalled() async -> Bool {
        await installedVersion() != nil
    }

    static func upgrade() async -> Result<Void, HomebrewUpgradeError> {
        let result = await run(["upgrade", "--cask", caskToken])
        if result.status == 0 {
            return .success(())
        }
        let lines = result.output
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if let message = lines.last {
            let short = message.count > 180 ? String(message.prefix(180)) + "…" : message
            return .failure(HomebrewUpgradeError(message: short))
        }
        return .failure(HomebrewUpgradeError(message: "brew exited with status \(result.status)"))
    }
}

struct HomebrewUpgradeError: Error {
    let message: String
}
