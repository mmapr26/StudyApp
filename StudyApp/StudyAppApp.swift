import SwiftUI

/// 背诵助手 v1.0：教基 + 学科体育（WKWebView 包线上页面）+ 我的（原生）。
/// 零第三方依赖；最低 iOS 16.0；iPhone + iPad 通用。
@main
struct StudyAppApp: App {
    @StateObject private var progressStore: ProgressStore
    @StateObject private var webStore: WebViewStore
    @StateObject private var avatarStore = AvatarStore()
    @StateObject private var updateChecker = UpdateChecker()

    init() {
        let ps = ProgressStore()
        _progressStore = StateObject(wrappedValue: ps)
        _webStore = StateObject(wrappedValue: WebViewStore(progressStore: ps))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(progressStore)
                .environmentObject(webStore)
                .environmentObject(avatarStore)
                .environmentObject(updateChecker)
                .preferredColorScheme(.light)
                .task {
                    // 启动时自动检查一次新版（有新版且本版本没弹过，才弹轻提示）
                    await updateChecker.checkOnLaunch()
                }
        }
    }
}
