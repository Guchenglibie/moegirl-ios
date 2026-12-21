import SwiftUI
import WebKit

struct ArticleView: View {
    let title: String
    @Binding var path: [String]
    @State private var html: String?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            if let html {
                ArticleWebView(title: title, html: html) { newTitle in
                    path.append(newTitle)
                }
                .ignoresSafeArea(edges: .bottom)
            } else if failed {
                VStack(spacing: 14) {
                    Image(systemName: "wifi.exclamationmark").font(.largeTitle)
                    Text("条目加载失败").font(.headline)
                    Button("重试") { Task { await load() } }
                        .padding(.horizontal, 22).padding(.vertical, 10)
                        .glassEffect(.regular.tint(.pink.opacity(0.35)), in: .capsule)
                }
            } else {
                ProgressView("加载中…")
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        failed = false
        do {
            html = try await MoegirlAPI.articleHTML(title: title)
        } catch {
            failed = true
        }
    }
}

struct ArticleWebView: UIViewRepresentable {
    let title: String
    let html: String
    var onInternalLink: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onInternalLink: onInternalLink) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "linkTap")
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        webView.loadHTMLString(Self.wrap(html, title: title), baseURL: URL(string: MoegirlAPI.base + "/"))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onInternalLink = onInternalLink
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var onInternalLink: (String) -> Void
        init(onInternalLink: @escaping (String) -> Void) { self.onInternalLink = onInternalLink }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "linkTap",
                  let href = message.body as? String,
                  let url = URL(string: href) else { return }
            handle(url)
        }

        private func handle(_ url: URL) {
            let host = url.host ?? ""
            if host.hasSuffix("moegirl.org.cn") {
                var title = url.path.removingPercentEncoding ?? ""
                if title.hasPrefix("/") { title.removeFirst() }
                for prefix in ["zh-hans/", "zh-cn/", "zh-hant/", "zh-hk/", "zh-tw/"] {
                    if title.hasPrefix(prefix) { title.removeFirst(prefix.count) }
                }
                if title == "index.php" {
                    let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                    title = q?.first(where: { $0.name == "title" })?.value ?? ""
                }
                if title.isEmpty || title.hasPrefix("Special:") || title.hasPrefix("File:") { return }
                onInternalLink(title.replacingOccurrences(of: "_", with: " "))
            } else if url.scheme == "http" || url.scheme == "https" {
                UIApplication.shared.open(url)
            }
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard navigationAction.navigationType == .linkActivated,
                  let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            handle(url)
        }
    }

    /// 原生预处理：萌百 MoeSkin 把正文放在 <template id="MOE_SKIN_TEMPLATE_BODYCONTENT">
    /// 里，document.getElementById 取不到，皮肤 JS 会把整页（含广告）渲染出来。
    /// 这里直接提取 template 内层 HTML，剥掉 script/iframe，重组干净页面。
    private static func wrap(_ html: String, title: String) -> String {
        var body = extractBody(html)
        body = stripTags(body, tag: "script")
        body = stripTags(body, tag: "iframe")
        body = stripTags(body, tag: "ins")
        body = stripTags(body, tag: "noscript")
        let safeTitle = title
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
        return """
        <!DOCTYPE html><html lang="zh-Hans"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <style>\(css)</style></head>
        <body><h1 class="article-title">\(safeTitle)</h1>\(body)
        <script>\(heimuScript)</script></body></html>
        """
    }

    private static func extractBody(_ html: String) -> String {
        // 1) MoeSkin template 正文
        if let open = html.range(of: "<template id=\"MOE_SKIN_TEMPLATE_BODYCONTENT\">"),
           let close = html.range(of: "</template>", range: open.upperBound..<html.endIndex) {
            return String(html[open.upperBound..<close.lowerBound])
        }
        // 2) 兜底：mw-content-text 起到 </body>（多余尾巴靠 CSS 隐藏）
        if let start = html.range(of: "id=\"mw-content-text\"") {
            let from = html[..<start.lowerBound].lastIndex(of: "<") ?? start.lowerBound
            return String(html[from...])
        }
        return html
    }

    private static func stripTags(_ html: String, tag: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)>|<\(tag)\\b[^>]*/>",
            options: [.caseInsensitive]) else { return html }
        return regex.stringByReplacingMatches(
            in: html, range: NSRange(html.startIndex..., in: html), withTemplate: "")
    }

    private static let css = """
    :root{color-scheme:light dark}
    body{font-family:-apple-system,"PingFang SC",sans-serif;font-size:17px;line-height:1.75;
         margin:0;padding:16px 18px 48px;color:#1c1c1e;background:#fff;word-break:break-word;
         -webkit-text-size-adjust:100%}
    @media (prefers-color-scheme:dark){body{color:#e8e8ea;background:#000}
      a{color:#7ab8ff} table{background:#1c1c1e!important;color:#e8e8ea!important}
      .infobox,.navbox,.wikitable{background:#1c1c1e!important}
      td,th{background:transparent!important;color:inherit!important}}
    a{color:#d6336c;text-decoration:none}
    img{max-width:100%;height:auto;border-radius:10px}
    table{max-width:100%!important;font-size:14px;border-collapse:collapse}
    .infobox{float:none!important;width:100%!important;margin:0 0 16px!important}
    .thumb{margin:12px auto;text-align:center}
    .thumbinner{margin:0 auto}
    h1.article-title{font-size:28px;margin:4px 0 14px}
    h2{font-size:22px;border-bottom:1px solid #8884;padding-bottom:6px}
    h3{font-size:19px}
    .heimu{background:#000;color:#000;border-radius:3px;padding:0 2px;cursor:pointer;
          transition:color .25s}
    .heimu.revealed{color:#fff}
    .heimu.revealed a{color:#fff}
    .wenzimohu{cursor:pointer;-webkit-tap-highlight-color:transparent}
    .wenzimohu.revealed{filter:blur(0)!important}
    .mw-editsection,.noprint,.printfooter,#catlinks,.ambox,.navbox,
    .mw-jump-link,#footer,#mw-navigation,.ad,.adsbygoogle{display:none!important}
    .reference{font-size:12px}
    .mw-parser-output{overflow-x:hidden}
    """

    private static let heimuScript = """
    document.addEventListener('click', function(ev){
      var spoiler = ev.target.closest ? ev.target.closest('.heimu, .wenzimohu') : null;
      var link = ev.target.closest ? ev.target.closest('a') : null;
      if (spoiler && !spoiler.classList.contains('revealed')) {
        ev.preventDefault(); ev.stopPropagation();
        spoiler.classList.add('revealed');
        return;
      }
      if (link && (link.getAttribute('href') || '').charAt(0) === '#') return;
      if (link && link.href) {
        ev.preventDefault(); ev.stopPropagation();
        if (window.webkit && window.webkit.messageHandlers.linkTap) {
          window.webkit.messageHandlers.linkTap.postMessage(link.href);
        } else {
          window.location.href = link.href;
        }
        return;
      }
      if (spoiler) {
        ev.preventDefault(); ev.stopPropagation();
        spoiler.classList.remove('revealed');
      }
    }, true);
    document.querySelectorAll('img').forEach(function(img){
      var ds = img.getAttribute('data-src') || img.getAttribute('data-lazy-src');
      if (ds && (!img.getAttribute('src') || img.src.indexOf('data:') === 0)) img.src = ds;
      img.loading = 'lazy';
    });
    """
}
