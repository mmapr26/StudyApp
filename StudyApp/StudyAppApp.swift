import SwiftUI

/// 背诵助手 v2.1：教基 + 学科体育（全原生 SwiftUI）+ 我的。
/// 零第三方依赖；最低 iOS 16.0；iPhone + iPad 通用（universal target）。
/// 内容走 content.json：内置快照 + 远端拉取更新，不用重装 App；
/// 改代码才需要下新安装包（SideStore / Sideloadly 安装）。
@main
struct StudyAppApp: App {
    @StateObject private var contentStore = ContentStore()
    @StateObject private var progressStore = ProgressStore()
    @StateObject private var avatarStore = AvatarStore()
    @StateObject private var updateChecker = UpdateChecker()
    @StateObject private var displaySettings = DisplaySettings()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(contentStore)
                .environmentObject(progressStore)
                .environmentObject(avatarStore)
                .environmentObject(updateChecker)
                .environmentObject(displaySettings)
                .task {
                    // 启动时自动检查一次新版安装包（有新版且本版本没弹过，才弹轻提示）
                    await updateChecker.checkOnLaunch()
                    // 启动时静默查一次内容更新（有新版只在「我的」页提示，不打扰）
                    await contentStore.checkForUpdate()
                    // 自测默认按「显示与布局」里的设置来（只在启动时应用一次，之后随手改）
                    progressStore.selfTest = (displaySettings.selfTestDefault == .shown)
                }
        }
    }
}
