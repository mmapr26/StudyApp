import SwiftUI

/// 背诵助手 v2.3.0：教基 + 学科体育（全原生 SwiftUI）+ 我的。
/// 零第三方依赖；最低 iOS 16.0；iPhone + iPad 通用（universal target）。
/// 内容走 content.json：内置快照 + 远端拉取更新，不用重装 App；
/// 改代码才需要下新安装包（SideStore / Sideloadly 安装）。
/// v2.3.0：自测删除；详情页加文字编辑 + iPad Pencil 标注（本机覆盖层，不同步网页）。
@main
struct StudyAppApp: App {
    init() {
        // UI 测试隔离：目录展开态是 @AppStorage，参数域钉同键会覆盖 App 内写入
        // 导致展开子行永不渲染；改为启动时清持久化值，之后正常读写。
        if ProcessInfo.processInfo.arguments.contains("-uitest-directory-reset") {
            for key in ["beisong.expandedChapters", "tiyu.expandedSubjects",
                        "beisong.sidebarCollapsed", "tiyu.sidebarCollapsed"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }
    @StateObject private var contentStore = ContentStore()
    @StateObject private var progressStore = ProgressStore()
    @StateObject private var avatarStore = AvatarStore()
    @StateObject private var updateChecker = UpdateChecker()
    @StateObject private var displaySettings = DisplaySettings()
    @StateObject private var overridesStore = CardOverridesStore()
    @StateObject private var compareBasket = CompareBasketStore()
    @StateObject private var savedCompares = SavedCompareStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(contentStore)
                .environmentObject(progressStore)
                .environmentObject(avatarStore)
                .environmentObject(updateChecker)
                .environmentObject(displaySettings)
                .environmentObject(overridesStore)
                .environmentObject(compareBasket)
                .environmentObject(savedCompares)
                .task {
                    // UI 测试禁用更新检查：弹窗时序不可控且每条用例白等
                    if !ProcessInfo.processInfo.arguments.contains("-uitest-disable-update-check") {
                        await updateChecker.checkOnLaunch()
                    }
                    // 启动时静默查一次内容更新（有新版只在「我的」页提示，不打扰）。
                    // UI 测试跳过：每次启动全量拉 content.json（5.3MB）比 revision，
                    // 网络时序与远端内容都不该影响用例确定性。
                    if !UITestMode.isActive {
                        await contentStore.checkForUpdate()
                    }
                }
        }
    }
}
