import Foundation
import WebKit

struct WebHostCallbacks {
    var onRequestOpenResort: (String, String?) -> Void = { _, _ in }
    var onRequestOpenExplore: () -> Void = {}
    var onRequestOpenPortal: () -> Void = {}
    var onOpenSkiPlan: () -> Void = {}
    var onSkiPlanChanged: (String) -> Void = { _ in }
    var onSkiPlanImported: (String, String) -> Void = { _, _ in }
    var onCloseReplay: () -> Void = {}
    var onOpenWatch: () -> Void = {}
    var onOpenSos: () -> Void = {}
    var onSaveReliveProject: (String) -> Void = { _ in }
    var onDeleteReliveProject: (String) -> Void = { _ in }
    var onPickReliveMedia: () -> Void = {}
    var onReliveExportStart: (String) -> Void = { _ in }
    var onReliveExportChunk: (String) -> Void = { _ in }
    var onReliveExportFinish: () -> Void = {}
}

/// Injects `window.AndroidHost` shim so `3d_ski_resort_map_web` works unmodified inside `WKWebView`.
final class WebViewBridgeHandler: NSObject, WKScriptMessageHandler {
    static let handlerName = "iosHost"
    var callbacks = WebHostCallbacks()

    static var androidHostShimScript: String {
        """
        (function() {
          if (window.AndroidHost) return;
          function post(type, payload) {
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.iosHost) {
                window.webkit.messageHandlers.iosHost.postMessage(Object.assign({ type: type }, payload || {}));
              }
            } catch (e) {}
          }
          window.AndroidHost = {
            openView: function(view, resortId) { post('openView', { view: view || '', resortId: resortId || '' }); },
            onOpenSkiPlan: function() { post('onOpenSkiPlan'); },
            onSkiPlanChanged: function(json) { post('onSkiPlanChanged', { json: String(json || '[]') }); },
            onSkiPlanImported: function(title, json) { post('onSkiPlanImported', { title: String(title || ''), json: String(json || '[]') }); },
            onPickReliveMedia: function() { post('onPickReliveMedia'); },
            onSaveReliveProject: function(projectJson) { post('onSaveReliveProject', { projectJson: String(projectJson || '{}') }); },
            onLoadReliveProjects: function() { return '[]'; },
            onDeleteReliveProject: function(id) { post('onDeleteReliveProject', { id: String(id || '') }); },
            onReliveExportStart: function(metaJson) { post('onReliveExportStart', { metaJson: String(metaJson || '{}') }); },
            onReliveExportChunk: function(base64Chunk) { post('onReliveExportChunk', { base64Chunk: String(base64Chunk || '') }); },
            onReliveExportFinish: function() { post('onReliveExportFinish'); },
            onCloseReplay: function() { post('onCloseReplay'); },
            onOpenWatch: function() { post('onOpenWatch'); },
            onOpenSos: function() { post('onOpenSos'); }
          };
        })();
        """
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else {
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch type {
            case "openView":
                let view = body["view"] as? String ?? ""
                let resortId = body["resortId"] as? String ?? ""
                if view == "resort", !resortId.isEmpty {
                    self.callbacks.onRequestOpenResort(resortId, "explore")
                } else if view == "explore" {
                    self.callbacks.onRequestOpenExplore()
                } else if view == "portal" {
                    self.callbacks.onRequestOpenPortal()
                }
            case "onOpenSkiPlan":
                self.callbacks.onOpenSkiPlan()
            case "onSkiPlanChanged":
                self.callbacks.onSkiPlanChanged(body["json"] as? String ?? "[]")
            case "onSkiPlanImported":
                self.callbacks.onSkiPlanImported(body["title"] as? String ?? "", body["json"] as? String ?? "[]")
            case "onCloseReplay":
                self.callbacks.onCloseReplay()
            case "onOpenWatch":
                self.callbacks.onOpenWatch()
            case "onOpenSos":
                self.callbacks.onOpenSos()
            case "onSaveReliveProject":
                self.callbacks.onSaveReliveProject(body["projectJson"] as? String ?? "{}")
            case "onDeleteReliveProject":
                self.callbacks.onDeleteReliveProject(body["id"] as? String ?? "")
            case "onPickReliveMedia":
                self.callbacks.onPickReliveMedia()
            case "onReliveExportStart":
                self.callbacks.onReliveExportStart(body["metaJson"] as? String ?? "{}")
            case "onReliveExportChunk":
                self.callbacks.onReliveExportChunk(body["base64Chunk"] as? String ?? "")
            case "onReliveExportFinish":
                self.callbacks.onReliveExportFinish()
            default:
                break
            }
        }
    }

    static func pushUserLocation(_ location: BridgeLocationPayload?, to webView: WKWebView) {
        guard let location else {
            webView.evaluateJavaScript("window.SkiResortBridge && window.SkiResortBridge.setUserLocation(null);", completionHandler: nil)
            return
        }
        guard let data = try? JSONEncoder().encode(location),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        webView.evaluateJavaScript("window.SkiResortBridge && window.SkiResortBridge.setUserLocation(\(json));", completionHandler: nil)
    }

    static func pushReplayTrack(_ track: ReplayTrackPayload?, to webView: WKWebView) {
        guard let track else {
            webView.evaluateJavaScript("window.SkiResortBridge && window.SkiResortBridge.setReplayTrack(null);", completionHandler: nil)
            return
        }
        guard let data = try? JSONEncoder().encode(track),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        webView.evaluateJavaScript("window.SkiResortBridge && window.SkiResortBridge.setReplayTrack(\(json));", completionHandler: nil)
    }

    static func sendReplayCommand(action: String, value: Double? = nil, to webView: WKWebView) {
        let valuePart = value.map { ",value:\($0)" } ?? ""
        let js = "window.SkiResortBridge && window.SkiResortBridge.controlReplay({action:'\(action)'\(valuePart)});"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    static func pushTeammates(_ list: [BridgeTeammatePayload], to webView: WKWebView) {
        guard let data = try? JSONEncoder().encode(list),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.SkiResortBridge && window.SkiResortBridge.setTeammates(\(json));", completionHandler: nil)
    }

    static func pushMultiReplay(_ payload: BridgeMultiReplayPayload?, to webView: WKWebView) {
        guard let payload else {
            webView.evaluateJavaScript("window.SkiResortBridge && window.SkiResortBridge.setMultiReplay(null);", completionHandler: nil)
            return
        }
        guard let data = try? JSONEncoder().encode(payload),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.SkiResortBridge && window.SkiResortBridge.setMultiReplay(\(json));", completionHandler: nil)
    }

    static func pushNavigationRoute(_ route: BridgeNavOverlayPayload?, to webView: WKWebView) {
        guard let route else {
            webView.evaluateJavaScript("window.SkiResortBridge && window.SkiResortBridge.setNavigationRoute(null);", completionHandler: nil)
            return
        }
        guard let data = try? JSONEncoder().encode(route),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.SkiResortBridge && window.SkiResortBridge.setNavigationRoute(\(json));", completionHandler: nil)
    }

    static func pushWatchActive(_ active: Bool, to webView: WKWebView) {
        webView.evaluateJavaScript("window.SkiResortBridge && window.SkiResortBridge.setWatchActive(\(active ? "true" : "false"));", completionHandler: nil)
    }

    static func setPlanInteractionMode(_ mode: PlanInteractionMode, to webView: WKWebView) {
        webView.evaluateJavaScript("window.SkiResortBridge && window.SkiResortBridge.setPlanInteractionMode('\(mode.rawValue)');", completionHandler: nil)
    }

    static func sendSkiPlanAction(_ action: String, to webView: WKWebView) {
        let fn: String
        switch action {
        case "undo": fn = "undoSkiPlan"
        case "reverse": fn = "reverseSkiPlan"
        case "clear": fn = "clearSkiPlan"
        default: return
        }
        webView.evaluateJavaScript("window.SkiResortBridge && window.SkiResortBridge.\(fn)();", completionHandler: nil)
    }

    static func pushPickedReliveMedia(url: String, kind: String, filename: String, to webView: WKWebView) {
        let payload: [String: String] = ["url": url, "kind": kind, "filename": filename]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript(
            "window.dispatchEvent(new CustomEvent('relive-media-picked', { detail: \(json) }));",
            completionHandler: nil
        )
    }
}
