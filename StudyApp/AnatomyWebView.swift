import SwiftUI
import WebKit

// MARK: - v2.10.0：3D 解剖与训练（anatomy-training-module 离线集成）
//
// React+Vite 构建的解剖训练模块整包打进 App（StudyApp/AnatomyModule/，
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

struct AnatomyWebViewScreen: View {
    @StateObject private var store = AnatomyStatusStore()

    var body: some View {
        VStack(spacing: 0) {
            AnatomyWebView(store: store)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            // 低调状态条：可见文字只是友好文案，原始状态串放无障碍标签。
            HStack(spacing: 6) {
                Text(store.statusText)
                    .font(.system(size: 9))
                    .foregroundColor(AppTheme.secondaryText)
                    .lineLimit(1)
                    .accessibilityIdentifier("anatomy.status")
                    .accessibilityLabel(store.status)
                Spacer()
            }
            .frame(height: 16)
            .padding(.horizontal, 8)
            .background(AppTheme.pageBackground)
        }
        .navigationTitle("3D 解剖与训练")
        .navigationBarTitleDisplayMode(.inline)
        .background(AppTheme.pageBackground)
    }
}

/// 页面上报的最近状态（原始串），由 Coordinator 在主线程写入。
final class AnatomyStatusStore: ObservableObject {
    /// 初始值保证状态条从第一帧就在无障碍树里，测试不用等元素出现。
    @Published var status: String = "loading"

    /// 状态条上给人看的友好文案（原始串只进无障碍标签）。
    var statusText: String {
        if status.hasPrefix("modelLoaded") { return "模型已就绪" }
        if status.hasPrefix("structure") { return "已选中结构" }
        if status.hasPrefix("ready") { return "页面已就绪" }
        return "本地资源加载状态"
    }

    func note(_ newStatus: String) {
        if status != newStatus { status = newStatus }
    }
}

// MARK: - WKWebView 容器

struct AnatomyWebView: UIViewRepresentable {
    @ObservedObject var store: AnatomyStatusStore

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(AnatomySchemeHandler.shared,
                                   forURLScheme: AnatomySchemeHandler.scheme)
        config.userContentController.add(context.coordinator, name: "anatomy")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.accessibilityIdentifier = "anatomy.webview"
        // 测试不需要 WebView 内部的无障碍树，砍掉它让整屏快照变轻：
        // WebView 重载（加载 16MB 模型）时其远程 AX 子树会拖垮快照、
        // 让 anatomy.status 等原生标记在窗口内读不到（v2.9.0/v2.10.0 两次实测教训）。
        webView.accessibilityElementsHidden = true
#if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
#endif
        webView.load(URLRequest(url: AnatomySchemeHandler.entryURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // 只在 makeUIView 里加载一次；SwiftUI 重绘不重载页面（模型 16MB，
        // 重载既慢又丢视角）。内容进程被回收时由 Coordinator 兜底重载。
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private let store: AnatomyStatusStore
        private var didAutoReloadAfterTerminate = false

        init(store: AnatomyStatusStore) {
            self.store = store
        }

        // 页面上报：{type:'ready'} / {type:'modelLoaded', key} /
        // {type:'structure', key} → 状态串原样拼好写进 store。
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "anatomy",
                  let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }
            let key = body["key"] as? String
            let status = key.map { "\(type) \($0)" } ?? type
            DispatchQueue.main.async { [weak self] in
                self?.store.note(status)
            }
            print("[Anatomy] \(status)")
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            // 大 3D 页面内存压力下内容进程可能被系统回收：自动重载一次。
            store.note("contentProcessTerminated")
            guard !didAutoReloadAfterTerminate else { return }
            didAutoReloadAfterTerminate = true
            webView.load(URLRequest(url: AnatomySchemeHandler.entryURL))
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
