import XCTest
import WebKit
@testable import SkiResort3D

@MainActor
final class WebViewBridgeRegressionTests: XCTestCase, WKNavigationDelegate {
    private var loadExpectation: XCTestExpectation?
    private var navigationError: Error?

    func testAssetSchemeHandlerMimeTypes() {
        XCTAssertEqual(AssetSchemeHandler.mimeType(for: "index.html"), "text/html")
        XCTAssertEqual(AssetSchemeHandler.mimeType(for: "assets/main.js"), "text/javascript")
        XCTAssertEqual(AssetSchemeHandler.mimeType(for: "assets/worker.mjs"), "text/javascript")
        XCTAssertEqual(AssetSchemeHandler.mimeType(for: "assets/style.css"), "text/css")
        XCTAssertEqual(AssetSchemeHandler.mimeType(for: "packs/niseko-united/albedo.webp"), "image/webp")
        XCTAssertEqual(AssetSchemeHandler.mimeType(for: "fonts/font.woff2"), "font/woff2")
        XCTAssertEqual(AssetSchemeHandler.mimeType(for: "packs/niseko-united/near.bin"), "application/octet-stream")
        XCTAssertEqual(AssetSchemeHandler.mimeType(for: "packs/niseko-united/manifest.json"), "application/json")
    }

    func testWebViewLoadsLocalIndexAndBridgeRoundTrip() async throws {
        let controller = WKUserContentController()
        let bridge = WebViewBridgeHandler()
        let callbackExpectation = expectation(description: "openView callback fired")
        var receivedResortId: String?
        var receivedFrom: String?
        bridge.callbacks = WebHostCallbacks(
            onRequestOpenResort: { id, from in
                receivedResortId = id
                receivedFrom = from
                callbackExpectation.fulfill()
            }
        )

        let shim = WKUserScript(
            source: WebViewBridgeHandler.androidHostShimScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        controller.addUserScript(shim)
        controller.add(bridge, name: WebViewBridgeHandler.handlerName)

        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.setURLSchemeHandler(AssetSchemeHandler(), forURLScheme: PackRepository.assetScheme)

        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        webView.navigationDelegate = self

        let url = PackRepository.buildWebAssetURL(view: .explore, localeCode: "zh-TW")
        XCTAssertEqual(url.scheme, "skiresort")
        XCTAssertEqual(url.host, "app")
        XCTAssertTrue(url.absoluteString.contains("embed=android"))

        loadExpectation = expectation(description: "WKWebView didFinish")
        navigationError = nil
        webView.load(URLRequest(url: url))
        await fulfillment(of: [loadExpectation!], timeout: 20.0)
        XCTAssertNil(navigationError, "WKWebView navigation failed: \(String(describing: navigationError))")

        let hostType = try await webView.evaluateJavaScript("typeof window.AndroidHost") as? String
        let openViewType = try await webView.evaluateJavaScript("typeof window.AndroidHost.openView") as? String
        XCTAssertEqual(hostType, "object")
        XCTAssertEqual(openViewType, "function")

        let fetchStatus = try await webView.callAsyncJavaScript(
            "const r = await fetch('skiresort://app/index.html'); return r.status;",
            arguments: [:],
            in: nil,
            contentWorld: .page
        ) as? Int
        XCTAssertEqual(fetchStatus, 200)

        _ = try await webView.evaluateJavaScript("window.AndroidHost.openView('resort', 'niseko-united'); true;")
        await fulfillment(of: [callbackExpectation], timeout: 5.0)
        XCTAssertEqual(receivedResortId, "niseko-united")
        XCTAssertEqual(receivedFrom, "explore")
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.loadExpectation?.fulfill()
            self.loadExpectation = nil
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            self.navigationError = error
            self.loadExpectation?.fulfill()
            self.loadExpectation = nil
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            self.navigationError = error
            self.loadExpectation?.fulfill()
            self.loadExpectation = nil
        }
    }
}
