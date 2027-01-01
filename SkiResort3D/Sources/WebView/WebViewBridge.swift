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

/// Breaks the strong retain cycle between WKUserContentController and WebViewBridgeHandler.
final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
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

    private static func jsQuotedString(_ raw: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [raw]),
              var arr = String(data: data, encoding: .utf8),
              arr.count >= 2 else {
            return "\"\""
        }
        arr.removeFirst()
        arr.removeLast()
        return arr
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }

    private static func jsJsonExpr(_ rawJson: String) -> String {
        "JSON.parse(\(jsQuotedString(rawJson)))"
    }

    private static func evalBridgeRetry(
        _ webView: WKWebView,
        channel: String,
        bodyJs: String
    ) {
        let ch = jsQuotedString(channel)
        let js = """
        (function(){
          var seqMap = window.__skiSeq || (window.__skiSeq = {});
          var seq = (seqMap[\(ch)] = (seqMap[\(ch)] || 0) + 1);
          var tries = 0;
          function attempt(){
            if (seqMap[\(ch)] !== seq) return;
            try {
              var b = window.SkiResortBridge;
              if (b) {
                var ok = (function(b){ \(bodyJs) })(b);
                if (ok !== false) return;
              }
            } catch (e) {}
            if (++tries < 30) setTimeout(attempt, 200);
          }
          attempt();
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    static func pushUserLocation(_ location: BridgeLocationPayload?, to webView: WKWebView) {
        guard let location else {
            evalBridgeRetry(webView, channel: "loc", bodyJs: "if(b.setUserLocation){b.setUserLocation(null);return true;}return false;")
            return
        }
        guard let data = try? JSONEncoder().encode(location),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        evalBridgeRetry(webView, channel: "loc", bodyJs: "if(b.setUserLocation){b.setUserLocation(\(jsJsonExpr(json)));return true;}return false;")
    }

    static func pushReplayTrack(_ track: ReplayTrackPayload?, to webView: WKWebView) {
        guard let track else {
            evalBridgeRetry(webView, channel: "replay", bodyJs: "if(b.setReplayTrack){b.setReplayTrack(null);return true;}return false;")
            return
        }
        guard let data = try? JSONEncoder().encode(track),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        evalBridgeRetry(webView, channel: "replay", bodyJs: "if(b.setReplayTrack){b.setReplayTrack(\(jsJsonExpr(json)));return true;}return false;")
    }

    static func sendReplayCommand(action: String, value: Double? = nil, to webView: WKWebView) {
        var payload: [String: Any] = ["action": action]
        if let value, value.isFinite {
            payload["value"] = value
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        webView.evaluateJavaScript(
            "window.SkiResortBridge && window.SkiResortBridge.controlReplay(\(jsJsonExpr(json)));",
            completionHandler: nil
        )
    }

    static func pushTeammates(_ list: [BridgeTeammatePayload], to webView: WKWebView) {
        guard let data = try? JSONEncoder().encode(list),
              let json = String(data: data, encoding: .utf8) else { return }
        evalBridgeRetry(webView, channel: "teammates", bodyJs: "if(b.setTeammates){b.setTeammates(\(jsJsonExpr(json)));return true;}return false;")
    }

    static func pushMultiReplay(_ payload: BridgeMultiReplayPayload?, to webView: WKWebView) {
        guard let payload else {
            evalBridgeRetry(webView, channel: "multiReplay", bodyJs: "if(b.setMultiReplay){b.setMultiReplay(null);return true;}return false;")
            return
        }
        guard let data = try? JSONEncoder().encode(payload),
              let json = String(data: data, encoding: .utf8) else { return }
        evalBridgeRetry(webView, channel: "multiReplay", bodyJs: "if(b.setMultiReplay){b.setMultiReplay(\(jsJsonExpr(json)));return true;}return false;")
    }

    static func pushNavigationRoute(_ route: BridgeNavOverlayPayload?, to webView: WKWebView) {
        guard let route else {
            evalBridgeRetry(webView, channel: "nav", bodyJs: "if(b.setNavigationRoute){b.setNavigationRoute(null);return true;}return false;")
            return
        }
        guard let data = try? JSONEncoder().encode(route),
              let json = String(data: data, encoding: .utf8) else { return }
        evalBridgeRetry(webView, channel: "nav", bodyJs: "if(b.setNavigationRoute){b.setNavigationRoute(\(jsJsonExpr(json)));return true;}return false;")
    }

    static func pushWatchActive(_ active: Bool, to webView: WKWebView) {
        let flag = active ? "true" : "false"
        evalBridgeRetry(webView, channel: "watch", bodyJs: "if(b.setWatchActive){b.setWatchActive(\(flag));return true;}return false;")
    }

    static func setPlanInteractionMode(_ mode: PlanInteractionMode, to webView: WKWebView) {
        let modeLit = jsQuotedString(mode.rawValue)
        evalBridgeRetry(webView, channel: "planMode", bodyJs: "if(b.setPlanInteractionMode){b.setPlanInteractionMode(\(modeLit));return true;}return false;")
    }

    static func pushSkiPlanWaypoints(_ waypointsJson: String, to webView: WKWebView) {
        evalBridgeRetry(webView, channel: "plan", bodyJs: "if(b.setSkiPlanWaypoints){b.setSkiPlanWaypoints(\(jsJsonExpr(waypointsJson)));return true;}return false;")
    }

    static func sendSkiPlanAction(_ action: String, to webView: WKWebView) {
        let fn: String
        switch action {
        case "undo": fn = "undoSkiPlan"
        case "reverse": fn = "reverseSkiPlan"
        case "clear": fn = "clearSkiPlan"
        default: return
        }
        evalBridgeRetry(webView, channel: "plan", bodyJs: "if(b.\(fn)){b.\(fn)();return true;}return false;")
    }

    static func pushPickedReliveMedia(url: String, kind: String, filename: String, to webView: WKWebView) {
        let payload: [String: String] = ["url": url, "kind": kind, "filename": filename]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript(
            "window.dispatchEvent(new CustomEvent('relive-media-picked', { detail: \(jsJsonExpr(json)) }));",
            completionHandler: nil
        )
    }
}
