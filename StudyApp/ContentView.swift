import SwiftUI

/// 底部 3 个按钮：教基 / 学科体育 / 我的。
/// v2.0：全原生（SwiftUI），不再包网页。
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
            ProfileView(selectedTab: $tab)
                .tabItem { Label("我的", systemImage: "person.crop.circle.fill") }
                .tag(2)
                .updateBadge(updateChecker.hasUpdate)
        }
        .tint(AppTheme.blue)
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
