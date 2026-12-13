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

    /// 目录连续列表样式（2026-12-13 用户 iPad 截图反馈：目录是分开的几块）。
    /// 原先目录 List 没设 listStyle，吃系统默认 insetGrouped：每个 Section
    /// 是一张圆角卡片、段与段之间留大块空白，顶部搜索/对比/chips 又各是
    /// 一块不同底色，叠起来就是分块感。改 plain 连续行 + 细分隔线，
    /// 全目录同一底色（cardBackground），行高下限收到 40。
    func directoryListStyle() -> some View {
        self
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(AppTheme.cardBackground)
            .environment(\.defaultMinListRowHeight, DirectoryLayout.minRowHeight)
    }

    /// 目录行统一内边距/底色/分隔线：选中行浅蓝底，其余与目录同底，
    /// 行与行之间只靠一条细分隔线分开，不再是悬浮卡片。
    func directoryRow(selected: Bool = false) -> some View {
        self
            .listRowInsets(EdgeInsets(top: DirectoryLayout.rowVerticalInset,
                                      leading: DirectoryLayout.horizontal,
                                      bottom: DirectoryLayout.rowVerticalInset,
                                      trailing: DirectoryLayout.horizontal))
            .listRowBackground(selected ? AppTheme.blue.opacity(0.10) : AppTheme.cardBackground)
            .listRowSeparatorTint(AppTheme.divider)
    }
}

// MARK: - 目录连续布局间距规范（教基侧栏 / 体育侧栏 / iPhone 列表三处共用）
//
// 一套数值管全部目录元素：左右统一 12、块与块之间统一 6、行上下内边距 2、
// 分组标题上 8 下 2。搜索框/对比条/chips/章节行都按这套排，不再各留各的空白。
enum DirectoryLayout {
    /// 目录左右统一边距（顶部行、搜索框、对比条、chips、章节行、分组标题一致）
    static let horizontal: CGFloat = 12
    /// 块与块之间的统一间距（顶部行→搜索框→对比条→chips→列表）
    static let segmentSpacing: CGFloat = 6
    /// 章节/学科行上下内边距
    static let rowVerticalInset: CGFloat = 2
    /// 分组标题上方间距（与上一组最后一行之间）
    static let sectionHeaderTop: CGFloat = 8
    /// 分组标题下方间距（标题与本组第一行之间）
    static let sectionHeaderBottom: CGFloat = 2
    /// 目录行高下限（系统默认 44，收到 40；内容更高的行不受影响）
    static let minRowHeight: CGFloat = 40
}

/// 目录分组标题（附录/思维导图/3D 解剖/人物总表等静态分组）：
/// 与可折叠的大类标题同一字号、同一间距、同一底色，plain 列表里
/// 吸顶时也不会露出系统默认的半透明条。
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
