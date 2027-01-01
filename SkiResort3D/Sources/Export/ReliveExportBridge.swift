import Foundation

struct ReliveExportResult: Equatable {
    let files: [URL]
    let mimeType: String
}

/// Thread-safe streaming export bridge matching Android's `ReliveExportBridge.kt`.
/// Receives chunked base64 MP4 payloads from WKWebView and writes them (plus optional GPX) to disk for iOS Share Sheet.
final class ReliveExportBridge {
    private let lock = NSLock()
    private let baseDirectory: URL
    private var activeFileURL: URL?
    private var activeHandle: FileHandle?
    private var activeMimeType: String = "video/mp4"
    private var pendingGpxXml: String?
    private var pendingGpxName: String = "track.gpx"
    private var hasWriteError: Bool = false

    init(baseDirectory: URL? = nil) {
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.baseDirectory = caches.appendingPathComponent("exports", isDirectory: true)
        }
    }

    static func sanitizeFileName(_ raw: String, fallback: String) -> String {
        let base = raw
            .split(whereSeparator: { $0 == "/" || $0 == "\\" })
            .last
            .map(String.init) ?? ""
        let replaced = base.replacingOccurrences(
            of: "[^A-Za-z0-9._-]",
            with: "_",
            options: .regularExpression
        )
        let trimmed = replaced.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let result = trimmed.isEmpty ? fallback : trimmed
        return String(result.prefix(80))
    }

    func start(metaJson: String) {
        guard let data = metaJson.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return
        }
        let rawName = obj["filename"] as? String ?? "replay.mp4"
        let fileName = Self.sanitizeFileName(rawName, fallback: "replay.mp4")
        let rawMime = (obj["mimeType"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let mimeType = rawMime.isEmpty ? "video/mp4" : rawMime
        let gpxXml = obj["gpxXml"] as? String
        let rawGpxName = obj["gpxFilename"] as? String ?? "track.gpx"
        let gpxName = Self.sanitizeFileName(rawGpxName, fallback: "track.gpx")

        lock.lock()
        defer { lock.unlock() }

        abortLocked(deletePartial: true)
        do {
            try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
            let outURL = baseDirectory.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: outURL.path) {
                try? FileManager.default.removeItem(at: outURL)
            }
            FileManager.default.createFile(atPath: outURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: outURL)
            activeFileURL = outURL
            activeHandle = handle
            activeMimeType = mimeType
            pendingGpxXml = gpxXml
            pendingGpxName = gpxName
            hasWriteError = false
        } catch {
            abortLocked(deletePartial: true)
        }
    }

    func appendBytes(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        guard !hasWriteError, let handle = activeHandle else { return }
        do {
            try handle.write(contentsOf: chunk)
        } catch {
            hasWriteError = true
        }
    }

    func appendBase64Chunk(_ base64Chunk: String) {
        guard let bytes = Data(base64Encoded: base64Chunk, options: .ignoreUnknownCharacters) else {
            return
        }
        appendBytes(bytes)
    }

    func finish() -> ReliveExportResult? {
        lock.lock()
        guard let videoURL = activeFileURL else {
            lock.unlock()
            return nil
        }
        let mimeType = activeMimeType
        let gpxXml = pendingGpxXml
        let gpxName = pendingGpxName
        let failed = hasWriteError
        try? activeHandle?.synchronize()
        try? activeHandle?.close()
        activeHandle = nil
        activeFileURL = nil
        pendingGpxXml = nil
        hasWriteError = false
        lock.unlock()

        if failed {
            try? FileManager.default.removeItem(at: videoURL)
            return nil
        }

        var files: [URL] = [videoURL]
        if let gpxXml, !gpxXml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let gpxURL = baseDirectory.appendingPathComponent(gpxName)
            if (try? gpxXml.data(using: .utf8)?.write(to: gpxURL, options: .atomic)) != nil {
                files.append(gpxURL)
            }
        }
        return ReliveExportResult(files: files, mimeType: mimeType)
    }

    func abort() {
        lock.lock()
        defer { lock.unlock() }
        abortLocked(deletePartial: true)
    }

    private func abortLocked(deletePartial: Bool) {
        try? activeHandle?.close()
        activeHandle = nil
        let partial = activeFileURL
        activeFileURL = nil
        pendingGpxXml = nil
        if deletePartial, let partial {
            try? FileManager.default.removeItem(at: partial)
        }
    }
}
