import Foundation
import WebKit

/// Serves local WebAssets and downloaded offline packs under `skiresort://app/...`
/// with explicit MIME types and CORS headers required by ES modules, Web Workers, and WebGL textures.
final class AssetSchemeHandler: NSObject, WKURLSchemeHandler {
    private let repository: PackRepository
    private let lock = NSLock()
    private var stoppedTasks = Set<ObjectIdentifier>()

    init(repository: PackRepository = .shared) {
        self.repository = repository
        super.init()
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let taskId = ObjectIdentifier(urlSchemeTask)
        guard let url = urlSchemeTask.request.url else {
            finishWithStatus(urlSchemeTask, taskId: taskId, url: URL(string: "skiresort://app/")!, status: 400, body: Data(), mimeType: "text/plain")
            return
        }

        let rawPath = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let candidatePath: String
        if rawPath.isEmpty || rawPath == "explore" || rawPath == "plan" {
            candidatePath = "index.html"
        } else if rawPath.hasSuffix("/") {
            candidatePath = rawPath + "index.html"
        } else {
            candidatePath = rawPath
        }

        // Reject path traversal
        if candidatePath.split(separator: "/").contains("..") {
            finishWithStatus(urlSchemeTask, taskId: taskId, url: url, status: 403, body: Data(), mimeType: "text/plain")
            return
        }

        let mimeType = Self.mimeType(for: candidatePath)
        let cacheControl = (candidatePath.hasSuffix(".html") || candidatePath.hasPrefix("packs/"))
            ? "no-cache"
            : "public, max-age=86400"

        // 0. Serve user-picked Relive media from Caches/relive-media/
        if candidatePath.hasPrefix("relive-media/") {
            let cachesRoot = (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory).standardizedFileURL
            let mediaRoot = cachesRoot.appendingPathComponent("relive-media", isDirectory: true).standardizedFileURL
            let resolved = cachesRoot.appendingPathComponent(candidatePath).standardizedFileURL
            let mediaPrefix = mediaRoot.path.hasSuffix("/") ? mediaRoot.path : mediaRoot.path + "/"
            if resolved.path.hasPrefix(mediaPrefix),
               let data = try? Data(contentsOf: resolved) {
                finishWithStatus(
                    urlSchemeTask,
                    taskId: taskId,
                    url: url,
                    status: 200,
                    body: data,
                    mimeType: mimeType,
                    cacheControl: "private, max-age=3600"
                )
                return
            }
            finishWithStatus(urlSchemeTask, taskId: taskId, url: url, status: 404, body: Data(), mimeType: "text/plain")
            return
        }

        // 1. Prefer locally downloaded packs in Application Support/packs/
        if candidatePath.hasPrefix("packs/") {
            let root = repository.appSupportURL.standardizedFileURL
            let resolved = root.appendingPathComponent(candidatePath).standardizedFileURL
            let packsPrefix = repository.packsRootURL.standardizedFileURL.path + "/"
            if resolved.path.hasPrefix(packsPrefix),
               let data = try? Data(contentsOf: resolved) {
                finishWithStatus(
                    urlSchemeTask,
                    taskId: taskId,
                    url: url,
                    status: 200,
                    body: data,
                    mimeType: mimeType,
                    cacheControl: cacheControl
                )
                return
            }
        }

        // 2. Fallback to bundled WebAssets/
        if let webRoot = repository.webAssetsURL {
            let fileURL = webRoot.appendingPathComponent(candidatePath).standardizedFileURL
            let rootPrefix = webRoot.standardizedFileURL.path + "/"
            if fileURL.path.hasPrefix(rootPrefix),
               let data = try? Data(contentsOf: fileURL) {
                finishWithStatus(
                    urlSchemeTask,
                    taskId: taskId,
                    url: url,
                    status: 200,
                    body: data,
                    mimeType: mimeType,
                    cacheControl: cacheControl
                )
                return
            }

            // SPA fallback for extensionless client routes
            let lastComponent = candidatePath.split(separator: "/").last.map(String.init) ?? ""
            if !lastComponent.contains(".") {
                let indexURL = webRoot.appendingPathComponent("index.html")
                if let indexData = try? Data(contentsOf: indexURL) {
                    finishWithStatus(
                        urlSchemeTask,
                        taskId: taskId,
                        url: url,
                        status: 200,
                        body: indexData,
                        mimeType: "text/html",
                        cacheControl: "no-cache"
                    )
                    return
                }
            }
        }

        finishWithStatus(urlSchemeTask, taskId: taskId, url: url, status: 404, body: Data(), mimeType: "text/plain")
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        lock.lock()
        stoppedTasks.insert(ObjectIdentifier(urlSchemeTask))
        lock.unlock()
    }

    private func isStopped(_ taskId: ObjectIdentifier) -> Bool {
        lock.lock()
        let stopped = stoppedTasks.remove(taskId) != nil
        lock.unlock()
        return stopped
    }

    private func finishWithStatus(
        _ task: WKURLSchemeTask,
        taskId: ObjectIdentifier,
        url: URL,
        status: Int,
        body: Data,
        mimeType: String,
        cacheControl: String = "no-cache"
    ) {
        guard !isStopped(taskId) else { return }
        let headers: [String: String] = [
            "Content-Type": Self.isTextMime(mimeType) ? "\(mimeType); charset=utf-8" : mimeType,
            "Content-Length": "\(body.count)",
            "Access-Control-Allow-Origin": "*",
            "Cache-Control": cacheControl,
        ]
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        ) else {
            return
        }
        task.didReceive(response)
        task.didReceive(body)
        task.didFinish()
    }

    private static func isTextMime(_ mime: String) -> Bool {
        mime.hasPrefix("text/") || mime == "application/json" || mime == "image/svg+xml"
    }

    static func mimeType(for path: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "html", "htm": return "text/html"
        case "js", "mjs", "cjs": return "text/javascript"
        case "css": return "text/css"
        case "json", "geojson": return "application/json"
        case "webp": return "image/webp"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "svg": return "image/svg+xml"
        case "ico": return "image/x-icon"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        case "ttf": return "font/ttf"
        case "wasm": return "application/wasm"
        case "bin": return "application/octet-stream"
        case "gpx", "xml": return "application/xml"
        default: return "application/octet-stream"
        }
    }
}
