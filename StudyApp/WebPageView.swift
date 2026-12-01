import SwiftUI
import WebKit

// MARK: - v2.2.0：3D 页面（只给三维肌肉图 / 人体图谱用，不包整个网页）
///
/// 最小 WKWebView 包装：只打开指定的两个页面，不离开 App。
/// 3D 模型旋转、标注点按都在网页里完成，WKWebView 原生支持 WebGL；
/// 不开网页内前进后退手势，App 返回按钮/手势永远可用。

struct WebPageScreen: View {
    let url: URL
    let title: String
    @State private var isLoading = true

    var body: some View {
        ZStack {
            WebPageView(url: url, isLoading: $isLoading)
            if isLoading {
                ProgressView()
                    .progressViewStyle(.circular)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .background(AppTheme.pageBackground)
    }
}

struct WebPageView: UIViewRepresentable {
    let url: URL
    @Binding var isLoading: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        var isLoading: Binding<Bool>

        init(isLoading: Binding<Bool>) {
            self.isLoading = isLoading
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            isLoading.wrappedValue = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoading.wrappedValue = false
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            isLoading.wrappedValue = false
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            isLoading.wrappedValue = false
        }
    }
}

// MARK: - 3D 页面地址

enum Study3DPages {
    static let muscle = URL(string: "https://mmapr26.loc.cc/muscle-3d.html")!
    static let atlas = URL(string: "https://mmapr26.loc.cc/atlas/")!
}
