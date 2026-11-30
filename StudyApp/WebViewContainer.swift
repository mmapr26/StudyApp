import SwiftUI
import UIKit
import WebKit

/// 两个学习页的 tab：WKWebView + 下拉刷新 + 右下角悬浮刷新按钮（参考图右下角浮钮同款）。
/// 内容同步全自动：首次加载和每次刷新都忽略本地缓存，网页改完、打开 App 就是新内容。
struct WebTabView: View {
    enum Page {
        case beisong
        case tiyu

        var title: String {
            switch self {
            case .beisong: return "教基背诵清单"
            case .tiyu: return "学科体育复习"
            }
        }
    }

    let page: Page
    @EnvironmentObject var webStore: WebViewStore

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            WebViewRepresentable(
                webView: webStore.webView(for: page),
                onRefresh: { webStore.reload(page: page) }
            )
            // 悬浮刷新按钮：点一下重新拉最新内容（忽略缓存）
            Button(action: { webStore.reload(page: page) }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(AppTheme.blue)
                    .frame(width: 52, height: 52)
                    .background(Color.white)
                    .clipShape(Circle())
                    .shadow(color: .black.opacity(0.15), radius: 6, x: 0, y: 2)
            }
            .padding(.trailing, 16)
            .padding(.bottom, 16)
            .accessibilityLabel("刷新页面")
        }
    }
}

/// 包一层常驻的 WKWebView（不重建，不丢页面状态）；只挂下拉刷新，不注入任何 JS。
struct WebViewRepresentable: UIViewRepresentable {
    let webView: WKWebView
    let onRefresh: () -> Void

    func makeUIView(context: Context) -> WKWebView {
        if webView.scrollView.refreshControl == nil {
            let refresh = UIRefreshControl()
            refresh.addTarget(
                context.coordinator,
                action: #selector(Coordinator.didPullToRefresh),
                for: .valueChanged
            )
            webView.scrollView.refreshControl = refresh
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onRefresh: onRefresh)
    }

    final class Coordinator: NSObject {
        let onRefresh: () -> Void

        init(onRefresh: @escaping () -> Void) {
            self.onRefresh = onRefresh
        }

        @objc func didPullToRefresh(_ sender: UIRefreshControl) {
            onRefresh()
            // 兜底：1.5 秒后收起转圈（页面加载完一般更快）
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                sender.endRefreshing()
            }
        }
    }
}

/// 我的页里「三维肌肉图 / 人体图谱」用的站内小网页：单独建一个临时 WebView，用完即弃。
struct SimpleWebView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKNavigationDelegate {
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
            } else if navigationAction.navigationType == .linkActivated {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }
    }
}
