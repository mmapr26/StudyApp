import Foundation
import UIKit

/// 背诵助手更新检查：和 LUTix v12 同一套路。
///
/// 原理：拉 https://mmapr26.github.io/study-app/version.json，比对 MARKETING_VERSION。
/// 有新版就给下载链接，点「下载」用 Safari 下好 .ipa，在「文件」里分享到 SideStore 安装，
/// 全程手机上完成，不用连电脑。App 自己不能替换自己，安装那一步必须由 SideStore 做，
/// 所以这个检查器只是「发现新版 + 一键拿到安装包」，不是自动升级。
///
/// 半自动：除了「我的」页的手动检查按钮，App 启动时自动检查一次；
/// 有新版就弹一个轻提示（每个版本只弹一次，点了「稍后」就不再打扰，等下个版本再说）。
@MainActor
final class UpdateChecker: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case updateAvailable(version: String, notes: String, ipaURL: URL)
        case failed(String)
    }

    /// 启动自动检查时弹的轻提示（一个版本只弹一次）
    struct LaunchPrompt: Identifiable {
        let id = UUID()
        let version: String
        let notes: String
        let ipaURL: URL
    }

    @Published private(set) var state: State = .idle
    @Published var launchPrompt: LaunchPrompt?

    /// 公开托管在 mmapr26.github.io（公开仓库，和 Firebase 备考站不抢部署）
    static let versionURL = URL(string: "https://mmapr26.github.io/study-app/version.json")!
    private static let promptedVersionKey = "studyapp.promptedUpdateVersion"

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    var currentBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    var hasUpdate: Bool {
        if case .updateAvailable = state { return true }
        return false
    }

    /// 手动检查（我的页按钮）
    func check(showUpToDateToast: Bool = false) async {
        state = .checking
        do {
            let (data, response) = try await URLSession.shared.data(from: Self.versionURL)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            let manifest = try JSONDecoder().decode(Manifest.self, from: data)
            if Self.isNewer(manifest.version, than: currentVersion),
               let ipaURL = URL(string: manifest.ipa_url) {
                state = .updateAvailable(version: manifest.version, notes: manifest.notes, ipaURL: ipaURL)
            } else {
                state = showUpToDateToast ? .upToDate : .idle
            }
        } catch {
            state = .failed("检查更新失败，请连上网再试")
        }
    }

    /// 启动时自动检查一次：有新版且这个版本还没弹过提示，才弹一次轻提示。
    func checkOnLaunch() async {
        await check()
        if case .updateAvailable(let version, let notes, let ipaURL) = state {
            let prompted = UserDefaults.standard.string(forKey: Self.promptedVersionKey)
            if prompted != version {
                // 先记下已弹过：不管点「下载」还是「稍后」，这个版本不再重复打扰
                UserDefaults.standard.set(version, forKey: Self.promptedVersionKey)
                launchPrompt = LaunchPrompt(version: version, notes: notes, ipaURL: ipaURL)
            }
        }
    }

    /// 打开 .ipa 下载链接（Safari 下载到「文件」，再分享到 SideStore 安装）
    func openDownload(_ url: URL) {
        UIApplication.shared.open(url)
    }

    /// 纯函数版本比较（单测层钉死，见 StudyAppTests/UpdateCheckerTests.swift）：
    /// 按 "." 分段比整数，缺段按 0；全等返回 false。nonisolated 供单测直调。
    nonisolated static func isNewer(_ remote: String, than local: String) -> Bool {
        let r = remote.split(separator: ".").compactMap { Int($0) }
        let l = local.split(separator: ".").compactMap { Int($0) }
        for i in 0..<max(r.count, l.count) {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    private struct Manifest: Decodable {
        let version: String
        let notes: String
        let ipa_url: String
    }
}
