import UIKit
import WebKit

/// 两个学习页的 WKWebView：App 启动时各建一个、常驻内存，切换 tab 不重建、不丢勾选状态。
/// 只读网页内容（读学习进度），绝不往页面里注入改动。
@MainActor
final class WebViewStore: NSObject, ObservableObject {
    static let beisongURL = URL(string: "https://mmapr26.loc.cc/beisong.html")!
    static let tiyuURL = URL(string: "https://mmapr26.loc.cc/tiyu-fuxi.html")!

    let beisongWebView: WKWebView
    let tiyuWebView: WKWebView

    private weak var progressStore: ProgressStore?

    init(progressStore: ProgressStore? = nil) {
        self.progressStore = progressStore
        // 两个页面同源（mmapr26.loc.cc），共用一个进程池 + 默认数据存储，
        // 各自的 localStorage（beisong-v1 / tiyu-fuxi-v1）互不干扰。
        let pool = WKProcessPool()
        beisongWebView = WKWebView(frame: .zero, configuration: Self.makeConfig(pool: pool))
        tiyuWebView = WKWebView(frame: .zero, configuration: Self.makeConfig(pool: pool))
        super.init()
        beisongWebView.navigationDelegate = self
        tiyuWebView.navigationDelegate = self
        // 首次加载就忽略本地缓存：打开 App 就是线上最新内容
        beisongWebView.load(Self.freshRequest(Self.beisongURL))
        tiyuWebView.load(Self.freshRequest(Self.tiyuURL))
    }

    private static func makeConfig(pool: WKProcessPool) -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.processPool = pool
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        return config
    }

    /// 忽略本地缓存的请求（Firebase HTML 缓存 1 小时，不用它就可能看到旧内容）
    static func freshRequest(_ url: URL) -> URLRequest {
        URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
    }

    func webView(for page: WebTabView.Page) -> WKWebView {
        page == .beisong ? beisongWebView : tiyuWebView
    }

    func reload(page: WebTabView.Page) {
        let webView = webView(for: page)
        let url = page == .beisong ? Self.beisongURL : Self.tiyuURL
        webView.load(Self.freshRequest(url))
    }
}

extension WebViewStore: WKNavigationDelegate {
    /// 主页面加载完成 → 顺手刷新一次学习进度（我的页直接显示最新数字）
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        progressStore?.refreshAll(from: self)
    }

    /// 站内链接留在 App 里；站外链接用 Safari 打开
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        if url.host == "mmapr26.loc.cc" || url.host == nil {
            decisionHandler(.allow)
            return
        }
        if navigationAction.navigationType == .linkActivated {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
        } else {
            decisionHandler(.allow)
        }
    }
}
