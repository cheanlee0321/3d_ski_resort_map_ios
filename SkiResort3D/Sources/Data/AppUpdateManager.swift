import Foundation

struct RemoteIOSVersion: Codable, Equatable {
    let schemaVersion: Int
    let tag: String
    let buildNumber: Int
    let versionName: String
    let ipaUrl: String
    let releaseUrl: String
    let sizeBytes: Int64
    let sha256: String
    let releaseNotes: String
    let distributionMode: String // "unsigned" | "adhoc" | "testflight"

    init(
        schemaVersion: Int = 1,
        tag: String = "",
        buildNumber: Int,
        versionName: String,
        ipaUrl: String = "",
        releaseUrl: String = "",
        sizeBytes: Int64 = 0,
        sha256: String = "",
        releaseNotes: String = "",
        distributionMode: String = "unsigned"
    ) {
        self.schemaVersion = schemaVersion
        self.tag = tag
        self.buildNumber = buildNumber
        self.versionName = versionName
        self.ipaUrl = ipaUrl
        self.releaseUrl = releaseUrl
        self.sizeBytes = sizeBytes
        self.sha256 = sha256
        self.releaseNotes = releaseNotes
        self.distributionMode = distributionMode
    }
}

/// Checks `cheanlee0321/3d_ski_resort_map_ios-releases` for newer iOS builds.
final class AppUpdateManager {
    static let releaseRepoPrefix =
        "https://github.com/cheanlee0321/3d_ski_resort_map_ios-releases/releases/"
    static let versionJSONURL = "\(releaseRepoPrefix)latest/download/ios_version.json"
    static let autoCheckIntervalMs: Int64 = 24 * 60 * 60 * 1000

    static var currentVersionName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    static var currentBuildNumber: Int {
        let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return Int(raw) ?? 1
    }

    static func parseVersionJSON(_ data: Data) throws -> RemoteIOSVersion {
        try JSONDecoder().decode(RemoteIOSVersion.self, from: data)
    }

    static func isUpdateAvailable(remote: RemoteIOSVersion, currentBuildNumber: Int) -> Bool {
        remote.buildNumber > currentBuildNumber
    }

    static func isTrustedURL(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString)?.standardized else { return false }
        return url.absoluteString.hasPrefix(releaseRepoPrefix)
    }

    func fetchLatestVersion() async throws -> RemoteIOSVersion {
        guard let url = URL(string: Self.versionJSONURL) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("SkiResort3D-iOS", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "AppUpdate", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "HTTP \(http.statusCode) fetching ios_version.json"
            ])
        }
        return try Self.parseVersionJSON(data)
    }
}
