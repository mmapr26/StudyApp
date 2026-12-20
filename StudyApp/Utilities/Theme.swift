import SwiftUI

// MARK: - 配色：白底蓝字（浅色）/ 深灰底（深色），跟随系统
enum AppTheme {
    /// 主蓝 #1677FF（按钮、图标、选中态、进度条）
    static let blue = Color(red: 0.09, green: 0.47, blue: 1.0)
    /// 页面底色：浅色 #F5F7FA / 深色 #1C1C1E（v2.1.0：原来是纯黑，列表间隙与空态露出来就是黑边/黑块）
    static let pageBackground = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
            : UIColor(red: 0.96, green: 0.97, blue: 0.98, alpha: 1)
    })
    /// 卡片底色：浅色白 / 深色 #1C1C1E
    static let cardBackground = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
            : UIColor.white
    })
    /// 次要文字（v2.2.0 加深一次，v2.2.2 再加深：浅色 (0.34,0.36,0.42) → (0.28,0.30,0.36)，
    /// 深色 (0.74,0.76,0.80) → (0.82,0.84,0.88)；对比度不够是字迹不锐利的主因之一）
    static let secondaryText = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.82, green: 0.84, blue: 0.88, alpha: 1)
            : UIColor(red: 0.28, green: 0.30, blue: 0.36, alpha: 1)
    })
    /// 次要文字·深（v2.4.2 方案 A：“例：”这类原来是浅灰，看着发虚；改成只比正文浅一级）
    static let deepSecondaryText = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.82, green: 0.84, blue: 0.88, alpha: 1)
            : UIColor(red: 0.16, green: 0.17, blue: 0.20, alpha: 1)
    })
    /// 分隔线
    static let divider = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.22, green: 0.22, blue: 0.24, alpha: 1)
            : UIColor(red: 0.90, green: 0.92, blue: 0.95, alpha: 1)
    })
    /// ★★★ 红底
    static let star3Background = Color(red: 0.85, green: 0.20, blue: 0.25)
    /// ★★ 蓝底
    static let star2Background = Color(red: 0.10, green: 0.45, blue: 0.95)
    /// ★ 白底黑字
    static let star1Background = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.28, green: 0.28, blue: 0.30, alpha: 1)
            : UIColor.white
    })
    static let star1Text = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white
            : UIColor.black
    })
    /// 警示底色（易错点 / 勘误）
    static let warnBackground = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.35, green: 0.25, blue: 0.08, alpha: 1)
            : UIColor(red: 1.0, green: 0.96, blue: 0.85, alpha: 1)
    })
    /// 口诀 / 例子底色
    static let noteBackground = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.10, green: 0.22, blue: 0.38, alpha: 1)
            : UIColor(red: 0.92, green: 0.96, blue: 1.0, alpha: 1)
    })
}

extension View {
    /// 有新版时在 tab 上打一个小红点（用 badge 数字 1 实现，无新版不显示）。
    @ViewBuilder func updateBadge(_ show: Bool) -> some View {
        if show {
            self.badge(1)
        } else {
            self
        }
    }

    /// 白卡片样式（圆角 16、白底、轻阴影；深色下自动变深灰）
    func studyCard() -> some View {
        self
            .background(AppTheme.cardBackground)
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.05), radius: 8, x: 0, y: 2)
    }

    /// 列表底色与页面底色一致（v2.1.0：去掉 List 默认底色，深色下不再露纯黑条）。
    func pageListStyle() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(AppTheme.pageBackground)
    }

    /// 目录连续滚动样式（2026-12-13 分块反馈 → plain List；2026-12-18
    /// 真机仍见「目录中间有空格」后改 ScrollView + LazyVStack）。
    /// plain List 的段间距、section header/footer 占位、行高下限与
    /// content inset 都是系统给的、代码里看不见，收不干净：分组之间
    /// 实测间隙远大于 header 自身的 padding。目录行本来就全是自绘
    /// Button（选择态也自绘），不需要 List——换成 spacing=0 的
    /// LazyVStack 后每一 pt 间距都由 DirectoryLayout 决定，分组标题
    /// 靠 pinnedViews 吸顶（与 plain List 同款），不再有系统段间距。
    func directoryScrollStyle() -> some View {
        self
            .background(AppTheme.cardBackground)
    }

    /// 目录行统一内边距/底色/分隔线：选中行浅蓝底，其余与目录同底，
    /// 行与行之间只靠一条细分隔线分开，不再是悬浮卡片。
    /// 内边距自己给（不靠 listRowInsets）：目录已是 ScrollView，
    /// 人物目录在 iPhone 分类页仍嵌在 List 的 DisclosureGroup 里，
    /// 那边把系统行内边距/分隔线清零、只留这一套，避免双份间距。
    func directoryRow(selected: Bool = false) -> some View {
        self
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: DirectoryLayout.minRowContentHeight)
            .padding(.horizontal, DirectoryLayout.horizontal)
            .padding(.vertical, DirectoryLayout.rowVerticalInset)
            .background(selected ? AppTheme.blue.opacity(0.10) : AppTheme.cardBackground)
            .overlay(alignment: .bottom) {
                Divider().padding(.leading, DirectoryLayout.horizontal)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(selected ? AppTheme.blue.opacity(0.10) : AppTheme.cardBackground)
            .listRowSeparator(.hidden)
    }

    /// iPad 分栏的目录栏容器：宽度由调用方按窗口宽算好后显式给定，
    /// 裁剪到栏内——目录内容再宽也不许画到内容区上。
    func directorySidebarPane(identifier: String, width: CGFloat) -> some View {
        self
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .background(AppTheme.cardBackground)
            .clipped()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(identifier)
    }

    /// iPad 分栏的内容栏容器：只占目录栏之外的剩余宽度并裁剪。
    /// 原先详情 NavigationStack 在 HStack 里没有显式宽度/裁剪，
    /// 详情内 GeometryReader、翻页 dragOffset、标注画布 overlay、
    /// WebView 等贪宽/偏移内容能画出详情栏、压到目录上（用户真机
    /// 「打开内容时目录和内容相互遮挡」）。显式剩余宽 + clipped
    /// 后内容最左只能到分隔线为止。
    func directoryDetailPane(identifier: String, width: CGFloat) -> some View {
        self
            .frame(width: max(width, 0))
            .frame(maxHeight: .infinity)
            .background(AppTheme.pageBackground)
            .clipped()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(identifier)
    }
}

// MARK: - 目录连续布局间距规范（教基侧栏 / 体育侧栏 / iPhone 列表三处共用）
//
// 一套数值管全部目录元素：左右统一 12、块与块之间统一 4、行上下内边距 2、
// 分组标题上 6 下 2。搜索框/对比条/chips/章节行都按这套排，不再各留各的空白。
// 目录是 spacing=0 的 LazyVStack，这里就是全部间距，没有系统段间距叠加。
enum DirectoryLayout {
    /// 目录左右统一边距（顶部行、搜索框、对比条、chips、章节行、分组标题一致）
    static let horizontal: CGFloat = 12
    /// 块与块之间的统一间距（顶部行→搜索框→对比条→chips→目录）
    static let segmentSpacing: CGFloat = 4
    /// 章节/学科行上下内边距
    static let rowVerticalInset: CGFloat = 2
    /// 分组标题上方间距（与上一组最后一行之间）
    static let sectionHeaderTop: CGFloat = 6
    /// 分组标题下方间距（标题与本组第一行之间）
    static let sectionHeaderBottom: CGFloat = 0
    /// 筛选 chips 横向间距（紧贴排布，不按列撑开；见 DirectoryChipFlowLayout）。
    /// 取 7 而非 8：iPhone 兼容缩放下 8pt 实测帧间隙 10.05pt，
    /// 会越过 ≤10pt 的紧凑断言；7pt 缩放后仍紧贴且留有余量。
    static let chipHorizontalSpacing: CGFloat = 7
    /// 筛选 chips 行距（换行时上下两行之间）
    static let chipRowSpacing: CGFloat = 6
    /// 目录行内容高下限（入口行单行文字约 20，补到 32 保点按区；
    /// 加上下内边距整行 36；章节行内容约 40，不受影响）
    static let minRowContentHeight: CGFloat = 28
    /// iPad 目录栏宽（窗口够宽时）；窄窗口按比例收窄，见 sidebarWidth
    static let sidebarWidth: CGFloat = 340
    /// 目录栏收起后的窄条宽
    static let collapsedRailWidth: CGFloat = 48

    /// 按窗口宽算目录栏宽：宽窗口固定 340；窄窗口（竖屏/分屏）按
    /// 38% 收窄、下限 300，保证内容区始终有独立剩余宽度、两栏
    /// 不重叠（原先固定 340 + 详情无显式宽，窄窗下详情被挤压溢出）。
    static func sidebarWidth(windowWidth: CGFloat, collapsed: Bool) -> CGFloat {
        if collapsed { return collapsedRailWidth }
        return min(sidebarWidth, max(300, windowWidth * 0.38))
    }
}

/// 目录分组标题（附录/思维导图/3D 解剖/人物总表等静态分组）：
/// 与可折叠的大类标题同一字号、同一间距、同一底色，LazyVStack
/// 吸顶时底色不透明、不会透出下面滚过的行。
struct DirectorySectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .appFont(14, .semibold)
            .foregroundColor(AppTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DirectoryLayout.horizontal)
            .padding(.top, DirectoryLayout.sectionHeaderTop)
            .padding(.bottom, DirectoryLayout.sectionHeaderBottom)
            .background(AppTheme.cardBackground)
    }
}

/// 目录筛选 chips 的左对齐紧凑流式排布（2026-12-20 用户第三次报目录
/// 空格，iPad 截图圈出教基顶部 chips 横向大空档）。
/// 根因：原先 LazyVGrid 三列 flexible——列宽按容器均分，短 chip 靠列
/// 左侧、列内剩余宽全是空白，相邻 chip 视觉间隙达几十 pt，行/列
/// 间距参数再小也收不掉。这里按每个 chip 的固有宽从左往右紧贴排，
/// 横向只留 chipHorizontalSpacing，放不下才换行、下一行仍左对齐；
/// 窄侧栏（300）与 iPhone 兼容宽（320）自动换行，chip 不压缩、
/// 不截断、全部可见。sizeThatFits 返回提案全宽，容器在 VStack 里
/// 不会被居中，首行/次行左缘都与目录左右边距对齐。
struct DirectoryChipFlowLayout: Layout {
    var horizontalSpacing: CGFloat = DirectoryLayout.chipHorizontalSpacing
    var rowSpacing: CGFloat = DirectoryLayout.chipRowSpacing

    /// 按固有尺寸逐个排位：返回每个子视图的左上角（相对容器原点）
    /// 与容器尺寸。maxWidth 为无穷（无宽度提案）时单行排完。
    private func arrange(subviews: Subviews, maxWidth: CGFloat) -> (positions: [CGPoint], size: CGSize) {
        var positions: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var contentWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                contentWidth = max(contentWidth, x - horizontalSpacing)
                x = 0
                y += rowHeight + rowSpacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        if !subviews.isEmpty {
            contentWidth = max(contentWidth, x - horizontalSpacing)
            y += rowHeight
        }
        // 有宽度提案时占满提案宽（左对齐靠 placeSubviews 从 minX 排），
        // 免得 VStack 把窄于容器的 chips 块居中、左缘又飘出空档。
        let width = maxWidth.isFinite ? maxWidth : contentWidth
        return (positions, CGSize(width: width, height: y))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews: subviews, maxWidth: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(subviews: subviews, maxWidth: bounds.width)
        for (subview, position) in zip(subviews, result.positions) {
            // 按固有尺寸放置：chip 永不被压窄截断，放不下靠换行解决。
            subview.place(at: CGPoint(x: bounds.minX + position.x,
                                      y: bounds.minY + position.y),
                          proposal: ProposedViewSize(subview.sizeThatFits(.unspecified)))
        }
    }
}
