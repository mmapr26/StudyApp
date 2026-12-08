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
//
// v2.9.0（用户要求全离线）：图谱与肌肉图整套打包进 App 本体
// （StudyApp/Web3D/：图谱页 v12 + /models 按系统分片全部数据约 91MB、
// 肌肉页本地副本 + three.js 库 + GLB 模型 + muscle-data.json），打开时
// 经自定义 scheme `study3d://` 从包内加载，断网可用。页面里的绝对
// 路径（/models/atlas.json、/atlas/assets/...）原样保留，由
// LocalWeb3DSchemeHandler 按路径映射到包内 Web3D 目录，不改页面文件。
// 肌肉页仅打包副本改了三处 CDN 地址为包内相对路径，线上版一字未动。
// 入口仍传线上 https 地址（「用 Safari 打开」也用它），内部把这两个
// 已知地址换成本地 scheme 地址加载。图谱数据用 v12 组织：分片按系统
// 切分（body-0=骨骼、body-1=肌肉…），首屏只建骨骼+肌肉、其余系统
// 点开再取片建模，不用旧的全量构建版。

struct WebPageScreen: View {
    let url: URL
    let title: String
    @ObservedObject private var host = Web3DHost.shared
    @Environment(\.openURL) private var openURL

    private var page: Web3DPage? { Web3DPage.from(httpsURL: url) }

    var body: some View {
        ZStack {
            if let page {
                VStack(spacing: 0) {
                    Web3DContainer(page: page)
                    // 取证状态条：页面取证达标/状态经 study3D 通道进
                    // host 后在这里以原生元素呈现，UI 测试按标识读取。
                    // 必须放在 WebView 区域之外的独立条带里——1pt 透明
                    // 文本叠在 WebView 上会被无障碍树吞掉（金丝雀实测：
                    // 原生无条件写的状态测试也读不到）。
                    if host.readyInfo(for: page) != nil || host.statsLabel(for: page) != nil {
                        statusStrip(page: page)
                    }
                }
                if host.isLoading(page) && host.error(for: page) == nil {
                    ProgressView()
                        .progressViewStyle(.circular)
                }
                if let loadError = host.error(for: page) {
                    errorLayer(loadError) { host.reload(page) }
                }
            } else {
                // 当前入口只有图谱/肌肉两页（都能映射到 Web3DPage）；
                // 未知地址走错误层兜底，不静默白屏。
                errorLayer("未知页面地址") {}
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .background(AppTheme.pageBackground)
        .accessibilityIdentifier("webpage.screen")
    }

    /// WebView 下方的取证状态条（高 16pt）：可见文字是友好文案，
    /// 无障碍标签承载原始取证字符串（达标统计/加载追踪），供 UI
    /// 测试按标识读取——这是图谱「真渲染出来」门禁的信号面。
    private func statusStrip(page: Web3DPage) -> some View {
        HStack(spacing: 6) {
            if let info = host.readyInfo(for: page) {
                marker(identifier: "webpage.modelReady", label: info, text: "模型已就绪")
            }
            Spacer()
            if let stats = host.statsLabel(for: page) {
                marker(identifier: "webpage.stats", label: stats, text: "本地资源加载状态")
            }
        }
        .frame(height: 16)
        .padding(.horizontal, 8)
        .background(AppTheme.pageBackground)
    }

    private func marker(identifier: String, label: String, text: String) -> some View {
        Text(text)
            .font(.system(size: 9))
            .foregroundColor(AppTheme.secondaryText)
            .lineLimit(1)
            .accessibilityIdentifier(identifier)
            .accessibilityLabel(label)
    }

    private func errorLayer(_ message: String, retry: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .appFont(30)
                .foregroundColor(AppTheme.secondaryText)
            Text(message)
                .appFont(14, .medium)
                .foregroundColor(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            HStack(spacing: 12) {
                Button("重新加载") { retry() }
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

// MARK: - v2.9.0 WebView 保活（用户硬要求：图谱每次打开都不能卡）
//
// 机制：图谱/肌肉各持一个 WKWebView 实例，由 Web3DHost 单例长期持有，
// 首次挂载时创建并加载本地页、模型建好后一直留着；进出页面只是把
// 同一实例摘下/挂回容器（Web3DContainer.dismantle 只摘不毁），第二次
// 及以后打开直接复用已建好的模型与视角，近乎瞬时、不再重读数据。
// 注意：实例必须在挂进窗口时才创建加载——离窗预创建的 WKWebView
// 加载会停摆、挂回后整页空白（CI 录屏实测：侧栏已选中图谱、详情区
// 纯白 150 秒+，连页面自带 #boot 遮罩都没画出来），故不做离窗预热。
// 内容进程被系统回收时仍走原有自动重载一次的兜底（重载后继续保活）。
// 加载/错误状态收进 host 的 @Published，页面进出不丢状态。

enum Web3DPage: String {
    case atlas
    case muscle

    var localURL: URL {
        self == .atlas ? Study3DPages.localAtlas : Study3DPages.localMuscle
    }

    static func from(httpsURL url: URL) -> Web3DPage? {
        if url == Study3DPages.atlas { return .atlas }
        if url == Study3DPages.muscle { return .muscle }
        return nil
    }
}

final class Web3DHost: ObservableObject {
    static let shared = Web3DHost()

    @Published private(set) var loading: [Web3DPage: Bool] = [:]
    @Published private(set) var errors: [Web3DPage: String] = [:]
    /// 页面像素取证达标信息（modelReady 的统计文本）与最新页面状态，
    /// 由 Coordinator 从 study3D 通道写入，WebPageScreen 以原生标记
    /// 元素呈现给 UI 测试（WKWebView 本体在无障碍树里按标识查不到，
    /// v2.9.0 实测：测试轮询 240 秒标签恒空，故信号改走原生元素）。
    @Published private(set) var readyInfo: [Web3DPage: String] = [:]
    @Published private(set) var statsLabel: [Web3DPage: String] = [:]

    private var webViews: [Web3DPage: WKWebView] = [:]
    private var coordinators: [Web3DPage: PageCoordinator] = [:]

    private init() {}

    /// 取（或首次创建并加载）某页的保活 WebView。只在主线程调用
    /// （视图生命周期 / onAppear 均为真）。
    func webView(for page: Web3DPage) -> WKWebView {
        if let existing = webViews[page] { return existing }
        let coordinator = PageCoordinator(page: page, host: self)
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalWeb3DSchemeHandler.shared,
                                   forURLScheme: LocalWeb3DSchemeHandler.scheme)
        // 像素取证通道：页面内采样确认模型真渲染后经 study3D 上报，
        // Coordinator 把信号写到 WebView 无障碍标识/标签供 UI 测试读
        // （整屏截图在模拟器软件 GL 下会 60 秒快照超时，实测不可用）。
        config.userContentController.add(coordinator, name: "study3D")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.accessibilityIdentifier = "webpage.webview"
        webView.navigationDelegate = coordinator
#if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
#endif
        coordinators[page] = coordinator
        webViews[page] = webView
        loading[page] = true
        // scheme 命中追踪接进取证通道：页面每请求一个本地资源就把
        // 路径写进对应页的状态标记（原生侧记录、不依赖页面 JS——
        // 页面主线程卡死时也能看到它到底请求到了哪一步）。
        LocalWeb3DSchemeHandler.onServe = { [weak self] path, count in
            let target: Web3DPage = path.hasPrefix("/muscle/") ? .muscle : .atlas
            self?.noteStats(target, "serve #\(count) \(path)")
        }
        webView.load(URLRequest(url: page.localURL))
        // 原生金丝雀：创建 6 秒后无条件写一条状态（不依赖导航与页面
        // JS），验证「host 状态→原生标记→测试读取」这条链本身通不通。
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            self?.noteStats(page, "canary-native-alive")
        }
        return webView
    }

    func isLoading(_ page: Web3DPage) -> Bool { loading[page] ?? false }
    func error(for page: Web3DPage) -> String? { errors[page] }
    func readyInfo(for page: Web3DPage) -> String? { readyInfo[page] }
    func statsLabel(for page: Web3DPage) -> String? { statsLabel[page] }

    /// 错误层「重新加载」：整页重载（模型重建），重载后继续保活。
    /// 取证达标标记随之清除，等页面重建后重新上报。
    func reload(_ page: Web3DPage) {
        errors[page] = nil
        readyInfo[page] = nil
        loading[page] = true
        webViews[page]?.load(URLRequest(url: page.localURL))
    }

    // MARK: Coordinator 回调（WebKit 代理与消息通道都在主线程）

    func noteLoading(_ page: Web3DPage, _ value: Bool) {
        loading[page] = value
    }

    func noteError(_ page: Web3DPage, _ message: String?) {
        errors[page] = message
    }

    func noteReady(_ page: Web3DPage, _ info: String) {
        readyInfo[page] = info
    }

    func noteStats(_ page: Web3DPage, _ label: String) {
        statsLabel[page] = label
    }
}

/// 把保活 WebView 挂进当前屏幕的容器视图；屏幕销毁时只摘下实例、
/// 不销毁——这是「第二次打开近乎瞬时」的关键。
struct Web3DContainer: UIViewRepresentable {
    let page: Web3DPage

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        attach(to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        attach(to: uiView)
    }

    private func attach(to container: UIView) {
        let webView = Web3DHost.shared.webView(for: page)
        guard webView.superview !== container else { return }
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

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        uiView.subviews.forEach { $0.removeFromSuperview() }
    }
}

/// 每页一个的导航代理 + 消息通道处理者，由 Web3DHost 长期持有，
/// 状态写回 host（不再绑某个屏幕的 @State，页面进出不丢状态）。
final class PageCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    let page: Web3DPage
    private weak var host: Web3DHost?
    private var watchdogWorkItems: [DispatchWorkItem] = []
    private var didAutoReloadAfterTerminate = false

    init(page: Web3DPage, host: Web3DHost) {
        self.page = page
        self.host = host
    }

    /// v2.8.5 遗留口径：线上地址绕本地缓存；本地 scheme 地址直连。
    /// 保活后正常路径只走本地地址，此helper仅供内容进程终止时兜底重载用。
    static func loadRequest(for url: URL) -> URLRequest {
        let resolved = Study3DPages.localURL(for: url) ?? url
        if resolved.scheme == LocalWeb3DSchemeHandler.scheme {
            return URLRequest(url: resolved)
        }
        return URLRequest(url: resolved, cachePolicy: .reloadIgnoringLocalCacheData)
    }
        /// 页面像素取证达标信号（图谱本地页 study3D 通道）：把 WebView
        /// 的无障碍标识切到 webpage.modelReady，统计值写进标签，
        /// UI 测试据此判「模型真渲染出来了」并读首屏耗时。
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "study3D",
                  let body = message.body as? [String: Any],
                  let type = body["type"] as? String,
                  let webView = message.webView else { return }
            let elapsedMs = (body["elapsedMs"] as? NSNumber)?.doubleValue ?? -1
            switch type {
            case "modelReady":
                let label = String(format: "modelReady band=%@ buckets=%@ elapsed=%.1fs",
                                   "\(body["band"] ?? "?")", "\(body["buckets"] ?? "?")",
                                   elapsedMs / 1000)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    webView.accessibilityIdentifier = "webpage.modelReady"
                    webView.accessibilityLabel = label
                    self.host?.noteReady(self.page, label)
                }
                print("[Study3D] \(label)")
            case "pageStats", "bootError":
                // 页面状态/错误写进 host（由 WebPageScreen 的原生标记
                // 元素呈现给测试轮询）——排障时能看到页面卡在哪一步、
                // 采样统计是多少。WebView 本体的标签也同步一份。
                var label: String
                if type == "bootError" {
                    label = "bootError: \(body["message"] ?? "?")"
                } else if body["page"] as? String == "muscle" {
                    label = "pageStats muscle loader=\(body["loader"] ?? "")"
                        + " canvas=\(body["canvas"] ?? "?") err=\(body["err"] ?? "")"
                } else {
                    let stats = body["stats"] as? [String: Any]
                    label = "pageStats atlas canvas=\(body["canvas"] ?? "?")"
                        + " band=\(stats?["band"] ?? "-") buckets=\(stats?["buckets"] ?? "-")"
                        + " err=\(body["bootError"] ?? "-")"
                        + String(format: " elapsed=%.0fs", elapsedMs / 1000)
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if webView.accessibilityIdentifier != "webpage.modelReady" {
                        webView.accessibilityLabel = label
                    }
                    self.host?.noteStats(self.page, label)
                }
                print("[Study3D] \(label)")
            default:
                break
            }
        }


    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        cancelWatchdog()
        host?.noteLoading(page, true)
        host?.noteError(page, nil)
        // 诊断探针：导航开始 30 秒后无论完成与否都采一次页面内部状态
        // （v2.9.0 图谱在 App 内空白的定位手段：看到底卡在哪一步）。
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self, weak webView] in
            guard let self, let webView else { return }
            self.diagnose(webView: webView)
        }
    }

    /// 页面内部诊断：scheme 命中计数 + 文档状态 + fetch 探针，结果经
    /// noteStats 写到取证标记，UI 测试日志里能直接读到。
    private func diagnose(webView: WKWebView) {
        let counters = "served=\(LocalWeb3DSchemeHandler.servedCount)"
            + " missing=[\(LocalWeb3DSchemeHandler.missingPaths.joined(separator: ","))]"
        let script = """
        (function() {
          var r = document.getElementById('root');
          return [
            'rs=' + document.readyState,
            'boot=' + !!document.getElementById('boot'),
            'bootErr=' + !!document.getElementById('bootErr'),
            'rootKids=' + (r ? r.childElementCount : -1),
            'canvas=' + document.querySelectorAll('canvas').length,
            'err=' + (window.__studyBootError || '-'),
            'stats=' + JSON.stringify(window.__studyAtlasStats || null)
          ].join(' ');
        })()
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            guard let self else { return }
            let s = (result as? String) ?? "eval-failed"
            self.host?.noteStats(self.page, "diag \(counters) \(s)")
        }
        webView.callAsyncJavaScript("""
        try {
          const r = await fetch('/models/atlas.json?v=12');
          const t = await r.text();
          return 'fetchProbe status=' + r.status + ' len=' + t.length;
        } catch (e) {
          return 'fetchProbe ERROR ' + (e && e.message ? e.message : String(e));
        }
        """, arguments: [:], in: nil, in: .page) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let value):
                self.host?.noteStats(self.page, "diag2 \(value ?? "?")")
            case .failure(let error):
                self.host?.noteStats(self.page, "diag2 callAsync失败: \(error.localizedDescription)")
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        host?.noteLoading(page, false)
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
        // 终止事件本身记进取证标记（原生侧记录、不依赖页面 JS——
        // 进程死了页面什么都不会报，这是区分「进程崩溃」与「页面
        // 主线程卡死」的关键证据）。
        host?.noteStats(page, "contentProcessTerminated autoReloadUsed=\(didAutoReloadAfterTerminate)")
        guard !didAutoReloadAfterTerminate else { return }
        didAutoReloadAfterTerminate = true
        host?.noteLoading(page, true)
        if let currentURL = webView.url {
            webView.load(PageCoordinator.loadRequest(for: currentURL))
        } else {
            webView.reload()
        }
    }

    private func reportFailure(_ error: Error) {
        host?.noteLoading(page, false)
        let nsError = error as NSError
        // -999 是被新导航取消，不算失败
        guard nsError.code != NSURLErrorCancelled else { return }
        host?.noteError(page, "页面加载失败：\(nsError.localizedDescription)")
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
        // 图谱 v12 本地页自带启动看门狗遮罩（#boot，含加载文案与页面级
        // 错误提示+重试）。原生看门狗判空白时要把遮罩文案剔掉，否则
        // 遮罩会把真白屏「垫」成有内容；页面已自报错误
        // （window.__studyBootError）时不叠加原生错误层，免得双层提示。
        let script = """
        (function() {
          var b = document.body;
          if (!b) return true;
          if (window.__studyBootError) return false;
          var text = (b.innerText || '');
          ['boot', 'app-boot'].forEach(function(id) {
            var el = document.getElementById(id);
            if (el) text = text.replace(el.innerText || '', '');
          });
          text = text.trim();
          var canvases = document.querySelectorAll('canvas').length;
          var root = document.getElementById('root');
          var rootKids = root ? root.childElementCount : 0;
          return (text.length === 0 && canvases === 0 && rootKids === 0);
        })()
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            guard let self, isFinal else { return }
            if let blank = result as? Bool, blank {
                self.host?.noteLoading(self.page, false)
                if self.host?.error(for: self.page) == nil {
                    self.host?.noteError(self.page, "页面打开了但没有内容（可能是页面脚本异常）。可以重新加载，或用 Safari 打开试试。")
                }
            }
        }
    }
}

// MARK: - 3D 页面地址

enum Study3DPages {
    static let muscle = URL(string: "https://mmapr26.loc.cc/muscle-3d.html")!
    static let atlas = URL(string: "https://mmapr26.loc.cc/atlas/")!

    // v2.9.0 本地打包地址（study3d://local/...），路径与线上保持一致，
    // 页面内的绝对路径引用（/models/...、/atlas/assets/...）无需改动。
    static let localMuscle = URL(string: "\(LocalWeb3DSchemeHandler.scheme)://local/muscle/muscle-3d.html")!
    static let localAtlas = URL(string: "\(LocalWeb3DSchemeHandler.scheme)://local/atlas/index.html")!

    /// 线上地址 → 本地地址；不认识的地址返回 nil（按线上加载）。
    static func localURL(for url: URL) -> URL? {
        if url.scheme == LocalWeb3DSchemeHandler.scheme { return url }
        guard url.host == "mmapr26.loc.cc" else { return nil }
        if url.path == "/muscle-3d.html" { return localMuscle }
        if url.path == "/atlas" || url.path == "/atlas/" { return localAtlas }
        return nil
    }
}

// MARK: - v2.9.0 本地 3D 资源 scheme 处理器
//
// 把 study3d://local/<path> 映射到 App 包内 Web3D/<path> 文件：
//   /atlas/index.html、/atlas/assets/*  → Web3D/atlas/...
//   /models/atlas.json、/models/body-*  → Web3D/models/...
//   /muscle/muscle-3d.html、/muscle/*   → Web3D/muscle/...
// 资源缺失时回 404 空页，由既有空白看门狗亮出错误层（与线上失败同路）。
// servedCount / missingPaths 是本地加载的命中证据（调试与自查用）。
final class LocalWeb3DSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "study3d"
    static let shared = LocalWeb3DSchemeHandler()

    static private(set) var servedCount = 0
    static private(set) var missingPaths: [String] = []
    private static let stateLock = NSLock()

    /// 命中回调（Web3DHost 注入）：每成功发出一个资源报一次路径，
    /// 供取证标记追踪页面加载到哪一步。
    static var onServe: ((String, Int) -> Void)?

    private static let mimeTypes: [String: String] = [
        "html": "text/html; charset=utf-8",
        "js": "text/javascript; charset=utf-8",
        "mjs": "text/javascript; charset=utf-8",
        "css": "text/css; charset=utf-8",
        "json": "application/json",
        "bin": "application/octet-stream",
        // .gz 是页面自己用 DecompressionStream 解的原始字节，绝不能标
        // Content-Encoding，否则 WebKit 会透明解压把字节数弄错。
        "gz": "application/gzip",
        "glb": "model/gltf-binary",
        "svg": "image/svg+xml",
        "png": "image/png",
        "jpg": "image/jpeg",
        "jpeg": "image/jpeg",
        "wasm": "application/wasm",
    ]

    /// 包内 Web3D 根目录。注意（发版实测）：同步文件夹组会把资源文件
    /// **平铺**拷进 .app 根目录、不保留子目录（肖像也是这样，见
    /// PortraitLoader 的多路查找）。所以查找顺序是：Web3D 子目录
    /// （若将来构建保留结构）→ 包根按文件名（实际布局）。Web3D 内
    /// 全部文件经核对无重名，平铺查找不会串文件。
    private static let rootURL: URL? =
        Bundle.main.resourceURL?.appendingPathComponent("Web3D", isDirectory: true)

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let requestURL = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "study3d", code: -1))
            return
        }
        // 文件读取放到后台队列，不堵主线程；4MB 级分片整读整发足够快。
        DispatchQueue.global(qos: .userInitiated).async {
            guard let fileURL = Self.fileURL(for: requestURL) else {
                Self.noteMissing(requestURL.path)
                let missPath = requestURL.path
                DispatchQueue.main.async {
                    Self.onServe?("MISS " + missPath, Self.servedCount)
                }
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
                Self.noteServed()
                let servedNow = Self.servedCount
                let servedPath = requestURL.path
                DispatchQueue.main.async {
                    Self.onServe?(servedPath, servedNow)
                }
                urlSchemeTask.didReceive(response)
                urlSchemeTask.didReceive(data)
                urlSchemeTask.didFinish()
            } catch {
                Self.noteMissing(requestURL.path)
                urlSchemeTask.didFailWithError(NSError(domain: "study3d", code: -1))
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // 响应在后台队列整发，停止时无在途状态需要清理。
    }

    private static func noteServed() {
        stateLock.lock(); servedCount += 1; stateLock.unlock()
    }

    private static func noteMissing(_ path: String) {
        stateLock.lock(); missingPaths.append(path); stateLock.unlock()
        print("[Web3D] 包内缺失资源: \(path)")
    }

    /// study3d://local/<path> → 包内文件；目录路径补 index.html。
    /// 查找顺序：① Web3D/<path>（保留结构时）② 包根目录按文件名
    /// （同步组平铺后的实际布局，与 PortraitLoader 同一套路）。
    private static func fileURL(for url: URL) -> URL? {
        var path = url.path
        if path.isEmpty || path == "/" { path = "/atlas/index.html" }
        if path.hasSuffix("/") { path += "index.html" }
        if path == "/atlas" { path = "/atlas/index.html" }
        let relative = path.hasPrefix("/") ? String(path.dropFirst()) : path
        // ① 保留目录结构的情况
        if let root = rootURL {
            let candidate = root.appendingPathComponent(relative).standardizedFileURL
            let rootPath = root.standardizedFileURL.path
            if candidate.path.hasPrefix(rootPath + "/"),
               isFile(candidate) {
                return candidate
            }
        }
        // ② 平铺布局：按文件名在包根找（Web3D 内无重名，已核对）
        let fileName = (relative as NSString).lastPathComponent
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        if !base.isEmpty,
           let found = Bundle.main.url(forResource: base, withExtension: ext),
           isFile(found) {
            return found
        }
        return nil
    }

    private static func isFile(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
    }
}
