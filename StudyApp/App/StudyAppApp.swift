import SwiftUI

/// 背诵助手 v2.3.0：教基 + 学科体育（全原生 SwiftUI）+ 我的。
/// 零第三方依赖；最低 iOS 16.0；iPhone + iPad 通用（universal target）。
/// 内容走 content.json：内置快照 + 远端拉取更新，不用重装 App；
/// 改代码才需要下新安装包（SideStore / Sideloadly 安装）。
/// v2.3.0：自测删除；详情页加文字编辑 + iPad Pencil 标注（本机覆盖层，不同步网页）。
@main
struct StudyAppApp: App {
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
                    // 启动时自动检查一次新版安装包（有新版且本版本没弹过，才弹轻提示）
                    await updateChecker.checkOnLaunch()
                    // 启动时静默查一次内容更新（有新版只在「我的」页提示，不打扰）
                    await contentStore.checkForUpdate()
                }
        }
    }
}
