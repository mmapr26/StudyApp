import Foundation

// MARK: - v2.13.11 卡片 ↔ 3D 图谱深链
//
// 运动解剖/运动生理相关卡片页嵌 3D 模型（边背边转）：按卡片标题/知识点/
// 小节关键词映射到图谱结构（英文概念名，已核对存在于 atlas.json 概念表）
// 与剥离档位（0皮肤 1肌肉 2内脏 3血管神经 4骨骼 5X光，与
// AtlasModule/atlas3d-overlay.js 的 PEELS 同序）。无映射的卡不显示入口，
// 不打扰背诵主流程。纯逻辑，单测见 Atlas3DTests。

struct AtlasDeepLink: Equatable {
    /// 图谱概念英文名（搜索定位用），如 "cavity of right ventricle"。
    let structureQuery: String
    /// 入口/嵌入块显示的中文结构名。
    let displayName: String
    /// 剥离档位 0...5。
    let peelLevel: Int

    /// 注入页面的 JS（window.__atlas3dFocus 由覆盖层提供）。
    var javaScript: String {
        let escaped = structureQuery
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        return "window.__atlas3dFocus && window.__atlas3dFocus('\(escaped)', \(peelLevel))"
    }

    /// 卡片嵌入模式入口 URL（覆盖层读 embed/focus/peel 参数）。
    var embedURL: URL {
        var components = URLComponents()
        components.scheme = AtlasSchemeHandler.scheme
        components.host = "app"
        components.path = "/index.html"
        components.queryItems = [
            URLQueryItem(name: "embed", value: "1"),
            URLQueryItem(name: "focus", value: structureQuery),
            URLQueryItem(name: "peel", value: String(peelLevel)),
        ]
        return components.url ?? AtlasSchemeHandler.entryURL
    }
}

enum AtlasCardLink {
    /// 关键词（中文）→ 深链。顺序即优先级：具体结构在前、系统大类在后。
    static let rules: [(keywords: [String], link: AtlasDeepLink)] = [
        (["右心室"], .init(structureQuery: "cavity of right ventricle", displayName: "右心室", peelLevel: 3)),
        (["左心室"], .init(structureQuery: "cavity of left ventricle", displayName: "左心室", peelLevel: 3)),
        (["右心房"], .init(structureQuery: "cavity of right atrium", displayName: "右心房", peelLevel: 3)),
        (["左心房"], .init(structureQuery: "cavity of left atrium", displayName: "左心房", peelLevel: 3)),
        (["二尖瓣"], .init(structureQuery: "anterior leaflet of mitral valve", displayName: "二尖瓣", peelLevel: 3)),
        (["三尖瓣"], .init(structureQuery: "anterior leaflet of tricuspid valve", displayName: "三尖瓣", peelLevel: 3)),
        (["心脏", "心率", "心输出量", "每搏输出量", "心动周期"],
         .init(structureQuery: "heart", displayName: "心脏", peelLevel: 3)),
        (["主动脉"], .init(structureQuery: "ascending aorta", displayName: "升主动脉", peelLevel: 3)),
        (["肺活量", "肺通气", "呼吸", "肺泡"],
         .init(structureQuery: "right lung", displayName: "右肺", peelLevel: 2)),
        (["气管"], .init(structureQuery: "trachea", displayName: "气管", peelLevel: 2)),
        (["膈肌", "膈"], .init(structureQuery: "diaphragm", displayName: "膈肌", peelLevel: 1)),
        (["股四头肌"], .init(structureQuery: "left rectus femoris", displayName: "股四头肌", peelLevel: 1)),
        (["股二头肌"], .init(structureQuery: "long head of left biceps femoris", displayName: "股二头肌", peelLevel: 1)),
        (["肱二头肌"], .init(structureQuery: "long head of left biceps brachii", displayName: "肱二头肌", peelLevel: 1)),
        (["肱三头肌"], .init(structureQuery: "long head of left triceps brachii", displayName: "肱三头肌", peelLevel: 1)),
        (["三角肌"], .init(structureQuery: "left deltoid", displayName: "三角肌", peelLevel: 1)),
        (["胸大肌"], .init(structureQuery: "left pectoralis major", displayName: "胸大肌", peelLevel: 1)),
        (["背阔肌"], .init(structureQuery: "left latissimus dorsi", displayName: "背阔肌", peelLevel: 1)),
        (["臀大肌"], .init(structureQuery: "left gluteus maximus", displayName: "臀大肌", peelLevel: 1)),
        (["腓肠肌", "小腿三头肌"], .init(structureQuery: "medial head of left gastrocnemius", displayName: "腓肠肌", peelLevel: 1)),
        (["腹直肌"], .init(structureQuery: "left rectus abdominis", displayName: "腹直肌", peelLevel: 1)),
        (["股骨"], .init(structureQuery: "femur", displayName: "股骨", peelLevel: 4)),
        (["肱骨"], .init(structureQuery: "humerus", displayName: "肱骨", peelLevel: 4)),
        (["胫骨"], .init(structureQuery: "tibia", displayName: "胫骨", peelLevel: 4)),
        (["肩胛骨"], .init(structureQuery: "scapula", displayName: "肩胛骨", peelLevel: 4)),
        (["脊柱"], .init(structureQuery: "vertebral column", displayName: "脊柱", peelLevel: 4)),
        (["骨骼肌", "肌肉收缩", "肌纤维"],
         .init(structureQuery: "left rectus femoris", displayName: "股四头肌", peelLevel: 1)),
        (["骨", "关节"], .init(structureQuery: "femur", displayName: "骨骼", peelLevel: 4)),
        (["肾"], .init(structureQuery: "right kidney", displayName: "右肾", peelLevel: 2)),
        (["肝"], .init(structureQuery: "liver", displayName: "肝", peelLevel: 2)),
        (["胃"], .init(structureQuery: "stomach", displayName: "胃", peelLevel: 2)),
        (["神经", "脊髓"], .init(structureQuery: "spinal cord", displayName: "脊髓", peelLevel: 3)),
        (["脑"], .init(structureQuery: "brain", displayName: "脑", peelLevel: 3)),
    ]

    /// 只对运动解剖/运动生理学科卡片给入口；其余学科一律 nil。
    static func link(subject: String, title: String, subchapter: String,
                     knowledgePoint: String?) -> AtlasDeepLink? {
        guard subject.contains("运动解剖") || subject.contains("运动生理") else { return nil }
        let haystack = [title, subchapter, knowledgePoint ?? ""].joined(separator: " ")
        for rule in rules where rule.keywords.contains(where: { haystack.contains($0) }) {
            return rule.link
        }
        return nil
    }

    static func link(for card: TiyuCard) -> AtlasDeepLink? {
        link(subject: card.subject, title: card.displayTitle,
             subchapter: card.subchapter, knowledgePoint: card.knowledgePoint)
    }
}

// MARK: - 卡片页嵌入 3D 模型块
//
// 独立 WKWebView 实例（不与图谱保活实例抢同一个 WebView），加载
// index.html?embed=1&focus=…&peel=…，覆盖层隐藏外围控件只留模型+标签，
// 拖动旋转/双指缩放/点选出名与全屏图谱一致。默认折叠、点开才创建，
// 不吃背诵主流程内存；展开后 iPad 标注模式的墨迹覆盖层盖在整页之上，
// 可直接在模型旁手写标注引线（复用既有 Pencil 标注）。
import SwiftUI
import WebKit

struct AtlasCardEmbedView: View {
    let link: AtlasDeepLink
    @EnvironmentObject var display: DisplaySettings
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "cube.transparent")
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.blue)
                Text("3D 模型 · \(link.displayName)")
                    .appFont(14, .semibold)
                Spacer()
                Button(expanded ? "收起" : "展开模型") { expanded.toggle() }
                    .appFont(13, .semibold)
                    .foregroundColor(AppTheme.blue)
                    .accessibilityIdentifier("atlas.cardEmbedToggle")
            }
            if expanded {
                AtlasEmbedWebView(url: link.embedURL, pageZoom: display.webPageZoom)
                    .frame(height: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.black.opacity(0.08), lineWidth: 1)
                    )
                    .accessibilityIdentifier("atlas.cardEmbed")
                Text("拖动旋转 · 双指缩放 · 点部位出名称；iPad 标注模式可在模型旁手写引线")
                    .appFont(12)
                    .foregroundColor(AppTheme.secondaryText)
                    .lineLimit(1)
            }
            NavigationLink(destination: AtlasWebViewScreen(deepLink: link)) {
                Text("在人体图谱中打开 · \(link.displayName)")
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.blue)
                    .lineLimit(1)
            }
            .accessibilityIdentifier("atlas.cardEntry")
        }
        .padding(12)
        .background(AppTheme.cardBackground)
        .cornerRadius(14)
    }
}

/// 嵌入专用 WebView：与图谱页共用 scheme handler，导航锁定同口径。
struct AtlasEmbedWebView: UIViewRepresentable {
    let url: URL
    var pageZoom: CGFloat = 1

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(AtlasSchemeHandler.shared,
                                   forURLScheme: AtlasSchemeHandler.scheme)
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.scrollView.isScrollEnabled = false
        webView.pageZoom = pageZoom
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if abs(webView.pageZoom - pageZoom) > 0.001 { webView.pageZoom = pageZoom }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(navigationAction.request.url?.scheme == AtlasSchemeHandler.scheme
                            ? .allow : .cancel)
        }
    }
}
