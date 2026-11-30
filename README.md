# 背诵助手 StudyApp

教基背诵清单 + 学科体育复习，做进一个原生 iOS App 里。
SwiftUI + WKWebView，零第三方依赖；最低 iOS 16.0； iPhone + iPad 通用。

- **教基**：WKWebView 加载 https://mmapr26.loc.cc/beisong.html（628 条）
- **学科体育**：WKWebView 加载 https://mmapr26.loc.cc/tiyu-fuxi.html（1830 张）
- **我的**：原生页——头像（相册选，存沙盒）、昵称、学习进度（从网页实时读）、账号、三维肌肉图/人体图谱入口、检查更新

## 内容同步（全自动）

App 直接加载线上页面。网页改完，打开 App 就是新内容，不用重新装、不用用户动手。
保证新鲜的手段：首次加载和每次刷新都忽略本地缓存（`reloadIgnoringLocalCacheData`），
外加下拉刷新和右下角悬浮刷新按钮。勾选进度存在网页本地（教基 `beisong-v1`、
体育 `tiyu-fuxi-v1`），App 和浏览器是同一份。

## App 更新（半自动）

- 启动时自动检查一次新版，有新版弹个轻提示（每个版本只弹一次），点一下下载 .ipa → 分享到 SideStore 安装。
- 「我的」页随时可以手动点「检查更新」。
- 7 天证书有效期到了，在 SideStore 里点一下「刷新」续期，不用连电脑。

## 发布流程（全自动）

推 `main` → GitHub Actions 云端编译（免签名 .ipa）→ 自动把 `.ipa` + `version.json`
推到公开仓库 `mmapr26.github.io` 的 `study-app/` 目录。不用手动拿包、不用手动上传。

需要仓库 Secret：`GH_PAGES_TOKEN`（有 repo 写权限的 PAT）。

## 发新版

1. 改 `StudyApp.xcodeproj/project.pbxproj` 里的 `MARKETING_VERSION`（和 `CURRENT_PROJECT_VERSION` 一起改），否则 App 端比对版本号看不到新版。
2. 提交并推 `main`，等 Actions 跑完（约几分钟）。
3. 核对 https://mmapr26.github.io/study-app/version.json 里的版本号和 .ipa 链接。

## iPhone / iPad

- iPhone：单列；iPad：我的页内容居中、最大宽 680pt、字号间距稍大。
- 两个网页用自己的响应式 CSS：iPad 横屏时显示桌面固定左栏布局，这是对的、不用改。
- 同步规则（用户立规）：以后改网页的同时，按软件兼容性同步到软件上，必须兼容 iPad 尺寸，相当于手机和平板两个版本。

## 文件

| 文件 | 说明 |
| --- | --- |
| `StudyApp/StudyAppApp.swift` | App 入口、三个共享 Store 的组装 |
| `StudyApp/ContentView.swift` | 底部 3 个 tab |
| `StudyApp/WebViewStore.swift` | 两个常驻 WKWebView、缓存策略、站外链接走 Safari |
| `StudyApp/ProgressStore.swift` | 学习进度：读顶栏「已勾 x / 总数」，兜底数 localStorage |
| `StudyApp/WebViewContainer.swift` | WebView 包装、下拉刷新、悬浮刷新按钮、站内小网页 |
| `StudyApp/ProfileView.swift` | 我的页 |
| `StudyApp/AvatarStore.swift` / `PhotoPicker.swift` | 头像存取、相册选图 |
| `StudyApp/UpdateChecker.swift` | 检查更新（手动 + 启动自动一次） |
| `StudyApp/Theme.swift` | 白底蓝字配色 |
| `.github/workflows/build.yml` | 云端编译 + 自动发布到 github.io |
| `version.json` | 版本文件模板（发布时由工作流重写） |
| `USER_GUIDE.md` | 给用户的操作说明（装机、更新、同步） |

## 局限（先说死）

- 本机没有 Mac/Xcode，工程没有在本地编译过；云端编译结果才是能不能编过的证明。
  编译失败时按 Actions 日志改。
- App 自己不能替换自己：更新安装那一步必须由 SideStore（或 TestFlight）做。
- 免费 Apple ID 签名 7 天过期，续期在 SideStore 里点刷新。
