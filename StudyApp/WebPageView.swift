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
// （StudyApp/Web3D/：图谱页 v11 + /models 全部数据约 96MB、肌肉页本地
// 副本 + three.js 库 + GLB 模型 + muscle-data.json），打开时经自定义
// scheme `study3d://` 从包内加载，断网可用。页面里的绝对路径
// （/models/atlas.json、/atlas/assets/...）原样保留，由
// LocalWeb3DSchemeHandler 按路径映射到包内 Web3D 目录，不改页面文件。
// 肌肉页仅打包副本改了三处 CDN 地址为包内相对路径，线上版一字未动。
// 入口仍传线上 https 地址（「用 Safari 打开」也用它），WebPageView 内部
// 把这两个已知地址换成本地 scheme 地址加载。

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

    /// v2.9.0：已知 3D 页地址 → 包内本地地址；其他地址原样。
    static func resolvedURL(for url: URL) -> URL {
        Study3DPages.localURL(for: url) ?? url
    }

    /// 统一加载请求：本地 scheme 地址直连（无缓存策略可言），
    /// 线上地址沿用 v2.8.5 的绕缓存策略。
    static func loadRequest(for url: URL) -> URLRequest {
        let resolved = resolvedURL(for: url)
        if resolved.scheme == LocalWeb3DSchemeHandler.scheme {
            return URLRequest(url: resolved)
        }
        return modelPageRequest(url: resolved)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading, loadError: $loadError)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalWeb3DSchemeHandler.shared,
                                   forURLScheme: LocalWeb3DSchemeHandler.scheme)
        // v2.9.0 图谱像素取证通道：页面内采样确认模型真渲染后经
        // study3D 通道上报，Coordinator 把信号写到 WebView 的无障碍
        // 标识/标签上供 UI 测试读取（整屏截图在模拟器软件 GL 下会
        // 60 秒快照超时，实测不可用，取证改在页面内做）。
        config.userContentController.add(context.coordinator, name: "study3D")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.accessibilityIdentifier = "webpage.webview"
        webView.navigationDelegate = context.coordinator
        context.coordinator.lastReloadToken = reloadToken
#if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
#endif
        webView.load(Self.loadRequest(for: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            uiView.load(Self.loadRequest(for: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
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
                DispatchQueue.main.async {
                    webView.accessibilityIdentifier = "webpage.modelReady"
                    webView.accessibilityLabel = label
                }
                print("[Study3D] \(label)")
            case "pageStats", "bootError":
                // 页面状态/错误写进无障碍标签（标识不变），测试轮询可读，
                // 排障时能看到页面卡在哪一步、采样统计是多少。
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
                DispatchQueue.main.async {
                    if webView.accessibilityIdentifier != "webpage.modelReady" {
                        webView.accessibilityLabel = label
                    }
                }
                print("[Study3D] \(label)")
            default:
                break
            }
        }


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
                webView.load(WebPageView.loadRequest(for: currentURL))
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
            // v2.9.0：图谱本地副本自带启动遮罩（#app-boot，含加载文案与
            // 页面级错误提示+重试）。看门狗判空白时要把遮罩文案剔掉，
            // 否则遮罩会把真白屏「垫」成有内容；页面已自报错误
            // （window.__studyBootError）时不叠加原生错误层，免得双层提示。
            let script = """
            (function() {
              var b = document.body;
              if (!b) return true;
              if (window.__studyBootError) return false;
              var text = (b.innerText || '');
              var boot = document.getElementById('app-boot');
              if (boot) text = text.replace(boot.innerText || '', '');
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
    /// 44 个文件经核对无重名，平铺查找不会串文件。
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
