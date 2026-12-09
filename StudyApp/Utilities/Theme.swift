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
}
