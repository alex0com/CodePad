import SwiftUI
import WebKit

/// Renders an HTML or Markdown document's current text, including unsaved edits.
struct PreviewView: UIViewRepresentable {
    let document: EditorDocument

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = Theme.background
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.loadedID != document.id else { return }
        context.coordinator.loadedID = document.id
        let html = document.language == .markdown ? Self.markdownPage(document.text) : document.text
        webView.loadHTMLString(html, baseURL: document.url?.deletingLastPathComponent())
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var loadedID: EditorDocument.ID?

        /// Opens tapped web links in the browser so the preview can't navigate away from the document.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.navigationType == .linkActivated, let url = action.request.url,
                  url.scheme == "http" || url.scheme == "https" else { return .allow }
            await UIApplication.shared.open(url)
            return .cancel
        }
    }

    private static let markedScript: String = {
        guard let url = Bundle.main.url(forResource: "marked", withExtension: "js"),
              let script = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return script
    }()

    private static func markdownPage(_ markdown: String) -> String {
        // JSONEncoder escapes "/" so a literal "</script>" in the source can't end the script block.
        let data = (try? JSONEncoder().encode([markdown])) ?? Data("[\"\"]".utf8)
        let source = String(decoding: data, as: UTF8.self)
        return """
        <!DOCTYPE html>
        <html><head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        :root { color-scheme: light dark; }
        body { font: -apple-system-body; line-height: 1.5; max-width: 820px; margin: 0 auto; padding: 16px 20px 48px; word-wrap: break-word; }
        img { max-width: 100%; }
        pre, code { font-family: ui-monospace, Menlo, monospace; font-size: 0.9em; }
        code { background: rgba(127, 127, 127, 0.15); padding: 0.1em 0.3em; border-radius: 4px; }
        pre { background: rgba(127, 127, 127, 0.12); padding: 12px; border-radius: 6px; overflow-x: auto; }
        pre code { background: none; padding: 0; }
        blockquote { margin-left: 0; padding-left: 1em; border-left: 4px solid rgba(127, 127, 127, 0.4); color: gray; }
        table { border-collapse: collapse; display: block; overflow-x: auto; }
        th, td { border: 1px solid rgba(127, 127, 127, 0.4); padding: 6px 12px; }
        h1, h2 { border-bottom: 1px solid rgba(127, 127, 127, 0.3); padding-bottom: 0.3em; }
        </style>
        <script>\(markedScript)</script>
        </head><body>
        <script>document.body.innerHTML = marked.parse(\(source)[0]);</script>
        </body></html>
        """
    }
}
