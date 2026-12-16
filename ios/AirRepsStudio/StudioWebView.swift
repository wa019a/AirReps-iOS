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

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator.diagnostics
        context.coordinator.diagnostics.webView = webView
        context.coordinator.bridge.attach(webView: webView)
        webView.isInspectable = true

        guard let indexURL = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "studio") else {
            context.coordinator.diagnostics.note("index.html missing from the app bundle")
            webView.loadHTMLString("<h1>Studio assets missing from bundle</h1>", baseURL: nil)
            return webView
        }
        webView.loadFileURL(indexURL, allowingReadAccessTo: indexURL.deletingLastPathComponent())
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
