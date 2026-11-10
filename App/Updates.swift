// Check GitHub releases for a newer build, download the .pkg, or open the releases page.
// The public API has no access to a private repository without a token; in that case
// the menu item opens the releases page in the browser.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum UpdateSettings {
    static let dailyKey = "updates.dailyCheckEnabled"
    static let lastCheckKey = "updates.lastCheckAt"

    static var dailyEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: dailyKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: dailyKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: dailyKey) }
    }

    static var lastCheck: Date? {
        get { UserDefaults.standard.object(forKey: lastCheckKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: lastCheckKey) }
    }
}

enum AppVersion {
    static var installed: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        let value = (short?.isEmpty == false ? short : build) ?? "0"
        return value
    }

    /// Period-separated numeric compare: 1.1.0.2 > 1.1.0.1 > 1.1.0
    static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let a = parts(lhs), b = parts(rhs)
        let n = max(a.count, b.count)
        for i in 0..<n {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x > y { return .orderedDescending }
            if x < y { return .orderedAscending }
        }
        return .orderedSame
    }

    static func parts(_ raw: String) -> [Int] {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            .split(separator: ".")
            .map { Int($0) ?? 0 }
    }

    static func normalize(_ raw: String) -> String {
        parts(raw).map(String.init).joined(separator: ".")
    }
}

struct GitHubRelease: Decodable {
    var tagName: String
    var name: String?
    var htmlURL: String
    var prerelease: Bool
    var draft: Bool
    var assets: [Asset]

    struct Asset: Decodable {
        var name: String
        var browserDownloadURL: String
        var size: Int

        enum CodingKeys: String, CodingKey {
            case name, size
            case browserDownloadURL = "browser_download_url"
        }
    }

    enum CodingKeys: String, CodingKey {
        case name, prerelease, draft, assets
        case tagName = "tag_name"
        case htmlURL = "html_url"
    }

    var version: String { AppVersion.normalize(tagName) }

    var pkgAsset: Asset? {
        let pkgs = assets.filter { $0.name.lowercased().hasSuffix(".pkg") }
        if let named = pkgs.first(where: { $0.name.localizedCaseInsensitiveContains("MX-Click-Switch") }) {
            return named
        }
        return pkgs.first
    }
}

enum UpdateOutcome {
    case upToDate(installed: String)
    case available(version: String, releasePage: URL, pkg: GitHubRelease.Asset?)
    case privateOrUnauthorized
    case failed(String)
}

enum UpdateCheck {
    static let releasesAPI = URL(string: "https://api.github.com/repos/alebialowas/mx-click-switch/releases")!
    static let releasesPage = URL(string: "https://github.com/alebialowas/mx-click-switch/releases")!

    static func inspect() async -> UpdateOutcome {
        var request = URLRequest(url: releasesAPI)
        request.setValue("MX-Click-Switch", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            UpdateSettings.lastCheck = Date()
            if status == 401 || status == 403 || status == 404 {
                return .privateOrUnauthorized
            }
            guard (200..<300).contains(status) else {
                return .failed("O GitHub respondeu \(status).")
            }
            let releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
            let published = releases.filter { !$0.draft }
            guard let newest = published.max(by: { AppVersion.compare($0.version, $1.version) == .orderedAscending }) else {
                return .upToDate(installed: AppVersion.installed)
            }
            if AppVersion.compare(newest.version, AppVersion.installed) == .orderedDescending,
               let page = URL(string: newest.htmlURL) {
                return .available(version: newest.version, releasePage: page, pkg: newest.pkgAsset)
            }
            return .upToDate(installed: AppVersion.installed)
        } catch {
            UpdateSettings.lastCheck = Date()
            return .failed(error.localizedDescription)
        }
    }

    static func downloadPkg(_ asset: GitHubRelease.Asset) async throws -> URL {
        guard let remote = URL(string: asset.browserDownloadURL) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: remote)
        request.setValue("MX-Click-Switch", forHTTPHeaderField: "User-Agent")
        let (temp, response) = try await URLSession.shared.download(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw URLError(.cannotOpenFile)
        }
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        var dest = folder.appendingPathComponent(asset.name)
        if FileManager.default.fileExists(atPath: dest.path) {
            dest = folder.appendingPathComponent(uniqueName(asset.name))
        }
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        try FileManager.default.moveItem(at: temp, to: dest)
        return dest
    }

    static func uniqueName(_ name: String) -> String {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
        if let dot = name.lastIndex(of: ".") {
            return "\(name[..<dot])-\(stamp)\(name[dot...])"
        }
        return "\(name)-\(stamp)"
    }
}
