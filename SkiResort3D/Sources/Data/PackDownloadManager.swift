import Foundation
import CryptoKit

struct RemotePacksManifest: Codable, Equatable {
    let schemaVersion: Int
    let tag: String
    let baseUrl: String
    let totalPacks: Int
    let packs: [String: RemotePackEntry]

    init(schemaVersion: Int = 1, tag: String = "", baseUrl: String, totalPacks: Int = 0, packs: [String: RemotePackEntry] = [:]) {
        self.schemaVersion = schemaVersion
        self.tag = tag
        self.baseUrl = baseUrl
        self.totalPacks = totalPacks
        self.packs = packs
    }
}

struct RemotePackEntry: Codable, Equatable {
    let file: String
    let sizeBytes: Int64
    let sha256: String
}

enum PackDownloadStatus: Equatable {
    case idle
    case downloading(progress: Double, downloadedBytes: Int64, totalBytes: Int64)
    case extracting
    case error(String)
}

/// Downloads, SHA-256 verifies, and extracts offline 3D resort packs shared with Android (`maps-manifest` / `maps-v1`).
final class PackDownloadManager {
    static let sha256MarkerFile = ".sha256"
    static let manifestURL =
        "https://github.com/cheanlee0321/3d_ski_resort_map_android-releases/releases/download/maps-manifest/packs_manifest.json"
    static let fallbackManifestURL =
        "https://github.com/cheanlee0321/3d_ski_resort_map_android-releases/releases/download/maps-v1/packs_manifest.json"

    private static let resortIdPattern = try! NSRegularExpression(pattern: "^[a-z0-9][a-z0-9_-]*$")

    private let repository: PackRepository
    private let session: URLSession
    private var cachedManifest: RemotePacksManifest?
    private var activeDownloads: Set<String> = []
    private let lock = NSLock()

    private var localManifestURL: URL {
        repository.appSupportURL.appendingPathComponent("packs_manifest.json")
    }

    init(repository: PackRepository = .shared) {
        self.repository = repository
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300
        self.session = URLSession(configuration: config)
    }

    static func isValidResortId(_ resortId: String) -> Bool {
        let range = NSRange(location: 0, length: resortId.utf16.count)
        return resortIdPattern.firstMatch(in: resortId, options: [], range: range) != nil
    }

    func getCachedManifest() -> RemotePacksManifest? {
        lock.lock()
        if let cached = cachedManifest {
            lock.unlock()
            return cached
        }
        lock.unlock()

        if let data = try? Data(contentsOf: localManifestURL),
           let parsed = try? JSONDecoder().decode(RemotePacksManifest.self, from: data) {
            lock.lock()
            cachedManifest = parsed
            lock.unlock()
            return parsed
        }
        return nil
    }

    func fetchManifest(forceRefresh: Bool = false) async throws -> RemotePacksManifest {
        if !forceRefresh, let cached = getCachedManifest() {
            return cached
        }

        let urls = [Self.manifestURL, Self.fallbackManifestURL]
        var lastError: Error?

        for urlString in urls {
            guard let url = URL(string: urlString), url.scheme == "https" else { continue }
            do {
                var request = URLRequest(url: url)
                request.setValue("SkiResort3D-iOS", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw NSError(domain: "PackDownload", code: http.statusCode, userInfo: [
                        NSLocalizedDescriptionKey: "HTTP \(http.statusCode) fetching packs_manifest.json"
                    ])
                }
                let parsed = try JSONDecoder().decode(RemotePacksManifest.self, from: data)
                try? data.write(to: localManifestURL, options: .atomic)
                lock.lock()
                cachedManifest = parsed
                lock.unlock()
                return parsed
            } catch {
                lastError = error
            }
        }

        throw lastError ?? NSError(domain: "PackDownload", code: -1, userInfo: [
            NSLocalizedDescriptionKey: "Failed to fetch packs_manifest.json"
        ])
    }

    func downloadPack(
        resortId: String,
        onStatus: @escaping @MainActor (PackDownloadStatus) -> Void
    ) async throws {
        guard Self.isValidResortId(resortId) else {
            let err = NSError(domain: "PackDownload", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "Invalid resortId: \(resortId)"
            ])
            await onStatus(.error(err.localizedDescription))
            throw err
        }

        lock.lock()
        let alreadyActive = !activeDownloads.insert(resortId).inserted
        lock.unlock()
        if alreadyActive {
            throw NSError(domain: "PackDownload", code: -3, userInfo: [
                NSLocalizedDescriptionKey: "Download already in progress for \(resortId)"
            ])
        }

        let fm = FileManager.default
        let nonce = UUID().uuidString.prefix(8)
        let tempZipURL = fm.temporaryDirectory.appendingPathComponent("\(resortId)_\(nonce).zip.part")
        let stagingDir = repository.packsRootURL.appendingPathComponent(".tmp_\(resortId)_\(nonce)", isDirectory: true)
        let backupDir = repository.packsRootURL.appendingPathComponent(".bak_\(resortId)_\(nonce)", isDirectory: true)
        let targetDir = repository.downloadedPackDir(resortId: resortId)

        defer {
            lock.lock()
            activeDownloads.remove(resortId)
            lock.unlock()
            try? fm.removeItem(at: tempZipURL)
            try? fm.removeItem(at: stagingDir)
        }

        do {
            var manifest = try await fetchManifest(forceRefresh: getCachedManifest() == nil)
            var entry = manifest.packs[resortId]
            if entry == nil {
                manifest = try await fetchManifest(forceRefresh: true)
                entry = manifest.packs[resortId]
            }
            guard let packEntry = entry else {
                throw NSError(domain: "PackDownload", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "Resort pack '\(resortId)' not found in remote manifest"
                ])
            }

            let base = manifest.baseUrl.hasSuffix("/") ? manifest.baseUrl : manifest.baseUrl + "/"
            guard let downloadURL = URL(string: base + packEntry.file), downloadURL.scheme == "https" else {
                throw NSError(domain: "PackDownload", code: -3, userInfo: [
                    NSLocalizedDescriptionKey: "Invalid pack download URL"
                ])
            }

            await onStatus(.downloading(progress: 0, downloadedBytes: 0, totalBytes: packEntry.sizeBytes))

            var request = URLRequest(url: downloadURL)
            request.setValue("SkiResort3D-iOS", forHTTPHeaderField: "User-Agent")
            let (asyncBytes, response) = try await session.bytes(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw NSError(domain: "PackDownload", code: http.statusCode, userInfo: [
                    NSLocalizedDescriptionKey: "HTTP \(http.statusCode) downloading \(packEntry.file)"
                ])
            }

            let expectedTotal = response.expectedContentLength > 0 ? response.expectedContentLength : packEntry.sizeBytes
            try? fm.removeItem(at: tempZipURL)
            fm.createFile(atPath: tempZipURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: tempZipURL)
            defer { try? handle.close() }

            var hasher = SHA256()
            var chunk = Data()
            chunk.reserveCapacity(64 * 1024)
            var downloaded: Int64 = 0
            var lastEmitNs: UInt64 = 0

            for try await byte in asyncBytes {
                try Task.checkCancellation()
                chunk.append(byte)
                if chunk.count >= 64 * 1024 {
                    try handle.write(contentsOf: chunk)
                    hasher.update(data: chunk)
                    downloaded += Int64(chunk.count)
                    chunk.removeAll(keepingCapacity: true)

                    let now = DispatchTime.now().uptimeNanoseconds
                    if now - lastEmitNs >= 80_000_000 {
                        lastEmitNs = now
                        let prog = expectedTotal > 0 ? min(1.0, Double(downloaded) / Double(expectedTotal)) : 0
                        await onStatus(.downloading(progress: prog, downloadedBytes: downloaded, totalBytes: expectedTotal))
                    }
                }
            }
            if !chunk.isEmpty {
                try handle.write(contentsOf: chunk)
                hasher.update(data: chunk)
                downloaded += Int64(chunk.count)
            }
            try handle.close()

            let actualHex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
            if !packEntry.sha256.isEmpty && actualHex.lowercased() != packEntry.sha256.lowercased() {
                throw NSError(domain: "PackDownload", code: -4, userInfo: [
                    NSLocalizedDescriptionKey: "Checksum mismatch for \(resortId)"
                ])
            }

            await onStatus(.extracting)
            try? fm.removeItem(at: stagingDir)
            try ZipExtractor.extract(archiveURL: tempZipURL, to: stagingDir)
            let markerURL = stagingDir.appendingPathComponent(Self.sha256MarkerFile)
            try actualHex.data(using: .utf8)?.write(to: markerURL, options: .atomic)

            try? fm.removeItem(at: backupDir)
            let hadExisting = fm.fileExists(atPath: targetDir.path)
            if hadExisting {
                try fm.moveItem(at: targetDir, to: backupDir)
            }
            do {
                try fm.moveItem(at: stagingDir, to: targetDir)
                if hadExisting {
                    try? fm.removeItem(at: backupDir)
                }
            } catch {
                if hadExisting, fm.fileExists(atPath: backupDir.path) {
                    try? fm.removeItem(at: targetDir)
                    try? fm.moveItem(at: backupDir, to: targetDir)
                }
                throw error
            }

            repository.invalidateCatalogCache()
            await onStatus(.idle)
        } catch is CancellationError {
            await onStatus(.idle)
            throw CancellationError()
        } catch {
            await onStatus(.error(error.localizedDescription))
            throw error
        }
    }

    func getLocalPackSha256(resortId: String) -> String? {
        guard Self.isValidResortId(resortId) else { return nil }
        let marker = repository.downloadedPackDir(resortId: resortId).appendingPathComponent(Self.sha256MarkerFile)
        guard let text = try? String(contentsOf: marker, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func hasUpdateAvailable(resortId: String, manifest: RemotePacksManifest?) -> Bool {
        guard Self.isValidResortId(resortId) else { return false }
        guard repository.isPackDownloaded(resortId: resortId) else { return false }
        guard let remoteSha = manifest?.packs[resortId]?.sha256.trimmingCharacters(in: .whitespacesAndNewlines),
              !remoteSha.isEmpty else {
            return false
        }
        let localSha = getLocalPackSha256(resortId: resortId)
        return remoteSha.lowercased() != localSha?.lowercased()
    }

    @discardableResult
    func deleteDownloadedPack(resortId: String) -> Bool {
        guard Self.isValidResortId(resortId) else { return false }
        let dir = repository.downloadedPackDir(resortId: resortId)
        guard FileManager.default.fileExists(atPath: dir.path) else { return false }
        do {
            try FileManager.default.removeItem(at: dir)
            repository.invalidateCatalogCache()
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    func pruneOrphanedPacks(validResortIds: Set<String>) -> Int {
        guard !validResortIds.isEmpty else { return 0 }
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: repository.packsRootURL, includingPropertiesForKeys: nil) else {
            return 0
        }
        var removed = 0
        for item in items {
            let name = item.lastPathComponent
            if name.hasPrefix(".tmp_") || name.hasPrefix(".bak_") { continue }
            if !validResortIds.contains(name) {
                if (try? fm.removeItem(at: item)) != nil {
                    removed += 1
                }
            }
        }
        if removed > 0 {
            repository.invalidateCatalogCache()
        }
        return removed
    }
}
