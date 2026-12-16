import SwiftUI
import UIKit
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
        // ES module scripts and CSS are blocked on file:// URLs, so serve the bundle from a custom scheme.
        config.setURLSchemeHandler(StudioSchemeHandler(), forURLScheme: StudioSchemeHandler.scheme)

        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.bridge.attach(webView: webView)
        webView.isInspectable = true

        webView.load(URLRequest(url: URL(string: "\(StudioSchemeHandler.scheme)://studio/index.html")!))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator {
        let bridge = BleBridge()
    }
}

/// Serves files from the bundled `studio` folder under `airreps://studio/...`.
final class StudioSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "airreps"

    private let root: URL? = Bundle.main.resourceURL?.appendingPathComponent("studio").standardizedFileURL

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url, let root else {
            return fail(urlSchemeTask, code: 500)
        }
        var path = url.path
        if path.isEmpty || path == "/" { path = "/index.html" }
        let file = root.appendingPathComponent(path).standardizedFileURL
        // Refuse anything outside the bundled studio folder.
        guard file.path.hasPrefix(root.path), let data = try? Data(contentsOf: file) else {
            return fail(urlSchemeTask, code: 404)
        }
        let response = URLResponse(url: url, mimeType: Self.mimeType(for: file.pathExtension),
                                   expectedContentLength: data.count, textEncodingName: "utf-8")
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func fail(_ task: WKURLSchemeTask, code: Int) {
        let response = HTTPURLResponse(url: task.request.url ?? URL(string: "airreps://studio/")!,
                                       statusCode: code, httpVersion: nil, headerFields: nil)!
        task.didReceive(response)
        task.didFinish()
    }

    private static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "html": return "text/html"
        case "js", "mjs": return "text/javascript"
        case "css": return "text/css"
        case "json": return "application/json"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "ico": return "image/x-icon"
        case "mp3": return "audio/mpeg"
        case "wav": return "audio/wav"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        default: return "application/octet-stream"
        }
    }
}
