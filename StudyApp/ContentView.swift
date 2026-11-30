import SwiftUI

/// 底部 3 个按钮：教基 / 学科体育 / 我的。
struct ContentView: View {
    @EnvironmentObject var webStore: WebViewStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var updateChecker: UpdateChecker
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            WebTabView(page: .beisong)
                .tabItem { Label("教基", systemImage: "book.closed.fill") }
                .tag(0)
            WebTabView(page: .tiyu)
                .tabItem { Label("学科体育", systemImage: "sportscourt.fill") }
                .tag(1)
            ProfileView(selectedTab: $tab)
                .tabItem { Label("我的", systemImage: "person.crop.circle.fill") }
                .tag(2)
                .updateBadge(updateChecker.hasUpdate)
        }
        .tint(AppTheme.blue)
        .preferredColorScheme(.light)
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
        .onChange(of: tab) { newTab in
            if newTab == 2 {
                progressStore.refreshAll(from: webStore)
            }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(ProgressStore())
        .environmentObject(WebViewStore())
        .environmentObject(AvatarStore())
        .environmentObject(UpdateChecker())
}
