import SwiftUI

/// 底部 3 个按钮：教基 / 学科体育 / 我的。
/// v2.7.1：不再用 TabView——iPadOS 26 的 TabView 把标签做成顶部悬浮胶囊，
/// 和分栏侧栏在竖屏/窗口模式下互相遮挡（用户报的显示 bug）；改自绘底栏，
/// 三个按钮固定在屏幕底部。三个页面保活切换，各自的导航状态不丢。
struct ContentView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var updateChecker: UpdateChecker
    @EnvironmentObject var display: DisplaySettings
    @State private var tab = 0
    /// 懒加载：标签第一次被选中才建页面，之后保活（冷启动只建教基，
    /// 和系统 TabView 的行为一致；三页同时建会拖慢首屏、还互相干扰手势）。
    @State private var visitedTabs: Set<Int> = [0]

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if visitedTabs.contains(0) {
                    BeisongView()
                        .tabLayer(active: tab == 0)
                }
                if visitedTabs.contains(1) {
                    TiyuView()
                        .tabLayer(active: tab == 1)
                }
                if visitedTabs.contains(2) {
                    ProfileView(selectedTab: $tab)
                        .tabLayer(active: tab == 2)
                }
            }
            .onChange(of: tab) { newValue in
                visitedTabs.insert(newValue)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            bottomBar
        }
        .background(AppTheme.pageBackground.ignoresSafeArea())
        .tint(AppTheme.blue)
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

    // MARK: 自绘底栏

    private var bottomBar: some View {
        HStack(spacing: 0) {
            tabButton(0, "教基", "book.closed.fill")
            tabButton(1, "学科体育", "sportscourt.fill")
            tabButton(2, "我的", "person.crop.circle.fill", badge: updateChecker.hasUpdate)
        }
        .padding(.top, 6)
        .padding(.bottom, 2)
        .background {
            Rectangle()
                .fill(AppTheme.cardBackground)
                .ignoresSafeArea(edges: .bottom)
                .shadow(color: .black.opacity(0.10), radius: 8, y: -2)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(AppTheme.divider)
                .frame(height: 0.5)
        }
    }

    private func tabButton(_ index: Int, _ title: String, _ icon: String, badge: Bool = false) -> some View {
        Button {
            tab = index
        } label: {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .font(.system(size: 22))
                    if badge {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 9, height: 9)
                            .offset(x: 7, y: -2)
                    }
                }
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundColor(tab == index ? AppTheme.blue : AppTheme.secondaryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

private extension View {
    /// 非当前标签：隐藏且不接收触摸（页面保活，导航状态不丢）。
    @ViewBuilder func tabLayer(active: Bool) -> some View {
        self
            .opacity(active ? 1 : 0)
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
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
