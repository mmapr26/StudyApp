import SwiftUI

/// 四个入口：教基 / 学科体育 / 刷题 / 我的。
/// v2.8.0：按用户确认恢复系统 TabView 原位（iPad 顶部、iPhone 底部），
/// 撤回 v2.7.1 自绘固定底栏；教基/体育的固定停靠侧栏保留。
/// 已知限制：iPad 竖屏/窗口模式下顶部胶囊可能压住侧栏上沿。
struct ContentView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var updateChecker: UpdateChecker
    @EnvironmentObject var display: DisplaySettings
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            BeisongView()
                .tabItem { Label("教基", systemImage: "book.closed.fill") }
                .tag(0)
            TiyuView()
                .tabItem { Label("学科体育", systemImage: "sportscourt.fill") }
                .tag(1)
            QuizView()
                .tabItem { Label("刷题", systemImage: "list.bullet.rectangle.portrait.fill") }
                .tag(2)
            ProfileView(selectedTab: $tab)
                .tabItem { Label("我的", systemImage: "person.crop.circle.fill") }
                .tag(3)
                .updateBadge(updateChecker.hasUpdate)
        }
        .tint(AppTheme.blue)
        // autoFreq / 真题标识点按跳转题目页（sheet，关掉回原位置）
        .quizJumpSheet()
        .background(AppTheme.pageBackground.ignoresSafeArea())
        // 外观按「显示与布局」里的设置来（跟随系统 / 浅色 / 深色）
        .preferredColorScheme(display.colorScheme)
        // 启动自动检查弹的轻提示：点「下载」拿安装包，点「稍后」这次就不再弹
        .alert(item: $updateChecker.launchPrompt) { prompt in
            Alert(
                title: Text("发现新版 v\(prompt.version)"),
                message: Text(prompt.notes),
                primaryButton: .default(Text("下载安装包")) {
                    updateChecker.openDownload(prompt.ipaURL)
                },
                secondaryButton: .cancel(Text("稍后"))
            )
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(ContentStore())
        .environmentObject(ProgressStore())
        .environmentObject(AvatarStore())
        .environmentObject(UpdateChecker())
        .environmentObject(DisplaySettings())
}
