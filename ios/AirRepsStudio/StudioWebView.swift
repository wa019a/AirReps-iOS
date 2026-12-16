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
        controller.add(context.coordinator.diagnostics, name: "log")
        controller.addUserScript(WKUserScript(source: Coordinator.errorCaptureScript,
                                              injectionTime: .atDocumentStart, forMainFrameOnly: false))
        if let url = Bundle.main.url(forResource: "webble-polyfill", withExtension: "js"),
           let source = try? String(contentsOf: url, encoding: .utf8) {
            controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        config.userContentController = controller
        // ES module scripts and CSS are blocked on file:// URLs, so serve the bundle from a custom scheme.
        config.setURLSchemeHandler(StudioSchemeHandler(), forURLScheme: StudioSchemeHandler.scheme)

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator.diagnostics
        context.coordinator.diagnostics.webView = webView
        context.coordinator.bridge.attach(webView: webView)
        webView.isInspectable = true

        webView.load(URLRequest(url: URL(string: "\(StudioSchemeHandler.scheme)://studio/index.html")!))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator {
        let bridge = BleBridge()
        let diagnostics = Diagnostics()

        /// Forwards uncaught errors, failed resource loads and console.error to native code.
        static let errorCaptureScript = """
        (function () {
          function send(text) {
            try { window.webkit.messageHandlers.log.postMessage(String(text)); } catch (e) {}
          }
          window.addEventListener('error', function (e) {
            if (e.target && e.target !== window) {
              send('resource failed: ' + (e.target.src || e.target.href || e.target.tagName));
            } else {
              send('error: ' + e.message + ' @ ' + e.filename + ':' + e.lineno);
            }
          }, true);
          window.addEventListener('unhandledrejection', function (e) {
            send('rejection: ' + (e.reason && e.reason.message ? e.reason.message : e.reason));
          });
          var originalError = console.error;
          console.error = function () {
            send('console.error: ' + Array.prototype.map.call(arguments, String).join(' '));
            originalError.apply(console, arguments);
          };
        })();
        """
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

/// Temporary on-screen diagnostics: collects load results and errors, then shows them in an alert.
final class Diagnostics: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    weak var webView: WKWebView?
    private var lines: [String] = []
    private var scheduled = false

    func note(_ line: String) {
        lines.append(line)
        schedulePresent()
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let text = message.body as? String { note(text) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let probe = """
        JSON.stringify({
          url: location.href,
          scripts: document.scripts.length,
          bodyTextChars: document.body ? document.body.innerText.length : -1,
          bodyChildren: document.body ? document.body.children.length : -1,
          bluetooth: typeof navigator.bluetooth,
          secureContext: window.isSecureContext
        })
        """
        webView.evaluateJavaScript(probe) { [weak self] result, error in
            self?.note("loaded: \(result as? String ?? "?") \(error?.localizedDescription ?? "")")
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        note("load failed: \(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        note("navigation failed: \(error.localizedDescription)")
    }

    private func schedulePresent() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.present() }
    }

    private func present() {
        let text = lines.joined(separator: "\n")
        let alert = UIAlertController(title: "Studio diagnostics", message: String(text.prefix(1500)), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        topViewController()?.present(alert, animated: true)
    }

    private func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
