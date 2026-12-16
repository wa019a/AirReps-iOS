import SwiftUI
import WebKit

/// Hosts the bundled Studio web app. The navigator.bluetooth polyfill is injected before any
/// page script runs, so Studio's Web Bluetooth code works unchanged.
struct StudioWebView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let controller = WKUserContentController()
        controller.add(context.coordinator.bridge, name: "ble")
        if let url = Bundle.main.url(forResource: "webble-polyfill", withExtension: "js"),
           let source = try? String(contentsOf: url, encoding: .utf8) {
            controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.bridge.attach(webView: webView)
        webView.isInspectable = true

        guard let indexURL = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "studio") else {
            webView.loadHTMLString("<h1>Studio assets missing from bundle</h1>", baseURL: nil)
            return webView
        }
        webView.loadFileURL(indexURL, allowingReadAccessTo: indexURL.deletingLastPathComponent())
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator {
        let bridge = BleBridge()
    }
}
