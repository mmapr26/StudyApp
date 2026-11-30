import SwiftUI

/// 配色：按用户发的参考图（粉笔风）：白底为主、蓝色为辅。
enum AppTheme {
    /// 主蓝 #1677FF（按钮、图标、选中态、进度条）
    static let blue = Color(red: 0.09, green: 0.47, blue: 1.0)
    /// 页面底色 #F5F7FA（浅灰蓝）
    static let pageBackground = Color(red: 0.96, green: 0.97, blue: 0.98)
    /// 卡片白
    static let cardBackground = Color.white
    /// 次要文字
    static let secondaryText = Color(red: 0.45, green: 0.48, blue: 0.55)
    /// 分隔线
    static let divider = Color(red: 0.90, green: 0.92, blue: 0.95)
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

    /// 白卡片样式（参考图：圆角 16、白底、轻阴影）
    func studyCard() -> some View {
        self
            .background(AppTheme.cardBackground)
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.05), radius: 8, x: 0, y: 2)
    }
}
