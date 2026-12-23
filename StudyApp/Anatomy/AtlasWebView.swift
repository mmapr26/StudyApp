import SwiftUI
import WebKit

// MARK: - 人体图谱恢复（旧版 atlas，v2.9.0 移除后按用户 2026-12-13 要求恢复）
//
// 旧版形态：学科体育「三维图谱」分组下「人体图谱」入口（person.fill），
// 2,234 部件、15 系统、默认骨骼+肌肉、中文名、点选部件出信息、
// 常见考试内容标注开关。本次原样恢复入口与页面（网页版 v12 产物），
// 资源整包打进 App（仓库根 AtlasModule/，pbxproj 蓝色文件夹引用保留
// 目录结构），经自定义 scheme `atlasapp://` 从包内加载，断网可用：
//   atlasapp://app/index.html     → AtlasModule/index.html
//   atlasapp://app/assets/*       → AtlasModule/assets/*
//   atlasapp://app/models/*.bin   → AtlasModule/models/*（按系统分片）
// 页面请求 /models/atlas.json、/models/body-*.bin 的绝对路径由 handler
// 按路径映射到 AtlasModule/models/，不改页面数据文件。本地副本相对
// 网页版的差异（相对路径、强制 .bin 不走 gzip 解压、DPR 上限 1.5、
// 原生桥、看门狗 60s）见 tools/atlas/patch_atlas_module.py。
//
// 当初卡死真凶（本次定位确认）：index.html 全屏控件脚本的
// MutationObserver 死循环——ensureControls 每次被唤起都无条件给
// 全屏按钮 span 写 textContent（同值也写）→ childList 变更 →
// 观察器再唤起，主线程被微任务饿死；React 挂载后分片请求、页面
// 看门狗、一切 JS 全部停摆（v2.9.0 实测停在 #boot 遮罩 300 秒+、
// 90 秒看门狗不触发，正是此因；本地 headless Chromium 用 CDP
// Debugger.pause 实锤栈顶 syncLabels←ensureControls，改同值不写
// 后 10 秒内 modelLoaded）。gzip 解压链与每帧像素采样是当时并列
// 嫌疑，本次一并去掉。对症修法：
// 1. 分片按系统懒加载（v12 数据组织）：首屏只取 body-0 骨骼 +
//    body-1 肌肉两片建模，其余 13 个系统点开才取片；不再全量构建。
// 2. 强制未压缩 .bin、包内不带 .bin.gz：绕开 WKWebView 的
//    DecompressionStream/Blob.stream 解压链（头号嫌疑）。
// 3. 去掉旧本地副本每帧 drawImage 像素采样取证（同步读回 WebGL
//    canvas 会串行化软件 GL 渲染管线，另一嫌疑）；就绪信号改走
//    DOM 状态桥（canvas 出现 +「N 个部件可见」>0）。
// 4. 原生独立看门狗：60 秒未收到 modelLoaded（或导航失败、页面自报
//    bootError、内容进程二次终止）→ 原生失败态（中文说明 + 重试，
//    重试 = 整只 WebView 重建）。计时在原生层，页面主线程真冻结
//    也能转错误态，绝不无限加载遮罩。加载进度由 scheme handler 的
//    分片命中 + 页面进度桥共同驱动状态条（进度条 + 阶段文案）。
// 5. 文件夹引用整目录进包（同 AnatomyModule 已验证路径），不用旧
//    Web3D 同步组平铺 + 按文件名兜底查找；包内文件名全 ASCII
//    （肖像乱码教训，patch 脚本与 CI 包检双重断言）。
// 6. 与 3D 解剖模块互斥保活：图谱首次打开后实例保活（第二次打开
//    近乎瞬时，旧版行为），但打开解剖模块时销毁图谱实例、打开图谱
//    时停掉解剖预热，避免两个大 WebGL 页面同时驻留挤内存。
//    图谱不做预热（只在用户点开时创建，避免体育 Tab 一进就吃内存）。

struct AtlasWebViewScreen: View {
    /// v2.13.11 卡片深链：打开后定位到对应结构+剥离档（nil=普通打开）。
    var deepLink: AtlasDeepLink? = nil
    @EnvironmentObject var display: DisplaySettings
    @ObservedObject private var session = AtlasSession.shared
    // 必须直接观察 store（同 AnatomyWebViewScreen 的实测教训：
    // 只观察 session 时 store 的 @Published 变化不触发重渲染）。
    @ObservedObject private var store = AtlasSession.shared.store

    var body: some View {
        VStack(spacing: 0) {
            if case .failed(let message) = store.phase {
                failureView(message: message)
            } else {
                AtlasWebView(session: session, pageZoom: display.webPageZoom)
                    .id(session.generation)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            // 状态条在 WebView 区域之外独立排布（叠在 WebView 上会被
            // 无障碍树吞掉，v2.9.0 金丝雀实测）。可见文字是友好文案，
            // 原始状态串放无障碍标签供 UI 测试轮询；加载中带进度条。
            HStack(spacing: 8) {
                Text(store.statusText)
                    .appFont(9)
                    .foregroundColor(AppTheme.secondaryText)
                    .lineLimit(1)
                    .accessibilityIdentifier("atlas.status")
                    .accessibilityLabel(store.status)
                if store.phase == .loading {
                    ProgressView(value: store.progress)
                        .progressViewStyle(.linear)
                        .frame(width: 90)
                }
                Spacer()
            }
            .frame(minHeight: 16)
            .padding(.horizontal, 8)
            .background(AppTheme.pageBackground)
        }
        .navigationTitle("人体图谱")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                FontSettingsButton()
            }
        }
        .background(AppTheme.pageBackground)
        .onAppear { session.beginScreenPresentation(deepLink: deepLink) }
        .onDisappear { session.endScreenPresentation() }
    }

    /// 失败态：说明 + 重试（重建 WebView）。构造同 anatomy.retry 的
    /// 已验证写法（label 承载样式 + plain + 标识挂 Button 本体）。
    private func failureView(message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .appFont(36)
                .foregroundColor(AppTheme.secondaryText)
            Text("人体图谱加载失败")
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
            .accessibilityIdentifier("atlas.retry")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 图谱页面状态：阶段、进度、可见部件数、选中结构、考试标注开关。
/// status 是拼给 UI 测试读的原始串，如
/// "modelLoaded visible=698 structure=右肩胛骨 exam=on"。
final class AtlasStatusStore: ObservableObject {
    enum Phase: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    @Published var phase: Phase = .loading
    /// 0...1 加载进度（分片命中与页面进度桥共同推进，只进不退）。
    @Published var progress: Double = 0
    @Published private(set) var status: String = "loading"
    /// 加载阶段文案（状态条可见文字，加载中显示）。
    @Published var stageText: String = "正在加载人体图谱…"

    private var visibleCount: Int?
    private var structureName: String?
    private var examState: String?
    /// v2.13.11 覆盖层上报：剥离档/聚焦结构/排列/入口/帧率（UI 测试断言）。
    private var peelName: String?
    private var focusName: String?
    private var arrangeName: String?
    private var entryName: String?
    private var fpsValue: String?
    /// 诊断尾巴：已服务资源路径 + 页面心跳，失败时拼进 status，
    /// 让 UI 测试日志能直接看到卡在哪一步（不依赖页面 JS 自救）。
    private var servedPaths: [String] = []
    private var diagLog: [String] = []

    var statusText: String {
        switch phase {
        case .failed: return "加载失败，可点重试"
        case .loaded:
            if let structureName { return "已选中：\(structureName)" }
            return "模型已就绪"
        case .loading: return stageText
        }
    }

    func advance(progress newValue: Double, stage: String) {
        if newValue > progress { progress = min(newValue, 1) }
        stageText = stage
    }

    func noteModelLoaded(visible: Int) {
        visibleCount = visible
        progress = 1
        phase = .loaded
        rebuildStatus()
    }

    func noteVisible(_ visible: Int) {
        visibleCount = visible
        rebuildStatus()
    }

    func noteStructure(_ name: String) {
        structureName = name
        rebuildStatus()
    }

    func noteExam(_ state: String) {
        examState = state
        rebuildStatus()
    }

    func noteOverlay(type: String, key: String) {
        switch type {
        case "peel": peelName = key
        case "focus": focusName = key
        case "arrange": arrangeName = key
        case "entry": entryName = key
        case "fps": fpsValue = key
        default: return
        }
        rebuildStatus()
    }

    func noteServed(_ path: String) {
        if !servedPaths.contains(path) { servedPaths.append(path) }
    }

    func noteDiag(_ diag: String) {
        // 阶段打点（chunk）全留，心跳只留最新一条，避免互相覆盖。
        if diag.contains("chunk") {
            diagLog.append(diag)
        } else if let idx = diagLog.firstIndex(where: { $0.hasPrefix("rs=") }) {
            diagLog[idx] = diag
        } else {
            diagLog.append(diag)
        }
    }

    func fail(_ message: String) {
        phase = .failed(message)
        status = "failed served=[\(servedPaths.joined(separator: ","))] diag=[\(diagLog.joined(separator: " | "))] msg=\(message)"
    }

    func resetForLoad() {
        phase = .loading
        progress = 0
        stageText = "正在加载人体图谱…"
        visibleCount = nil
        structureName = nil
        examState = nil
        peelName = nil
        focusName = nil
        arrangeName = nil
        entryName = nil
        fpsValue = nil
        servedPaths = []
        diagLog = []
        status = "loading"
    }

    private func rebuildStatus() {
        var parts: [String] = []
        if phase == .loaded { parts.append("modelLoaded") }
        if let visibleCount { parts.append("visible=\(visibleCount)") }
        if let structureName { parts.append("structure=\(structureName)") }
        if let examState { parts.append("exam=\(examState)") }
        if let peelName { parts.append("peel=\(peelName)") }
        if let focusName { parts.append("focus=\(focusName)") }
        if let arrangeName { parts.append("arrange=\(arrangeName)") }
        if let entryName { parts.append("entry=\(entryName)") }
        if let fpsValue { parts.append("fps=\(fpsValue)") }
        status = parts.isEmpty ? "loading" : parts.joined(separator: " ")
    }
}

// MARK: - WebView 会话（首次打开创建、之后保活，与解剖模块互斥）

@MainActor
final class AtlasSession: ObservableObject {
    static let shared = AtlasSession()

    let store = AtlasStatusStore()
    /// WebView 代数：重试重建时 +1，正式页用它做 .id 强制重挂。
    @Published private(set) var generation = 0

    private(set) var webView: WKWebView?
    private var coordinator: Coordinator?
    private var timeoutTask: Task<Void, Never>?
    private var didAutoReloadAfterTerminate = false
    private(set) var isInScreen = false

    /// 原生加载超时：60 秒（与页面看门狗对齐）；UI 测试失败态用例
    /// 带 -uitest-atlas-failfast 时 3 秒。
    static var loadTimeoutSeconds: TimeInterval {
        ProcessInfo.processInfo.arguments.contains("-uitest-atlas-failfast") ? 3 : 60
    }

    /// 入口 URL：UI 测试带 -uitest-atlas-broken 时故意指向不存在的
    /// 页面，让「无 modelLoaded → 超时进失败态」路径可达。
    static var entryURL: URL {
        if ProcessInfo.processInfo.arguments.contains("-uitest-atlas-broken") {
            return URL(string: "\(AtlasSchemeHandler.scheme)://app/__missing_for_test__.html")!
        }
        return AtlasSchemeHandler.entryURL
    }

    @discardableResult
    func ensureWebView() -> WKWebView {
        if let webView { return webView }
        let coord = Coordinator(store: store)
        coord.session = self
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(AtlasSchemeHandler.shared,
                                   forURLScheme: AtlasSchemeHandler.scheme)
        config.userContentController.add(coord, name: "atlas")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = coord
        webView.accessibilityIdentifier = "atlas.webview"
#if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
#endif
        self.coordinator = coord
        self.webView = webView
        didAutoReloadAfterTerminate = false
        store.resetForLoad()
        // 分片命中 → 进度/阶段（原生侧记录，页面卡死也能看到走到哪）。
        AtlasSchemeHandler.onServe = { [weak self] path in
            Task { @MainActor in self?.noteServed(path: path) }
        }
        AppLog.event(.webview, "atlasWebViewCreated generation=\(generation)")
        webView.load(URLRequest(url: Self.entryURL))
        scheduleLoadTimeout()
        return webView
    }

    /// 销毁实例释放内存（解剖模块打开时互斥调用、重试重建时调用）。
    func destroyWebView() {
        timeoutTask?.cancel()
        timeoutTask = nil
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.removeFromSuperview()
        webView = nil
        coordinator = nil
        AtlasSchemeHandler.onServe = nil
    }

    /// 重试 = 重建 WebView：销毁旧实例、代数 +1、新建并重新加载。
    func retry() {
        destroyWebView()
        generation += 1
        AppLog.event(.webview, "atlasRetryRebuild generation=\(generation)")
        _ = ensureWebView()
    }

    // MARK: 进度与超时（原生独立计时，页面冻结也能转错误态）

    private func noteServed(path: String) {
        store.noteServed(path)
        guard store.phase == .loading else { return }
        switch path {
        case "/index.html":
            store.advance(progress: 0.05, stage: "正在加载图谱页面…")
        case "/models/atlas.json":
            store.advance(progress: 0.15, stage: "正在读取部件目录…")
        case "/models/body-0.bin":
            store.advance(progress: 0.4, stage: "正在加载骨骼模型…")
        case "/models/body-1.bin":
            store.advance(progress: 0.7, stage: "正在加载肌肉模型…")
        default:
            if path.hasSuffix(".js") {
                store.advance(progress: 0.1, stage: "正在加载图谱程序…")
            }
        }
    }

    private func scheduleLoadTimeout() {
        timeoutTask?.cancel()
        let seconds = Self.loadTimeoutSeconds
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            if self.store.phase != .loaded, self.webView != nil {
                AppLog.error(.webview, "atlasLoadTimeout seconds=\(Int(seconds))")
                self.store.fail("模型加载超时（\(Int(seconds)) 秒未完成）。请点重试重新加载。")
            }
        }
    }

    fileprivate func noteModelLoaded() {
        timeoutTask?.cancel()
        timeoutTask = nil
        AppLog.event(.webview, "atlasModelLoaded")
        applyPendingDeepLinkIfReady()
    }

    private func applyPendingDeepLinkIfReady() {
        guard store.phase == .loaded, let link = pendingDeepLink, let webView else { return }
        pendingDeepLink = nil
        webView.evaluateJavaScript(link.javaScript, completionHandler: nil)
    }

    fileprivate func noteBootError(_ message: String) {
        guard store.phase == .loading else { return }
        AppLog.error(.webview, "atlasBootError \(message.prefix(200))")
        store.fail("图谱页面出错：\(message)。请点重试重新加载。")
    }

    fileprivate func noteNavigationFailed(kind: String) {
        AppLog.error(.webview, "atlasNavigationFailed kind=\(kind)")
        store.fail("页面加载失败（\(kind)）。请点重试重新加载。")
    }

    fileprivate func noteContentProcessTerminated() {
        AppLog.error(.webview, "atlasContentProcessTerminated autoReloaded=\(didAutoReloadAfterTerminate)")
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

    // MARK: 正式页呈现

    /// 待应用的卡片深链：模型未就绪时先挂起，modelLoaded 后再注入；
    /// 保活实例已就绪时 onAppear 直接注入（第二次打开也定位）。
    private var pendingDeepLink: AtlasDeepLink?

    func beginScreenPresentation(deepLink: AtlasDeepLink? = nil) {
        isInScreen = true
        if let deepLink {
            pendingDeepLink = deepLink
            applyPendingDeepLinkIfReady()
        }
        // 互斥：图谱打开时停掉解剖模块预热实例，避免两个大 WebGL
        // 页面同时驻留（解剖正式页不在屏时才销毁，见其 teardown）。
        AnatomySession.shared.teardownPrewarmIfIdle()
        if webView == nil { _ = ensureWebView() }
    }

    func endScreenPresentation() {
        isInScreen = false
        // 实例保活：第二次打开复用已建模型近乎瞬时（旧版行为）；
        // 解剖模块打开时由其 beginScreenPresentation 互斥销毁。
    }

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
        private let store: AtlasStatusStore
        weak var session: AtlasSession?

        init(store: AtlasStatusStore) {
            self.store = store
        }

        // 页面桥上报（AtlasModule/index.html 本地副本注入段）：
        // ready / progress{pct} / modelLoaded{visible} /
        // visible{visible}（系统切换）/ structure{key}（点选部件）/
        // exam{key}（常见考试内容开关）/ bootError{message}。
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "atlas",
                  let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                switch type {
                case "progress":
                    if let pct = (body["pct"] as? NSNumber)?.doubleValue {
                        self.store.advance(progress: 0.7 + 0.3 * pct / 100,
                                           stage: "正在构建骨骼与肌肉模型…\(Int(pct))%")
                    }
                case "modelLoaded":
                    let visible = (body["visible"] as? NSNumber)?.intValue ?? 0
                    self.store.noteModelLoaded(visible: visible)
                    self.session?.noteModelLoaded()
                case "visible":
                    if let visible = (body["visible"] as? NSNumber)?.intValue {
                        self.store.noteVisible(visible)
                    }
                case "structure":
                    if let key = body["key"] as? String {
                        self.store.noteStructure(key)
                    }
                case "exam":
                    if let key = body["key"] as? String {
                        self.store.noteExam(key)
                    }
                case "peel", "focus", "arrange", "entry", "fps":
                    if let key = body["key"] as? String {
                        self.store.noteOverlay(type: type, key: key)
                    }
                case "diag":
                    if let key = body["key"] as? String {
                        self.store.noteDiag(key)
                    }
                case "bootError":
                    self.session?.noteBootError(body["message"] as? String ?? "未知错误")
                default:
                    break
                }
            }
        }

        // 导航锁定：只允许 atlasapp:// 本地模块导航，外链一律 cancel。
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url,
                  url.scheme == AtlasSchemeHandler.scheme else {
                if let scheme = navigationAction.request.url?.scheme {
                    AppLog.event(.webview, "atlasExternalNavigationBlocked scheme=\(scheme)")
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

// MARK: - WKWebView 容器（正式页：把保活实例挂进本页容器）

struct AtlasWebView: UIViewRepresentable {
    @ObservedObject var session: AtlasSession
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
        // 实例由 AtlasSession 保活：只摘视图不销毁，第二次打开复用。
        uiView.subviews.forEach { $0.removeFromSuperview() }
    }
}

// MARK: - 包内资源 scheme 处理器
//
// atlasapp://app/<path> → 包内 AtlasModule/<path>。文件夹引用保证
// AtlasModule 以目录形式进 .app 根（同 AnatomyModule），页面绝对
// 路径 /models/* 直接映射 AtlasModule/models/*。
final class AtlasSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "atlasapp"
    static let shared = AtlasSchemeHandler()
    static let entryURL = URL(string: "\(scheme)://app/index.html")!

    /// 命中回调（AtlasSession 注入）：每成功发出一个资源报一次路径，
    /// 驱动原生进度条，也让「卡在哪一步」在原生侧可见。
    static var onServe: ((String) -> Void)?

    private static let mimeTypes: [String: String] = [
        "html": "text/html; charset=utf-8",
        "js": "text/javascript; charset=utf-8",
        "css": "text/css; charset=utf-8",
        "json": "application/json",
        "svg": "image/svg+xml",
        "bin": "application/octet-stream",
        "md": "text/plain; charset=utf-8",
    ]

    private static let rootURL: URL? =
        Bundle.main.resourceURL?.appendingPathComponent("AtlasModule", isDirectory: true)

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let requestURL = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "atlasapp", code: -1))
            return
        }
        // 文件读取放后台队列，不堵主线程；最大分片 body-1 约 20MB，
        // 整读整发（同 AnatomySchemeHandler 已验证做法）。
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
                    "Cache-Control": "public, max-age=31536000, immutable",
                ]
                let response = HTTPURLResponse(url: requestURL, statusCode: 200,
                                               httpVersion: "HTTP/1.1",
                                               headerFields: headers)!
                urlSchemeTask.didReceive(response)
                urlSchemeTask.didReceive(data)
                urlSchemeTask.didFinish()
                DispatchQueue.main.async { Self.onServe?(requestURL.path) }
            } catch {
                urlSchemeTask.didFailWithError(NSError(domain: "atlasapp", code: -1))
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // 响应在后台队列整发，停止时无在途状态需要清理。
    }

    /// 请求路径 → 包内文件；根路径/目录路径补 index.html，防目录穿越。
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
