import SwiftUI
import WebKit

// MARK: - v2.2.0：3D 页面（只给三维肌肉图 / 人体图谱用，不包整个网页）
//
// 最小 WKWebView 包装：只打开指定的两个页面，不离开 App。
// 3D 模型旋转、标注点按都在网页里完成，WKWebView 原生支持 WebGL；
// 不开网页内前进后退手势，App 返回按钮/手势永远可用。
//
// v2.8.4（用户真机反馈人体图谱白屏）：原先加载失败/脚本异常时只停转圈、
// 留一片白屏，没有任何提示和恢复手段。这版加：
// 1. 加载失败（didFail / didFailProvisional）→ 明确错误提示 + 重新加载 + Safari 打开；
// 2. Web 内容进程被系统终止（大页面内存压力下会发生）→ 自动重新加载一次；
// 3. 空白看门狗：导航完成后两次 evaluateJavaScript 检查页面是否真的渲染出
//    内容（正文文本 / canvas / #root 子节点全为空 = 白屏），白屏则亮出错误层，
//    不再让用户对着白屏干等；
// 4. 配置补强：允许 JS 自动开窗、内容 JS、媒体免手势播放。

struct WebPageScreen: View {
    let url: URL
    let title: String
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var reloadToken = 0
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            WebPageView(url: url, isLoading: $isLoading,
                        loadError: $loadError, reloadToken: reloadToken)
            if isLoading && loadError == nil {
                ProgressView()
                    .progressViewStyle(.circular)
            }
            if let loadError {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .appFont(30)
                        .foregroundColor(AppTheme.secondaryText)
                    Text(loadError)
                        .appFont(14, .medium)
                        .foregroundColor(AppTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    HStack(spacing: 12) {
                        Button("重新加载") {
                            self.loadError = nil
                            isLoading = true
                            reloadToken += 1
                        }
                        .buttonStyle(.borderedProminent)
                        .appFont(15, .semibold)
                        .accessibilityIdentifier("webpage.retry")
                        Button("用 Safari 打开") {
                            openURL(url)
                        }
                        .buttonStyle(.bordered)
                        .appFont(15, .semibold)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(AppTheme.pageBackground)
                .accessibilityIdentifier("webpage.error")
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .background(AppTheme.pageBackground)
        .accessibilityIdentifier("webpage.screen")
    }
}

struct WebPageView: UIViewRepresentable {
    let url: URL
    @Binding var isLoading: Bool
    @Binding var loadError: String?
    let reloadToken: Int

    /// v2.8.5：本视图只加载三维肌肉图 / 人体图谱两个模型页。网站端图谱
    /// 换了修复版脚本后，WebView 本地缓存里可能还留着旧 HTML（站点缓存
    /// 约 1 小时），真机上会继续打开旧页。故这两个页面的请求一律绕过
    /// 本地缓存取新 HTML；其他网页不走本视图，不受影响。
    static func modelPageRequest(url: URL) -> URLRequest {
        URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading, loadError: $loadError)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        context.coordinator.lastReloadToken = reloadToken
#if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
#endif
        webView.load(Self.modelPageRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            uiView.load(Self.modelPageRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var isLoading: Binding<Bool>
        var loadError: Binding<String?>
        var lastReloadToken = 0
        private var watchdogWorkItems: [DispatchWorkItem] = []
        private var didAutoReloadAfterTerminate = false

        init(isLoading: Binding<Bool>, loadError: Binding<String?>) {
            self.isLoading = isLoading
            self.loadError = loadError
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            cancelWatchdog()
            isLoading.wrappedValue = true
            loadError.wrappedValue = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoading.wrappedValue = false
            scheduleWatchdog(webView: webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            reportFailure(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            reportFailure(error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            // 内容进程被系统回收（大 3D 页面内存压力）：自动重载一次；
            // 若重载后仍白屏，看门狗会亮错误层让用户手动重试。
            guard !didAutoReloadAfterTerminate else { return }
            didAutoReloadAfterTerminate = true
            isLoading.wrappedValue = true
            if let currentURL = webView.url {
                webView.load(WebPageView.modelPageRequest(url: currentURL))
            } else {
                webView.reload()
            }
        }

        private func reportFailure(_ error: Error) {
            isLoading.wrappedValue = false
            let nsError = error as NSError
            // -999 是被新导航取消，不算失败
            guard nsError.code != NSURLErrorCancelled else { return }
            loadError.wrappedValue = "页面加载失败：\(nsError.localizedDescription)"
        }

        // MARK: 空白看门狗

        private func cancelWatchdog() {
            watchdogWorkItems.forEach { $0.cancel() }
            watchdogWorkItems = []
        }

        private func scheduleWatchdog(webView: WKWebView) {
            cancelWatchdog()
            // 3D 页面脚本与数据较大，给足渲染时间：3 秒初查、8 秒定论。
            for delay in [3.0, 8.0] {
                let item = DispatchWorkItem { [weak self, weak webView] in
                    guard let self, let webView else { return }
                    self.checkRendered(webView: webView, isFinal: delay > 5)
                }
                watchdogWorkItems.append(item)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
            }
        }

        private func checkRendered(webView: WKWebView, isFinal: Bool) {
            let script = """
            (function() {
              var b = document.body;
              if (!b) return true;
              var text = (b.innerText || '').trim();
              var canvases = document.querySelectorAll('canvas').length;
              var root = document.getElementById('root');
              var rootKids = root ? root.childElementCount : 0;
              return (text.length === 0 && canvases === 0 && rootKids === 0);
            })()
            """
            webView.evaluateJavaScript(script) { [weak self] result, _ in
                guard let self, isFinal else { return }
                if let blank = result as? Bool, blank {
                    self.isLoading.wrappedValue = false
                    if self.loadError.wrappedValue == nil {
                        self.loadError.wrappedValue = "页面打开了但没有内容（可能是页面脚本异常或网络不稳）。可以重新加载，或用 Safari 打开试试。"
                    }
                }
            }
        }
    }
}

// MARK: - 3D 页面地址

enum Study3DPages {
    static let muscle = URL(string: "https://mmapr26.loc.cc/muscle-3d.html")!
    static let atlas = URL(string: "https://mmapr26.loc.cc/atlas/")!
}
