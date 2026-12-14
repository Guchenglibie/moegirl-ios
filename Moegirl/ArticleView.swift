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
                ArticleWebView(html: html) { newTitle in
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
    let html: String
    var onInternalLink: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onInternalLink: onInternalLink) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let script = WKUserScript(source: Self.pruneScript,
                                  injectionTime: .atDocumentEnd,
                                  forMainFrameOnly: true)
        config.userContentController.addUserScript(script)
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        webView.loadHTMLString(Self.wrap(html), baseURL: URL(string: MoegirlAPI.base + "/"))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        var onInternalLink: (String) -> Void
        init(onInternalLink: @escaping (String) -> Void) { self.onInternalLink = onInternalLink }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard navigationAction.navigationType == .linkActivated,
                  let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            let host = url.host ?? ""
            if host.hasSuffix("moegirl.org.cn") {
                // 站内链接：取路径为条目标题，app 内跳转
                var title = url.path.removingPercentEncoding ?? ""
                if title.hasPrefix("/") { title.removeFirst() }
                if title.hasPrefix("index.php") || title.isEmpty {
                    decisionHandler(.cancel)
                    return
                }
                decisionHandler(.cancel)
                onInternalLink(title.replacingOccurrences(of: "_", with: " "))
            } else {
                decisionHandler(.cancel)
                UIApplication.shared.open(url)
            }
        }
    }

    private static func wrap(_ html: String) -> String {
        // 在原页面 head 注入清理样式；正文由 pruneScript 提取
        let style = "<style>\(css)</style>"
        if let range = html.range(of: "</head>") {
            return html.replacingCharacters(in: range, with: style + "</head>")
        }
        return style + html
    }

    private static let css = """
    :root{color-scheme:light dark}
    body{font-family:-apple-system,"PingFang SC",sans-serif;font-size:17px;line-height:1.75;
         margin:0;padding:16px 18px 48px;color:#1c1c1e;background:#fff;word-break:break-word}
    @media (prefers-color-scheme:dark){body{color:#e8e8ea;background:#000}
      a{color:#7ab8ff} table{background:#1c1c1e!important;color:#e8e8ea!important}
      .infobox,.navbox,.wikitable{background:#1c1c1e!important}}
    a{color:#d6336c;text-decoration:none}
    img{max-width:100%;height:auto;border-radius:10px}
    table{max-width:100%!important;font-size:14px}
    .infobox{float:none!important;width:100%!important;margin:0 0 16px!important}
    .thumb{margin:12px auto;text-align:center}
    .thumbinner{margin:0 auto}
    h1{font-size:26px} h2{font-size:22px;border-bottom:1px solid #8884;padding-bottom:6px}
    h3{font-size:19px}
    .heimu{background:#000;color:#000;border-radius:3px;padding:0 2px;cursor:pointer;
          transition:color .25s}
    .heimu.revealed{color:#fff}
    .mw-editsection,.noprint,.printfooter,#catlinks,.ambox{display:none!important}
    .reference{font-size:12px}
    """

    private static let pruneScript = """
    (function(){
      var content = document.getElementById('mw-content-text');
      if (content) {
        var title = document.getElementById('firstHeading');
        document.body.innerHTML = '';
        if (title) document.body.appendChild(title);
        document.body.appendChild(content);
      }
      // 去掉编辑链接、广告与杂项
      document.querySelectorAll('.mw-editsection, .ad, .adsbygoogle, ins, iframe, script')
        .forEach(function(e){ e.remove(); });
      // 懒加载图片补 src
      document.querySelectorAll('img').forEach(function(img){
        var ds = img.getAttribute('data-src') || img.getAttribute('data-lazy-src');
        if (ds && (!img.src || img.src.indexOf('data:') === 0)) img.src = ds;
        img.removeAttribute('srcset');
        img.loading = 'lazy';
      });
      // 黑幕点击显示/隐藏
      document.querySelectorAll('.heimu').forEach(function(e){
        e.addEventListener('click', function(ev){
          ev.preventDefault(); ev.stopPropagation();
          e.classList.toggle('revealed');
        });
      });
    })();
    """
}
