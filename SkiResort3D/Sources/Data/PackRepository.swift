import Foundation

enum WebEngineView {
    case explore
    case resort
    case tutorials
}

/// Manages bundled and locally downloaded offline 3D resort packs and catalog metadata.
final class PackRepository {
    static let assetScheme = "skiresort"
    static let assetHost = "app"
    static let shared = PackRepository()

    private let lock = NSLock()
    private var cachedBaseCatalog: IOSResortCatalog?
    private var cachedCatalog: IOSResortCatalog?

    let appSupportURL: URL
    let packsRootURL: URL
    let webAssetsURL: URL?
    let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.appSupportURL = support
        self.packsRootURL = support.appendingPathComponent("packs", isDirectory: true)
        self.webAssetsURL = bundle.resourceURL?.appendingPathComponent("WebAssets", isDirectory: true)
        try? FileManager.default.createDirectory(at: packsRootURL, withIntermediateDirectories: true)
    }

    func downloadedPackDir(resortId: String) -> URL {
        packsRootURL.appendingPathComponent(resortId, isDirectory: true)
    }

    func isPackDownloaded(resortId: String) -> Bool {
        guard PackDownloadManager.isValidResortId(resortId) else { return false }
        let nearFile = downloadedPackDir(resortId: resortId).appendingPathComponent("near.bin")
        return FileManager.default.fileExists(atPath: nearFile.path)
    }

    func invalidateCatalogCache() {
        lock.lock()
        cachedCatalog = nil
        lock.unlock()
    }

    private func loadBaseCatalog() -> IOSResortCatalog {
        lock.lock()
        if let cached = cachedBaseCatalog {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let candidates: [URL?] = [
            bundle.url(forResource: "ios_resorts_catalog", withExtension: "json"),
            bundle.url(forResource: "ios_resorts_catalog", withExtension: "json", subdirectory: "Catalog"),
            bundle.resourceURL?.appendingPathComponent("Catalog/ios_resorts_catalog.json"),
        ]

        for case let url? in candidates {
            if let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode(IOSResortCatalog.self, from: data) {
                lock.lock()
                cachedBaseCatalog = decoded
                lock.unlock()
                return decoded
            }
        }

        let fallback = IOSResortCatalog(
            schemaVersion: 1,
            packBundleMode: "thin",
            totalResorts: 0,
            bundledPacks: 0,
            prefectures: [],
            resorts: []
        )
        return fallback
    }

    func loadCatalog(forceRefresh: Bool = false) -> IOSResortCatalog {
        if !forceRefresh {
            lock.lock()
            if let cached = cachedCatalog {
                lock.unlock()
                return cached
            }
            lock.unlock()
        }

        let base = loadBaseCatalog()
        let updatedResorts = base.resorts.map { resort -> ResortItem in
            var copy = resort
            if resort.packBundled || isPackDownloaded(resortId: resort.id) {
                copy.packBundled = true
            }
            return copy
        }
        let result = IOSResortCatalog(
            schemaVersion: base.schemaVersion,
            packBundleMode: base.packBundleMode,
            totalResorts: updatedResorts.count,
            bundledPacks: updatedResorts.filter(\.packBundled).count,
            prefectures: base.prefectures,
            resorts: updatedResorts
        )

        lock.lock()
        cachedCatalog = result
        lock.unlock()
        return result
    }

    func isPackAvailableOffline(resortId: String) -> Bool {
        if isPackDownloaded(resortId: resortId) { return true }
        if loadBaseCatalog().resorts.first(where: { $0.id == resortId })?.packBundled == true {
            return true
        }
        guard let webRoot = webAssetsURL else { return false }
        let bundledNear = webRoot.appendingPathComponent("packs/\(resortId)/near.bin")
        return FileManager.default.fileExists(atPath: bundledNear.path)
    }

    func readPackAsset(resortId: String, relativePath: String) -> Data? {
        guard PackDownloadManager.isValidResortId(resortId) else { return nil }
        let cleanRel = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !cleanRel.isEmpty else { return nil }
        if cleanRel.split(separator: "/").contains("..") { return nil }

        let packDir = downloadedPackDir(resortId: resortId).standardizedFileURL
        let localFile = packDir.appendingPathComponent(cleanRel).standardizedFileURL
        let prefix = packDir.path.hasSuffix("/") ? packDir.path : packDir.path + "/"
        if localFile.path.hasPrefix(prefix), FileManager.default.fileExists(atPath: localFile.path) {
            return try? Data(contentsOf: localFile)
        }

        if let webRoot = webAssetsURL {
            let bundledFile = webRoot.appendingPathComponent("packs/\(resortId)/\(cleanRel)").standardizedFileURL
            if FileManager.default.fileExists(atPath: bundledFile.path) {
                return try? Data(contentsOf: bundledFile)
            }
        }
        return nil
    }

    func totalDownloadedBytes() -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: packsRootURL,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize else {
                continue
            }
            total += Int64(size)
        }
        return total
    }

    /// Uses `embed=android` query flag so `3d_ski_resort_map_web` reuses its native-host embed mode unchanged.
    static func buildWebAssetURL(
        view: WebEngineView,
        resortId: String? = nil,
        from: String? = nil,
        localeCode: String = "zh-TW"
    ) -> URL {
        var components = URLComponents()
        components.scheme = assetScheme
        components.host = assetHost
        components.path = "/index.html"

        var items: [URLQueryItem] = [URLQueryItem(name: "embed", value: "android")]
        switch view {
        case .explore:
            items.append(URLQueryItem(name: "view", value: "explore"))
        case .tutorials:
            items.append(URLQueryItem(name: "view", value: "tutorials"))
        case .resort:
            if let resortId, !resortId.isEmpty {
                items.append(URLQueryItem(name: "resort", value: resortId))
            }
            if let from, !from.isEmpty {
                items.append(URLQueryItem(name: "from", value: from))
            }
        }
        if !localeCode.isEmpty {
            items.append(URLQueryItem(name: "lang", value: localeCode))
        }
        components.queryItems = items
        return components.url ?? URL(string: "skiresort://app/index.html?embed=android")!
    }
}
