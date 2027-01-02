import SwiftUI
import WebKit

enum WebSlot {
    case explore
    case resort
    case tutorials
}

/// Maintains persistent WKWebView instances for Explore (MapLibre) and Resort (Three.js 3D) tabs.
@MainActor
final class WebViewPool: NSObject, WKNavigationDelegate, WKUIDelegate {
    private var exploreWebView: WKWebView?
    private var exploreBridge = WebViewBridgeHandler()
    private var exploreURL: URL?

    private var resortWebView: WKWebView?
    private var resortBridge = WebViewBridgeHandler()
    private var resortURL: URL?

    private var tutorialsWebView: WKWebView?
    private var tutorialsBridge = WebViewBridgeHandler()
    private var tutorialsURL: URL?

    var pendingReplayTrack: ReplayTrackPayload?
    var pendingExploreReplayTrack: ReplayTrackPayload?
    var pendingMultiReplay: BridgeMultiReplayPayload?
    var pendingNavRoute: BridgeNavOverlayPayload?
    var pendingTeammates: [BridgeTeammatePayload] = []
    var pendingWatchActive = false
    var pendingPlanInteractionMode: PlanInteractionMode = .browse
    var pendingSkiPlanWaypointsJson: String?
    var onPageFinished: ((WebSlot) -> Void)?

    func acquire(slot: WebSlot, url: URL, callbacks: WebHostCallbacks) -> WKWebView {
        switch slot {
        case .explore:
            exploreBridge.callbacks = callbacks
            if let existing = exploreWebView {
                if exploreURL != url {
                    exploreURL = url
                    existing.load(URLRequest(url: url))
                }
                return existing
            }
            let wv = makeWebView(bridge: exploreBridge)
            exploreWebView = wv
            exploreURL = url
            wv.load(URLRequest(url: url))
            return wv

        case .resort:
            resortBridge.callbacks = callbacks
            if let existing = resortWebView {
                if resortURL != url {
                    resortURL = url
                    existing.load(URLRequest(url: url))
                }
                return existing
            }
            let wv = makeWebView(bridge: resortBridge)
            resortWebView = wv
            resortURL = url
            wv.load(URLRequest(url: url))
            return wv

        case .tutorials:
            tutorialsBridge.callbacks = callbacks
            if let existing = tutorialsWebView {
                if tutorialsURL != url {
                    tutorialsURL = url
                    existing.load(URLRequest(url: url))
                }
                return existing
            }
            let wv = makeWebView(bridge: tutorialsBridge)
            wv.scrollView.bounces = true
            tutorialsWebView = wv
            tutorialsURL = url
            wv.load(URLRequest(url: url))
            return wv
        }
    }

    func updateLocation(_ location: BridgeLocationPayload?, slot: WebSlot? = nil) {
        if slot == nil || slot == .explore, let wv = exploreWebView {
            WebViewBridgeHandler.pushUserLocation(location, to: wv)
        }
        if slot == nil || slot == .resort, let wv = resortWebView {
            WebViewBridgeHandler.pushUserLocation(location, to: wv)
        }
    }

    func pushReplay(_ payload: ReplayTrackPayload?, slot: WebSlot = .resort) {
        if slot == .explore {
            pendingExploreReplayTrack = payload
            if let wv = exploreWebView {
                WebViewBridgeHandler.pushReplayTrack(payload, to: wv)
            }
        } else {
            pendingReplayTrack = payload
            if let wv = resortWebView {
                WebViewBridgeHandler.pushReplayTrack(payload, to: wv)
            }
        }
    }

    func controlReplay(action: String, value: Double? = nil) {
        if let wv = resortWebView {
            WebViewBridgeHandler.sendReplayCommand(action: action, value: value, to: wv)
        }
    }

    func pushTeammates(_ list: [BridgeTeammatePayload]) {
        pendingTeammates = list
        if let wv = exploreWebView { WebViewBridgeHandler.pushTeammates(list, to: wv) }
        if let wv = resortWebView { WebViewBridgeHandler.pushTeammates(list, to: wv) }
    }

    func pushMultiReplay(_ payload: BridgeMultiReplayPayload?) {
        pendingMultiReplay = payload
        if let wv = resortWebView { WebViewBridgeHandler.pushMultiReplay(payload, to: wv) }
    }

    func pushNavigationRoute(_ route: BridgeNavOverlayPayload?) {
        pendingNavRoute = route
        if let wv = exploreWebView { WebViewBridgeHandler.pushNavigationRoute(route, to: wv) }
        if let wv = resortWebView { WebViewBridgeHandler.pushNavigationRoute(route, to: wv) }
    }

    func pushWatchActive(_ active: Bool) {
        pendingWatchActive = active
        if let wv = exploreWebView { WebViewBridgeHandler.pushWatchActive(active, to: wv) }
        if let wv = resortWebView { WebViewBridgeHandler.pushWatchActive(active, to: wv) }
    }

    func setPlanInteractionMode(_ mode: PlanInteractionMode) {
        pendingPlanInteractionMode = mode
        if let wv = resortWebView { WebViewBridgeHandler.setPlanInteractionMode(mode, to: wv) }
    }

    func setSkiPlanWaypoints(_ waypointsJson: String?) {
        pendingSkiPlanWaypointsJson = waypointsJson
        if let json = waypointsJson, let wv = resortWebView {
            WebViewBridgeHandler.pushSkiPlanWaypoints(json, to: wv)
        }
    }

    func sendSkiPlanAction(_ action: String) {
        if action == "clear" {
            pendingSkiPlanWaypointsJson = nil
        }
        if let wv = resortWebView { WebViewBridgeHandler.sendSkiPlanAction(action, to: wv) }
    }

    func invalidateResort(resortId: String) {
        if let current = resortURL?.absoluteString, current.contains("resort=\(resortId)") {
            resortURL = nil
        }
        let cacheTypes: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]
        WKWebsiteDataStore.default().removeData(ofTypes: cacheTypes, modifiedSince: Date.distantPast) {}
    }

    func pushPickedReliveMedia(url: String, kind: String, filename: String) {
        if let wv = exploreWebView {
            WebViewBridgeHandler.pushPickedReliveMedia(url: url, kind: kind, filename: filename, to: wv)
        }
        if let wv = resortWebView {
            WebViewBridgeHandler.pushPickedReliveMedia(url: url, kind: kind, filename: filename, to: wv)
        }
    }

    private func makeWebView(bridge: WebViewBridgeHandler) -> WKWebView {
        let controller = WKUserContentController()
        let shim = WKUserScript(
            source: WebViewBridgeHandler.androidHostShimScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        controller.addUserScript(shim)
        controller.add(WeakScriptMessageHandler(bridge), name: WebViewBridgeHandler.handlerName)

        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.setURLSchemeHandler(AssetSchemeHandler(), forURLScheme: PackRepository.assetScheme)
        config.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
        #endif
        return webView
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        WebViewBridgeHandler.pushTeammates(pendingTeammates, to: webView)
        WebViewBridgeHandler.pushNavigationRoute(pendingNavRoute, to: webView)
        WebViewBridgeHandler.pushWatchActive(pendingWatchActive, to: webView)
        if webView === exploreWebView {
            if let replay = pendingExploreReplayTrack {
                WebViewBridgeHandler.pushReplayTrack(replay, to: webView)
            }
            onPageFinished?(.explore)
        } else if webView === resortWebView {
            if let replay = pendingReplayTrack {
                WebViewBridgeHandler.pushReplayTrack(replay, to: webView)
            }
            if let multi = pendingMultiReplay {
                WebViewBridgeHandler.pushMultiReplay(multi, to: webView)
            }
            WebViewBridgeHandler.setPlanInteractionMode(pendingPlanInteractionMode, to: webView)
            if let planJson = pendingSkiPlanWaypointsJson {
                WebViewBridgeHandler.pushSkiPlanWaypoints(planJson, to: webView)
            }
            onPageFinished?(.resort)
        } else if webView === tutorialsWebView {
            onPageFinished?(.tutorials)
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = url.scheme?.lowercased()
        if scheme == PackRepository.assetScheme || scheme == "about" || scheme == "blob" || scheme == "data" {
            decisionHandler(.allow)
            return
        }
        if scheme == "http" || scheme == "https" {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil,
           let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            UIApplication.shared.open(url)
        }
        return nil
    }
}

struct PooledSkiResortWebView: UIViewRepresentable {
    let slot: WebSlot
    let pool: WebViewPool
    let url: URL
    let callbacks: WebHostCallbacks

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        let wv = pool.acquire(slot: slot, url: url, callbacks: callbacks)
        attach(wv, to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let wv = pool.acquire(slot: slot, url: url, callbacks: callbacks)
        if wv.superview !== uiView {
            attach(wv, to: uiView)
        }
    }

    private func attach(_ webView: WKWebView, to container: UIView) {
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }
}
