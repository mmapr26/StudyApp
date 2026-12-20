import SwiftUI
import WebKit

// MARK: - v2.10.0：3D 解剖与训练（anatomy-training-module 离线集成）
//
// React+Vite 构建的解剖训练模块整包打进 App（仓库根 AnatomyModule/，
// pbxproj 里是蓝色文件夹引用，包内保留目录结构），打开时经自定义
// scheme `anatomyapp://` 从包内加载，断网可用：
//   anatomyapp://app/index.html        → AnatomyModule/index.html
//   anatomyapp://app/assets/*          → AnatomyModule/assets/*
//   anatomyapp://app/models/*.glb      → AnatomyModule/models/*
//   anatomyapp://app/animations/*.glb  → AnatomyModule/animations/*
// 页面用相对路径（vite base './'）引用资源，scheme handler 按请求路径
// 映射到包内 AnatomyModule 目录，不改页面文件。
//
// 页面→原生上报走 WKScriptMessageHandler `anatomy`（模块在
// AnatomyModule.tsx 里挂载/模型加载完成/点击结构时 postMessage，
// 普通浏览器里无此句柄则静默）。原生把最近一次上报写进 WebView
// 下方的原生状态条（标识 anatomy.status、无障碍标签承载原始状态串），
// 供 UI 测试轮询 modelLoaded——状态条必须在 WebView 区域之外独立
// 排布，叠在 WebView 上会被无障碍树吞掉（v2.9.0 金丝雀实测教训）。
//
// P1-5/P1-6/P1-9/P2-12（2026-12 优化批）：
// - 兜底：20 秒未收到 modelLoaded、或导航失败、或内容进程二次终止 →
//   失败态（中文说明 + 重试，重试 = 整只 WebView 重建），禁止无限“加载中”。
// - 导航锁定：WKNavigationDelegate 只允许 anatomyapp:// 导航，
//   http/https 等外部导航一律 cancel（模块内 CC 署名外链点按无反应）。
// - 日志桥：新增 script message 通道 `anatomyLog`（原生接收端已就绪）；
//   网页侧需配合接入：在模块入口把 window.onerror 与 console.error 转发为
//   window.webkit.messageHandlers.anatomyLog.postMessage({level, message})，
//   原生收到后写入 AppLog(webview)。网页侧改动不在本批范围。
// - 预热：见 AnatomySession / AnatomyPrewarmHost 的注释。

struct AnatomyWebViewScreen: View {
    @EnvironmentObject var display: DisplaySettings
    @ObservedObject private var session = AnatomySession.shared
    // 必须直接观察 store：SwiftUI 不传递观察嵌套 ObservableObject——只观察
    // session 时 store.note/fail 改了 @Published 也不会触发本视图重渲染，
    // 状态条标签会永远停在首帧 "loading"、失败视图永远不出现
    // （v2.12.0 CI 两条解剖 UI 测试实测：240 秒标签恒 loading、无重试按钮）。
    // v2.11 及以前本视图以 @StateObject 直接持有 store，观察链是通的。
    @ObservedObject private var store = AnatomySession.shared.store

    var body: some View {
        VStack(spacing: 0) {
            if case .failed(let message) = store.phase {
                failureView(message: message)
            } else {
                AnatomyWebView(session: session, pageZoom: display.webPageZoom)
                    .id(session.generation)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            // 低调状态条：可见文字只是友好文案，原始状态串放无障碍标签。
            HStack(spacing: 6) {
                Text(store.statusText)
                    .appFont(9)
                    .foregroundColor(AppTheme.secondaryText)
                    .lineLimit(1)
                    .accessibilityIdentifier("anatomy.status")
                    .accessibilityLabel(store.status)
                Spacer()
            }
            .frame(minHeight: 16)
            .padding(.horizontal, 8)
            .background(AppTheme.pageBackground)
        }
        .navigationTitle("3D 解剖与训练")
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

    /// P1-5 失败态：说明 + 重试（重建 WebView）。标识 anatomy.retry 供 UI 测试定位。
    /// 构造注意（v2.13.0 CI 三轮实测教训）：标题式 Button("重试") + 默认样式
    /// + 外层 VStack 挂容器标识的组合下，按钮按标识 anatomy.retry 永远查不到
    ///（按钮按文字标签可查、失败视图确定已渲染）。改为本 App 内已验证可查的
    /// 构造：label 视图承载全部视觉样式 + .buttonStyle(.plain) + 标识挂
    /// Button 本体最后；容器不再挂标识。视觉与行为与原构造一致。
    private func failureView(message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .appFont(36)
                .foregroundColor(AppTheme.secondaryText)
            Text("3D 模型加载失败")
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
            .accessibilityIdentifier("anatomy.retry")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 页面上报的最近状态（原始串）与加载阶段，由 Coordinator 在主线程写入。
final class AnatomyStatusStore: ObservableObject {
    enum Phase: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    /// 初始值保证状态条从第一帧就在无障碍树里，测试不用等元素出现。
    @Published var status: String = "loading"
    @Published var phase: Phase = .loading

    /// 状态条上给人看的友好文案（原始串只进无障碍标签）。
    var statusText: String {
        if case .failed = phase { return "加载失败，可点重试" }
        if status.hasPrefix("modelLoaded") { return "模型已就绪" }
        if status.hasPrefix("structure") { return "已选中结构" }
        if status.hasPrefix("ready") { return "页面已就绪" }
        return "本地资源加载状态"
    }

    func note(_ newStatus: String) {
        if status != newStatus { status = newStatus }
        if newStatus.hasPrefix("modelLoaded"), phase != .loaded {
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

// MARK: - WebView 会话（预热与正式打开共用同一实例）
//
// P2-12 预热：进入学科体育 Tab 后空闲时预创建 WKWebView 并预加载入口页，
// 正式打开时复用同一实例（同一 scheme handler、同一状态 store）；
// 若预热已 modelLoaded，打开即直接呈现，不再重走加载。
//
// 为什么预热必须挂在真实窗口层级里：离窗（从未 addSubview 到窗口）的
// WKWebView 其内容进程会被系统节流/挂起，JS 与资源加载会停摆，
// 预热等于白做（历史教训）。所以预热实例由 AnatomyPrewarmHost 挂在
// TiyuView 的视图层级底部（1pt、近透明、不接受点按），保证它在窗口里
// 真实运行；正式打开时 addSubview 只是换父视图，不重建不重载。
// 预热范围只在体育 Tab 生命周期内：宿主 dismantle 且正式页未打开时
// 销毁实例释放内存，不做跨 Tab 常驻保活。

@MainActor
final class AnatomySession: ObservableObject {
    static let shared = AnatomySession()

    let store = AnatomyStatusStore()
    /// WebView 代数：重试重建时 +1，正式页用它做 .id 强制重挂。
    @Published private(set) var generation = 0

    private(set) var webView: WKWebView?
    private var coordinator: Coordinator?
    private var timeoutTask: Task<Void, Never>?
    private var prewarmTask: Task<Void, Never>?
    private var didAutoReloadAfterTerminate = false
    /// 正式页当前是否在屏（在屏时预热宿主 teardown 不能销毁实例）。
    private(set) var isInScreen = false
    /// 预热宿主当前挂载的容器（正式页关闭后可把实例挂回去继续保热）。
    weak var prewarmContainer: UIView?

    /// 加载超时：正常 20 秒；UI 测试失败态用例带 -uitest-anatomy-failfast 时 3 秒。
    static var loadTimeoutSeconds: TimeInterval {
        ProcessInfo.processInfo.arguments.contains("-uitest-anatomy-failfast") ? 3 : 20
    }

    /// 入口 URL：UI 测试带 -uitest-anatomy-broken 时故意指向不存在的页面，
    /// 让“无 modelLoaded → 超时进失败态”这条路径可达（正常包内资源不会坏）。
    static var entryURL: URL {
        if ProcessInfo.processInfo.arguments.contains("-uitest-anatomy-broken") {
            return URL(string: "\(AnatomySchemeHandler.scheme)://app/__missing_for_test__.html")!
        }
        return AnatomySchemeHandler.entryURL
    }

    // MARK: 实例生命周期

    /// 取得（必要时创建）共享 WebView 实例并开始加载。创建即加载入口页。
    @discardableResult
    func ensureWebView() -> WKWebView {
        if let webView { return webView }
        let coord = Coordinator(store: store)
        coord.session = self
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(AnatomySchemeHandler.shared,
                                   forURLScheme: AnatomySchemeHandler.scheme)
        config.userContentController.add(coord, name: "anatomy")
        // P1-6 日志桥接收端：网页侧 onerror/console.error 转发到此通道。
        config.userContentController.add(coord, name: "anatomyLog")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = coord
        webView.accessibilityIdentifier = "anatomy.webview"
        // 注意：不要再设 accessibilityElementsHidden——v2.10.0 当时为让整屏
        // 快照变轻砍掉过 WebView 的无障碍树，但 v2.13.2 的 UI 测试需要走
        // 页面内元素（点模型出卡、播放动画按钮），AX 树隐藏时 app.webViews
        // 根本不存在、测试无从定位（v2.13.2 首轮 CI 三次实测失败）。
        // 状态标记 anatomy.status 的读取靠原生状态条 + 宽松超时（60s/240s）
        // 兜底，不再靠隐藏 AX 树换快照速度。
#if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
#endif
        self.coordinator = coord
        self.webView = webView
        didAutoReloadAfterTerminate = false
        store.resetForLoad()
        AppLog.event(.webview, "webViewCreated generation=\(generation)")
        webView.load(URLRequest(url: Self.entryURL))
        scheduleLoadTimeout()
        return webView
    }

    /// 销毁当前实例（内容进程、JS 状态一并释放）。
    private func destroyWebView() {
        timeoutTask?.cancel()
        timeoutTask = nil
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.removeFromSuperview()
        webView = nil
        coordinator = nil
    }

    /// P1-5 重试 = 重建 WebView：销毁旧实例、代数 +1、新建并重新加载。
    func retry() {
        destroyWebView()
        generation += 1
        AppLog.event(.webview, "retryRebuild generation=\(generation)")
        _ = ensureWebView()
    }

    // MARK: 加载超时兜底（P1-5）

    private func scheduleLoadTimeout() {
        timeoutTask?.cancel()
        let seconds = Self.loadTimeoutSeconds
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            if self.store.phase != .loaded, self.webView != nil {
                AppLog.error(.webview, "loadTimeout seconds=\(Int(seconds))")
                self.store.fail("模型加载超时（\(Int(seconds)) 秒未完成）。请确认设备存储空间充足后点重试。")
            }
        }
    }

    fileprivate func noteModelLoaded() {
        timeoutTask?.cancel()
        timeoutTask = nil
    }

    fileprivate func noteNavigationFailed(kind: String) {
        AppLog.error(.webview, "navigationFailed kind=\(kind)")
        store.fail("页面加载失败（\(kind)）。请点重试重新加载。")
    }

    fileprivate func noteContentProcessTerminated() {
        AppLog.error(.webview, "contentProcessTerminated autoReloaded=\(didAutoReloadAfterTerminate)")
        store.note("contentProcessTerminated")
        guard let webView else { return }
        if !didAutoReloadAfterTerminate {
            // 大 3D 页面内存压力下内容进程可能被系统回收：自动重载一次。
            didAutoReloadAfterTerminate = true
            store.resetForLoad()
            webView.load(URLRequest(url: Self.entryURL))
            scheduleLoadTimeout()
        } else {
            store.fail("页面进程被系统回收，重试后仍无法恢复。请点重试重新加载。")
        }
    }

    // MARK: 正式页呈现

    func beginScreenPresentation() {
        isInScreen = true
        // 互斥：解剖模块打开时销毁保活的人体图谱实例，避免两个大
        // WebGL 页面同时驻留挤内存（图谱侧对称处理，见 AtlasSession）。
        AtlasSession.shared.destroyWebView()
        // 预热实例若还在加载中，超时计时沿用创建时启动的那一份；
        // 若预热已失败，失败态直接呈现在正式页（可重试）。
        if webView == nil { _ = ensureWebView() }
    }

    func endScreenPresentation() {
        isInScreen = false
        // 回到体育 Tab 时若预热宿主还在，把实例挂回宿主保持热状态；
        // 宿主不在（已离开体育 Tab）则由宿主 teardown 路径销毁。
        if let container = prewarmContainer, let webView, webView.superview == nil {
            attach(webView, to: container)
        }
    }

    // MARK: 预热（P2-12）

    /// 空闲预热：宿主挂载后延迟一小段再创建实例，避免和 Tab 首帧渲染抢资源。
    func schedulePrewarm() {
        // UI 测试以 -uitest-finger-draw 启动（既有约定）：此时不预热，
        // 避免预热实例干扰既有断言（如 v2.9.0 移除验证断言 App 内无 WebView）；
        // 正式打开 3D 页时仍按需创建实例，不受影响。
        guard !ProcessInfo.processInfo.arguments.contains("-uitest-finger-draw") else { return }
        guard webView == nil, prewarmTask == nil else { return }
        prewarmTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled, let self else { return }
            self.prewarmTask = nil
            guard self.prewarmContainer != nil else { return }
            let webView = self.ensureWebView()
            if let container = self.prewarmContainer {
                self.attach(webView, to: container)
            }
            AppLog.event(.webview, "prewarmStarted")
        }
    }

    func cancelScheduledPrewarm() {
        prewarmTask?.cancel()
        prewarmTask = nil
    }

    /// 预热宿主 dismantle：正式页不在屏才销毁（体育 Tab 生命周期结束）。
    func teardownPrewarmIfIdle() {
        cancelScheduledPrewarm()
        prewarmContainer = nil
        guard !isInScreen else { return }
        if webView != nil {
            destroyWebView()
            store.resetForLoad()
            AppLog.event(.webview, "prewarmTeardown")
        }
    }

    /// 把 WebView 挂进容器（预热宿主或正式页容器共用）：约束铺满，父视图切换不重建。
    func attach(_ webView: WKWebView, to container: UIView) {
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

    // MARK: Coordinator

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private let store: AnatomyStatusStore
        weak var session: AnatomySession?

        init(store: AnatomyStatusStore) {
            self.store = store
        }

        // 页面上报：{type:'ready'} / {type:'modelLoaded', key} /
        // {type:'structure', key} → 状态串原样拼好写进 store。
        // 日志桥（anatomyLog）：{level:'error'|'warn'|'log', message:'...'} →
        // 写入 AppLog(webview)；message 截断 300 字，只记模块错误文本。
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
                    AppLog.error(.webview, "webError \(clipped)")
                } else {
                    AppLog.event(.webview, "webLog[\(level)] \(clipped)")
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
                if status.hasPrefix("modelLoaded") {
                    AppLog.event(.webview, "modelLoaded")
                    self.session?.noteModelLoaded()
                }
            }
            print("[Anatomy] \(status)")
        }

        // P1-9 导航锁定：只允许 anatomyapp:// 本地模块导航；
        // http/https 等外部导航（CC 署名外链等）一律 cancel，点按无反应、不跳出。
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url,
                  url.scheme == AnatomySchemeHandler.scheme else {
                if let scheme = navigationAction.request.url?.scheme {
                    AppLog.event(.webview, "externalNavigationBlocked scheme=\(scheme)")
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

// MARK: - WKWebView 容器（正式页：把共享实例挂进本页容器）

struct AnatomyWebView: UIViewRepresentable {
    @ObservedObject var session: AnatomySession
    /// 界面字号档位对应的页面缩放（DisplaySettings.webPageZoom，
    /// 0.92–1.25）；调档后 SwiftUI 重绘经 updateUIView 同步到
    /// 已打开的页面，即时生效、不重载模型。
    var pageZoom: CGFloat = 1

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        let webView = session.ensureWebView()
        applyPageZoom(webView)
        session.attach(webView, to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        // SwiftUI 重绘不重载页面（模型 16MB，重载既慢又丢视角）；
        // 只保证共享实例仍挂在本容器里（预热宿主与正式页之间换父视图）。
        let webView = session.ensureWebView()
        applyPageZoom(webView)
        if webView.superview !== uiView {
            session.attach(webView, to: uiView)
        }
    }

    private func applyPageZoom(_ webView: WKWebView) {
        if abs(webView.pageZoom - pageZoom) > 0.001 {
            webView.pageZoom = pageZoom
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        // 实例由 AnatomySession 统一持有：这里只摘下视图，不销毁实例，
        // 回体育 Tab 后由预热宿主重新挂载保热（见 endScreenPresentation）。
        uiView.subviews.forEach { $0.removeFromSuperview() }
    }
}

// MARK: - 预热宿主（P2-12：挂在 TiyuView 层级底部 1pt 不可见层）
//
// 必须在真实窗口层级里预热的原因见 AnatomySession 注释：离窗 WebView
// 内容进程会被节流停摆。宿主本体 1×1pt、近透明、不接受点按，用户不可见；
// 随 TiyuView 生命周期挂载/销毁，预热范围只限体育 Tab 内。

struct AnatomyPrewarmHost: UIViewRepresentable {
    @ObservedObject var session = AnatomySession.shared

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = false
        DispatchQueue.main.async {
            session.prewarmContainer = container
            if let webView = session.webView, !session.isInScreen {
                session.attach(webView, to: container)
            }
            session.schedulePrewarm()
        }
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        session.prewarmContainer = uiView
        if let webView = session.webView, !session.isInScreen, webView.superview !== uiView {
            session.attach(webView, to: uiView)
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        Task { @MainActor in
            AnatomySession.shared.teardownPrewarmIfIdle()
        }
    }
}

// MARK: - 包内资源 scheme 处理器
//
// anatomyapp://app/<path> → 包内 AnatomyModule/<path>。文件夹引用保证
// AnatomyModule 以目录形式进 .app 根，resourceURL/AnatomyModule 即真身，
// 不需要旧 Web3D 那套「平铺后按文件名找」的兜底。
final class AnatomySchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "anatomyapp"
    static let shared = AnatomySchemeHandler()
    static let entryURL = URL(string: "\(scheme)://app/index.html")!

    private static let mimeTypes: [String: String] = [
        "html": "text/html; charset=utf-8",
        "js": "text/javascript; charset=utf-8",
        "mjs": "text/javascript; charset=utf-8",
        "css": "text/css; charset=utf-8",
        "json": "application/json",
        "glb": "model/gltf-binary",
        "svg": "image/svg+xml",
        "png": "image/png",
        "jpg": "image/jpeg",
        "jpeg": "image/jpeg",
        "wasm": "application/wasm",
        "bin": "application/octet-stream",
        "txt": "text/plain; charset=utf-8",
    ]

    private static let rootURL: URL? =
        Bundle.main.resourceURL?.appendingPathComponent("AnatomyModule", isDirectory: true)

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let requestURL = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "anatomyapp", code: -1))
            return
        }
        // 文件读取放后台队列，不堵主线程；最大的模型约 8MB，整读整发足够。
        DispatchQueue.global(qos: .userInitiated).async {
            guard let fileURL = Self.fileURL(for: requestURL) else {
                let response = HTTPURLResponse(url: requestURL, statusCode: 404,
                                               httpVersion: "HTTP/1.1",
                                               headerFields: ["Content-Length": "0"])!
                urlSchemeTask.didReceive(response)
                urlSchemeTask.didFinish()
                return
            }
            do {
                let data = try Data(contentsOf: fileURL)
                let ext = fileURL.pathExtension.lowercased()
                let headers: [String: String] = [
                    "Content-Type": Self.mimeTypes[ext] ?? "application/octet-stream",
                    "Content-Length": "\(data.count)",
                    "Access-Control-Allow-Origin": "*",
                    "Cache-Control": "no-cache",
                ]
                let response = HTTPURLResponse(url: requestURL, statusCode: 200,
                                               httpVersion: "HTTP/1.1",
                                               headerFields: headers)!
                urlSchemeTask.didReceive(response)
                urlSchemeTask.didReceive(data)
                urlSchemeTask.didFinish()
            } catch {
                urlSchemeTask.didFailWithError(NSError(domain: "anatomyapp", code: -1))
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // 响应在后台队列整发，停止时无在途状态需要清理。
    }

    /// 请求路径 → 包内文件；根路径/目录路径补 index.html，并做目录穿越防护。
    private static func fileURL(for url: URL) -> URL? {
        guard let root = rootURL else { return nil }
        var path = url.path
        if path.isEmpty || path == "/" { path = "/index.html" }
        if path.hasSuffix("/") { path += "index.html" }
        let relative = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let candidate = root.appendingPathComponent(relative).standardizedFileURL
        let rootPath = root.standardizedFileURL.path
        guard candidate.path.hasPrefix(rootPath + "/") else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else { return nil }
        return candidate
    }
}
