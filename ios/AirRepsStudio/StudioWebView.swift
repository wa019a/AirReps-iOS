import SwiftUI
import WebKit

/// Hosts the bundled Studio web app. Studio's JS reaches native BLE through
/// `window.webkit.messageHandlers.ble.postMessage(...)`.
struct StudioWebView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator.bridge, name: "ble")
        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.bridge.attach(webView: webView)
        webView.isInspectable = true

        guard let indexURL = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "studio"),
              let folder = indexURL.deletingLastPathComponent() as URL? else {
            webView.loadHTMLString("<h1>Studio assets missing from bundle</h1>", baseURL: nil)
            return webView
        }
        webView.loadFileURL(indexURL, allowingReadAccessTo: folder)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator {
        let bridge = BleBridge()
    }
}
