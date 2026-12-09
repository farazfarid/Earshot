// Update check against the GitHub releases of farazfarid/Earshot. The only network request the app makes:
// one GET to api.github.com with a generic User-Agent, no identifiers. Pure parsing/compare logic lives here
// (tested); downloading and installing is in the app target (Updater.swift).
// SPDX-License-Identifier: MIT
import Foundation

public struct ReleaseInfo: Equatable {
    public let version: String       // "1.0.1" (tag without "v")
    public let notes: String
    public let dmgURL: URL
    public let pageURL: URL?
}

public enum UpdateCheck {
    public static let repo = "farazfarid/Earshot"
    public static let latestURL = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
    /// Development only: `EARSHOT_UPDATE_FEED=/path/release.json` reads a local release (with a file:// DMG)
    /// instead of GitHub, to test the whole update flow without publishing anything.
    static var localFeed: URL? { ProcessInfo.processInfo.environment["EARSHOT_UPDATE_FEED"].map { URL(fileURLWithPath: $0) } }
    /// Developer ID team that signs Earshot. Updates signed by anyone else are refused.
    public static let teamID = "96J652ZM6T"

    /// Numeric compare of dotted versions ("1.10.0" > "1.9.2"); a leading "v" and suffixes like "-beta" are ignored.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ v: String) -> [Int] {
            var s = v.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
            let core = s.split(whereSeparator: { $0 == "-" || $0 == "+" }).first.map(String.init) ?? s
            return core.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Parses the GitHub "latest release" JSON. Drafts and prereleases are ignored; the first .dmg asset is used.
    public static func parse(_ data: Data, allowFile: Bool = false) -> ReleaseInfo? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String,
              (obj["draft"] as? Bool) != true, (obj["prerelease"] as? Bool) != true,
              let assets = obj["assets"] as? [[String: Any]] else { return nil }
        guard let dmg = assets.first(where: { ($0["name"] as? String)?.lowercased().hasSuffix(".dmg") == true }),
              let s = dmg["browser_download_url"] as? String, let url = URL(string: s),
              (url.scheme == "https" && (url.host == "github.com" || url.host?.hasSuffix(".githubusercontent.com") == true))
                || (allowFile && url.isFileURL)
        else { return nil }
        var v = tag; if v.hasPrefix("v") { v.removeFirst() }
        return ReleaseInfo(version: v, notes: (obj["body"] as? String) ?? "", dmgURL: url,
                           pageURL: (obj["html_url"] as? String).flatMap(URL.init(string:)))
    }

    /// Fetches the latest release. Calls back on the main queue.
    public static func fetchLatest(currentVersion: String, completion: @escaping (Result<ReleaseInfo?, Error>) -> Void) {
        if let feed = localFeed {
            let r = (try? Data(contentsOf: feed)).flatMap { parse($0, allowFile: true) }
            DispatchQueue.main.async { completion(r.map { .success(isNewer($0.version, than: currentVersion) ? $0 : nil) } ?? .failure(URLError(.cannotParseResponse))) }
            return
        }
        var req = URLRequest(url: latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Earshot/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, resp, err in
            let result: Result<ReleaseInfo?, Error>
            if let err { result = .failure(err) }
            else if let http = resp as? HTTPURLResponse, http.statusCode == 404 { result = .success(nil) }   // no release yet
            else if let data, let r = parse(data) { result = .success(isNewer(r.version, than: currentVersion) ? r : nil) }
            else { result = .failure(URLError(.cannotParseResponse)) }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }
}
