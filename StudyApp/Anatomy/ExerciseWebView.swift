import SwiftUI
import WebKit

// MARK: - 训练动作独立页（2026-12-13）
//
// 学科体育下与「3D 解剖与训练」并列的第二入口：881 条训练动作按人体
// 结构分类（上肢/胸部/背部/核心/下肢/全身/拉伸与活动度）浏览，详情
// 大图 + 3D 动画同屏播放。页面是 anatomy-training-module 的第二入口
// exercises.html，与解剖页共用包内 AnatomyModule/ 资源与 anatomyapp://
// scheme（AnatomySchemeHandler），但会话独立：不共用 AnatomySession 的
// 预热实例，互不影响（解剖页的预热/超时/失败态口径保持不变）。
//
// 页面→原生上报走同一 script message 通道 `anatomy`（模块在
// ExercisePage.tsx 里上报 exercisePageReady / exerciseSelected /
// exercisePlaying），原生把最近一次上报写进 WebView 下方的状态条
// （标识 exercise.status、无障碍标签承载原始状态串），供 UI 测试轮询
// ——状态条必须在 WebView 区域之外独立排布（同解剖页的实测教训）。
// 兜底口径与解剖页一致：20 秒未收到 exercisePageReady、导航失败、或
// 内容进程二次终止 → 失败态（中文说明 + 重试 = 整只 WebView 重建）。

struct ExerciseWebViewScreen: View {
    @EnvironmentObject var display: DisplaySettings
    @ObservedObject private var session = ExerciseSession.shared
    // 必须直接观察 store（同 AnatomyWebViewScreen 的观察链教训）。
    @ObservedObject private var store = ExerciseSession.shared.store

    var body: some View {
        VStack(spacing: 0) {
            if case .failed(let message) = store.phase {
                failureView(message: message)
            } else {
                ExerciseWebView(session: session, pageZoom: display.webPageZoom)
                    .id(session.generation)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(spacing: 6) {
                Text(store.statusText)
                    .appFont(9)
                    .foregroundColor(AppTheme.secondaryText)
                    .lineLimit(1)
                    .accessibilityIdentifier("exercise.status")
                    .accessibilityLabel(store.status)
                Spacer()
            }
            .frame(minHeight: 16)
            .padding(.horizontal, 8)
            .background(AppTheme.pageBackground)
        }
        .navigationTitle("训练动作")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                FontSettingsButton()
            }
        }
        .background(AppTheme.pageBackground)
        .onAppear { session.beginScreenPresentation() }
        .onDisappear { session.endScreenPresentation() }
    }

    /// 失败态构造与解剖页同款（label 视图承载样式 + plain + 标识挂 Button 本体）。
    private func failureView(message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .appFont(36)
                .foregroundColor(AppTheme.secondaryText)
            Text("训练动作加载失败")
                .appFont(17, .semibold)
            Text(message)
                .appFont(14, .medium)
                .foregroundColor(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button { session.retry() } label: {
                Text("重试")
                    .appFont(15, .semibold)
                    .foregroundColor(.white)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                    .background(AppTheme.blue)
                    .cornerRadius(10)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("exercise.retry")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 页面上报的最近状态与加载阶段，由 Coordinator 在主线程写入。
final class ExerciseStatusStore: ObservableObject {
    enum Phase: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    @Published var status: String = "loading"
    @Published var phase: Phase = .loading

    var statusText: String {
        if case .failed = phase { return "加载失败，可点重试" }
        if status.hasPrefix("exercisePlaying") { return "动画播放中" }
        if status.hasPrefix("exerciseCategory") { return "已切换分类" }
        if status.hasPrefix("exerciseSelected") { return "已选中动作" }
        if status.hasPrefix("exercisePageReady") { return "动作目录已就绪" }
        return "本地资源加载状态"
    }

    func note(_ newStatus: String) {
        if status != newStatus { status = newStatus }
        if newStatus.hasPrefix("exercisePageReady"), phase != .loaded {
            phase = .loaded
        }
    }

    func fail(_ message: String) {
        status = "failed"
        phase = .failed(message)
    }

    func resetForLoad() {
        status = "loading"
        phase = .loading
    }
}

// MARK: - WebView 会话（独立于 AnatomySession，无预热）
//
// 训练动作页是列表页，首帧不加载大模型（详情默认动作的动画按需加载），
// 不需要解剖页那套预热；离开页面即销毁实例释放内存，下次打开重建。
// iPad 侧栏切换时详情区会重挂本页，同一会话实例在屏期间复用、不重载。

@MainActor
final class ExerciseSession: ObservableObject {
    static let shared = ExerciseSession()

    let store = ExerciseStatusStore()
    @Published private(set) var generation = 0

    private(set) var webView: WKWebView?
    private var coordinator: Coordinator?
    private var timeoutTask: Task<Void, Never>?
    private var didAutoReloadAfterTerminate = false
    private(set) var isInScreen = false

    static var loadTimeoutSeconds: TimeInterval {
        ProcessInfo.processInfo.arguments.contains("-uitest-exercise-failfast") ? 3 : 20
    }

    /// 入口 URL：包内 AnatomyModule/exercises.html；
    /// UI 测试带 -uitest-exercise-broken 时指向不存在的页面验失败态。
    static var entryURL: URL {
        if ProcessInfo.processInfo.arguments.contains("-uitest-exercise-broken") {
            return URL(string: "\(AnatomySchemeHandler.scheme)://app/__missing_for_test__.html")!
        }
        return URL(string: "\(AnatomySchemeHandler.scheme)://app/exercises.html")!
    }

    @discardableResult
    func ensureWebView() -> WKWebView {
        if let webView { return webView }
        let coord = Coordinator(store: store)
        coord.session = self
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(AnatomySchemeHandler.shared,
                                   forURLScheme: AnatomySchemeHandler.scheme)
        config.userContentController.add(coord, name: "anatomy")
        config.userContentController.add(coord, name: "anatomyLog")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = coord
        webView.accessibilityIdentifier = "exercise.webview"
#if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
#endif
        self.coordinator = coord
        self.webView = webView
        didAutoReloadAfterTerminate = false
        store.resetForLoad()
        AppLog.event(.webview, "exerciseWebViewCreated generation=\(generation)")
        webView.load(URLRequest(url: Self.entryURL))
        scheduleLoadTimeout()
        return webView
    }

    private func destroyWebView() {
        timeoutTask?.cancel()
        timeoutTask = nil
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.removeFromSuperview()
        webView = nil
        coordinator = nil
    }

    func retry() {
        destroyWebView()
        generation += 1
        AppLog.event(.webview, "exerciseRetryRebuild generation=\(generation)")
        _ = ensureWebView()
    }

    private func scheduleLoadTimeout() {
        timeoutTask?.cancel()
        let seconds = Self.loadTimeoutSeconds
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            if self.store.phase != .loaded, self.webView != nil {
                AppLog.error(.webview, "exerciseLoadTimeout seconds=\(Int(seconds))")
                self.store.fail("动作目录加载超时（\(Int(seconds)) 秒未完成）。请确认设备存储空间充足后点重试。")
            }
        }
    }

    fileprivate func notePageReady() {
        timeoutTask?.cancel()
        timeoutTask = nil
    }

    fileprivate func noteNavigationFailed(kind: String) {
        AppLog.error(.webview, "exerciseNavigationFailed kind=\(kind)")
        store.fail("页面加载失败（\(kind)）。请点重试重新加载。")
    }

    fileprivate func noteContentProcessTerminated() {
        AppLog.error(.webview, "exerciseContentProcessTerminated autoReloaded=\(didAutoReloadAfterTerminate)")
        store.note("contentProcessTerminated")
        guard let webView else { return }
        if !didAutoReloadAfterTerminate {
            didAutoReloadAfterTerminate = true
            store.resetForLoad()
            webView.load(URLRequest(url: Self.entryURL))
            scheduleLoadTimeout()
        } else {
            store.fail("页面进程被系统回收，重试后仍无法恢复。请点重试重新加载。")
        }
    }

    func beginScreenPresentation() {
        isInScreen = true
        if webView == nil { _ = ensureWebView() }
    }

    func endScreenPresentation() {
        isInScreen = false
        // 离开训练动作页即销毁（无预热保活需求，释放播放器模型内存）。
        // SwiftUI 在侧栏切换时可能先 onDisappear 旧页再 onAppear 新页，
        // 销毁后重建只是多一次本地加载，可接受且状态干净。
        destroyWebView()
        store.resetForLoad()
    }

    // MARK: Coordinator

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private let store: ExerciseStatusStore
        weak var session: ExerciseSession?

        init(store: ExerciseStatusStore) {
            self.store = store
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            if message.name == "anatomyLog" {
                let level: String
                let text: String
                if let body = message.body as? [String: Any] {
                    level = body["level"] as? String ?? "error"
                    text = body["message"] as? String ?? ""
                } else {
                    level = "error"
                    text = String(describing: message.body)
                }
                let clipped = String(text.prefix(300))
                if level == "error" {
                    AppLog.error(.webview, "exerciseWebError \(clipped)")
                } else {
                    AppLog.event(.webview, "exerciseWebLog[\(level)] \(clipped)")
                }
                return
            }
            guard message.name == "anatomy",
                  let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }
            let key = body["key"] as? String
            let status = key.map { "\(type) \($0)" } ?? type
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.store.note(status)
                if status.hasPrefix("exercisePageReady") {
                    AppLog.event(.webview, "exercisePageReady")
                    self.session?.notePageReady()
                }
            }
            print("[Exercise] \(status)")
        }

        // 导航锁定：只允许 anatomyapp:// 本地模块导航（同解剖页口径）。
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url,
                  url.scheme == AnatomySchemeHandler.scheme else {
                if let scheme = navigationAction.request.url?.scheme {
                    AppLog.event(.webview, "exerciseExternalNavigationBlocked scheme=\(scheme)")
                }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let nsError = error as NSError
            guard nsError.code != NSURLErrorCancelled else { return }
            DispatchQueue.main.async { [weak self] in
                self?.session?.noteNavigationFailed(kind: "didFail \(nsError.code)")
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let nsError = error as NSError
            guard nsError.code != NSURLErrorCancelled else { return }
            DispatchQueue.main.async { [weak self] in
                self?.session?.noteNavigationFailed(kind: "provisional \(nsError.code)")
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            DispatchQueue.main.async { [weak self] in
                self?.session?.noteContentProcessTerminated()
            }
        }
    }
}

// MARK: - WKWebView 容器

struct ExerciseWebView: UIViewRepresentable {
    @ObservedObject var session: ExerciseSession
    /// 界面字号档位对应的页面缩放（DisplaySettings.webPageZoom，
    /// 0.92–1.25）；调档后 SwiftUI 重绘经 updateUIView 同步到
    /// 已打开的页面，即时生效、不重载模型。
    var pageZoom: CGFloat = 1

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        let webView = session.ensureWebView()
        applyPageZoom(webView)
        attach(webView, to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let webView = session.ensureWebView()
        applyPageZoom(webView)
        if webView.superview !== uiView {
            attach(webView, to: uiView)
        }
    }

    private func applyPageZoom(_ webView: WKWebView) {
        if abs(webView.pageZoom - pageZoom) > 0.001 {
            webView.pageZoom = pageZoom
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        uiView.subviews.forEach { $0.removeFromSuperview() }
    }

    private func attach(_ webView: WKWebView, to container: UIView) {
        if webView.superview === container { return }
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }
}
