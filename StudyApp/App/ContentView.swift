import SwiftUI

/// 四个入口：教基 / 学科体育 / 刷题 / 我的。
/// v2.8.0：按用户确认恢复系统 TabView 原位（iPad 顶部、iPhone 底部），
/// 撤回 v2.7.1 自绘固定底栏；教基/体育的固定停靠侧栏保留。
/// iPad 分栏两栏显式分宽+裁剪（见 BeisongView/TiyuView），
/// 顶部系统标签胶囊只占安全区、不压目录与内容。
struct ContentView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var updateChecker: UpdateChecker
    @EnvironmentObject var display: DisplaySettings
    @EnvironmentObject var compareBasket: CompareBasketStore
    @State private var tab = 0
    /// 卡片对比页（底部对比篮「开始对比」打开；篮子在对比页退出后保留）
    @State private var showCompare = false
    /// 对比篮加满被拒的提示（监听 basket.fullNoticeCount 变化弹一次）
    @State private var showCompareFullAlert = false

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
        // 卡片对比篮细栏：篮子非空时在底部预留一条空间（safeAreaInset），
        // 目录/内容滚动区随之收短——原先 overlay 浮在上面，会压住目录
        // 与内容底部几行（打开内容时相互遮挡的一部分）。
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !compareBasket.refs.isEmpty && !showCompare {
                CompareBasketBar { showCompare = true }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(AppTheme.pageBackground)
            }
        }
        .fullScreenCover(isPresented: $showCompare) {
            CompareView()
        }
        .onChange(of: compareBasket.fullNoticeCount) { _ in
            showCompareFullAlert = true
        }
        .onChange(of: compareBasket.openRequestCount) { _ in
            showCompare = true
        }
        .alert("最多对比 \(CompareBasketStore.maxCount) 张", isPresented: $showCompareFullAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text("对比篮最多放 \(CompareBasketStore.maxCount) 张卡，先移出一张再添加。")
        }
        // autoFreq / 真题标识点按跳转题目页（sheet，关掉回原位置）
        .quizJumpSheet()
        .background(AppTheme.pageBackground.ignoresSafeArea())
        // 外观按「显示与布局」里的设置来（跟随系统 / 浅色 / 深色）
        .preferredColorScheme(display.colorScheme)
        // 界面字号全 App 统一：根部按档位设 dynamicTypeSize，让没走
        // appFont 的系统文字（导航/Tab/Picker/分节头/系统控件）同档跟随。
        // appFont 是固定磅值、不响应 dynamicTypeSize，不会双重放大
        // （映射与理由见 DisplaySettings.dynamicTypeSize）。
        .dynamicTypeSize(display.dynamicTypeSize)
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
        .environmentObject(CardOverridesStore())
        .environmentObject(CompareBasketStore())
}
