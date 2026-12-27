import Foundation
import OpenCodeUsageCore

struct AvailableUpdate: Equatable, Identifiable {
    let tagName: String
    let url: URL

    var id: String { tagName }
}

enum UpdateCheckState: Equatable {
    case idle
    case checking
    case upToDate
    case failed
}

enum UpdateSetting {
    static let lastCheckKey = "lastUpdateCheck"
    static let availableTagKey = "availableUpdateTag"
    static let availableURLKey = "availableUpdateURL"
    static let notifiedTagKey = "updateNotifiedTag"
    static let notificationKey = "updateNotifications"
}

/// Checks GitHub Releases for a version newer than the running bundle. A full
/// Sparkle-style updater is deliberately avoided: it needs notarization and
/// would conflict with Homebrew-managed installs.
enum UpdateChecker {
    struct Release: Decodable {
        let tagName: String
        let htmlUrl: String

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlUrl = "html_url"
        }
    }

    static let repo = "vtaxiarchis/opencode-usage-tracker"

    static func currentVersion() -> String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    static func fetchLatest() async throws -> Release {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("opencode-usage-menubar", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(Release.self, from: data)
    }

    static func availableUpdate(
        from release: Release,
        currentVersion: String = currentVersion()
    ) -> AvailableUpdate? {
        guard Version.isNewer(release.tagName, than: currentVersion),
              let url = URL(string: release.htmlUrl) else { return nil }
        return AvailableUpdate(tagName: release.tagName, url: url)
    }

    /// The update found on an earlier launch, still valid for this version.
    static func cachedUpdate(currentVersion: String = currentVersion()) -> AvailableUpdate? {
        let defaults = UserDefaults.standard
        guard let tag = defaults.string(forKey: UpdateSetting.availableTagKey),
              let urlString = defaults.string(forKey: UpdateSetting.availableURLKey),
              Version.isNewer(tag, than: currentVersion),
              let url = URL(string: urlString) else { return nil }
        return AvailableUpdate(tagName: tag, url: url)
    }

    static func storeUpdate(_ update: AvailableUpdate?) {
        let defaults = UserDefaults.standard
        if let update {
            defaults.set(update.tagName, forKey: UpdateSetting.availableTagKey)
            defaults.set(update.url.absoluteString, forKey: UpdateSetting.availableURLKey)
        } else {
            defaults.removeObject(forKey: UpdateSetting.availableTagKey)
            defaults.removeObject(forKey: UpdateSetting.availableURLKey)
        }
    }
}
