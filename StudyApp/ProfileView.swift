import SwiftUI

/// 「我的」页（原生）：头像、昵称、学习进度、账号、工具链接、检查更新。
/// 配色按用户参考图：白卡片 + 蓝色主色，底色浅灰蓝。
/// iPad：内容居中，最大宽 680pt，字号间距稍大； iPhone：单列满宽。
struct ProfileView: View {
    @EnvironmentObject var webStore: WebViewStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var avatarStore: AvatarStore
    @EnvironmentObject var updateChecker: UpdateChecker
    @Binding var selectedTab: Int

    @AppStorage("nickname") private var nickname = ""
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showPicker = false
    @State private var webSheet: WebSheet?

    private var isPad: Bool { sizeClass == .regular }
    private var contentMaxWidth: CGFloat { isPad ? 680 : .infinity }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                profileCard
                progressCard
                toolsCard
                versionCard
            }
            .frame(maxWidth: contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, isPad ? 32 : 16)
            .padding(.vertical, 16)
        }
        .background(AppTheme.pageBackground)
        .onAppear {
            progressStore.refreshAll(from: webStore)
        }
        .sheet(isPresented: $showPicker) {
            PhotoPicker { image in
                avatarStore.save(image)
            }
        }
        .sheet(item: $webSheet) { sheet in
            NavigationView {
                SimpleWebView(url: sheet.url)
                    .navigationTitle(sheet.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("完成") { webSheet = nil }
                        }
                    }
            }
        }
    }

    // MARK: - 账号卡片：头像 + 昵称 + 账号

    private var profileCard: some View {
        VStack(spacing: 14) {
            Button(action: { showPicker = true }) {
                ZStack(alignment: .bottomTrailing) {
                    avatarImage
                        .frame(width: 88, height: 88)
                        .clipShape(Circle())
                    Image(systemName: "camera.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 28, height: 28)
                        .background(AppTheme.blue)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.white, lineWidth: 2))
                }
            }
            .accessibilityLabel("更换头像")

            TextField("给自己起个昵称", text: $nickname)
                .font(.system(size: isPad ? 22 : 19, weight: .bold))
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)

            HStack(spacing: 4) {
                Image(systemName: "envelope.fill")
                    .font(.system(size: 12))
                Text("mmmapr26@gmail.com")
                    .font(.system(size: 14))
            }
            .foregroundColor(AppTheme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .studyCard()
    }

    private var avatarImage: some View {
        Group {
            if let image = avatarStore.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    AppTheme.blue
                    Image(systemName: "person.fill")
                        .font(.system(size: 40))
                        .foregroundColor(.white)
                }
            }
        }
    }

    // MARK: - 学习进度：从两个网页实时读

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("学习进度")
                    .font(.system(size: isPad ? 19 : 17, weight: .bold))
                Spacer()
                Button(action: { progressStore.refreshAll(from: webStore) }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                }
                .accessibilityLabel("刷新进度")
            }

            progressRow(
                title: "教基背诵清单",
                subtitle: "教育学 · 心理学 · 教育心理学 · 小四门",
                checked: progressStore.beisongChecked,
                total: ProgressStore.beisongTotal,
                tab: 0
            )
            Divider().background(AppTheme.divider)
            progressRow(
                title: "学科体育",
                subtitle: "21 科 · 116 子章节",
                checked: progressStore.tiyuChecked,
                total: ProgressStore.tiyuTotal,
                tab: 1
            )

            Text("点一行跳到对应页面继续背；勾选存在网页本地，进度和网页上是同一份。")
                .font(.system(size: 12))
                .foregroundColor(AppTheme.secondaryText)
        }
        .padding(16)
        .studyCard()
    }

    private func progressRow(title: String, subtitle: String, checked: Int?, total: Int, tab: Int) -> some View {
        Button(action: { selectedTab = tab }) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: isPad ? 18 : 16, weight: .semibold))
                            .foregroundColor(.primary)
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.secondaryText)
                    }
                    Spacer()
                    if let checked {
                        Text("已勾 \(checked) / \(total)")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(AppTheme.blue)
                    } else {
                        Text("读取中…")
                            .font(.system(size: 14))
                            .foregroundColor(AppTheme.secondaryText)
                    }
                }
                ProgressView(value: Double(checked ?? 0), total: Double(total))
                    .tint(AppTheme.blue)
                if let checked {
                    Text("已完成 \(percent(checked, total))")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.secondaryText)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func percent(_ checked: Int, _ total: Int) -> String {
        guard total > 0 else { return "0%" }
        return "\(Int(round(Double(checked) / Double(total) * 100)))%"
    }

    // MARK: - 工具链接（原来大首页上的入口）

    private var toolsCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("工具")
                .font(.system(size: isPad ? 19 : 17, weight: .bold))
                .padding(.bottom, 8)
            toolRow(
                icon: "figure.strengthtraining.traditional",
                title: "三维肌肉图",
                subtitle: "骨骼 + 肌肉 + 皮肤三层解剖模型",
                url: URL(string: "https://mmapr26.loc.cc/muscle-3d.html")!
            )
            Divider().background(AppTheme.divider)
            toolRow(
                icon: "person.fill.viewfinder",
                title: "人体图谱",
                subtitle: "2,234 个部件 · 15 个系统",
                url: URL(string: "https://mmapr26.loc.cc/atlas/")!
            )
        }
        .padding(16)
        .studyCard()
    }

    private func toolRow(icon: String, title: String, subtitle: String, url: URL) -> some View {
        Button(action: { webSheet = WebSheet(title: title, url: url) }) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                    .foregroundColor(AppTheme.blue)
                    .frame(width: 40, height: 40)
                    .background(AppTheme.blue.opacity(0.1))
                    .cornerRadius(10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: isPad ? 17 : 16, weight: .semibold))
                        .foregroundColor(.primary)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppTheme.secondaryText)
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 版本与更新

    private var versionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("版本")
                .font(.system(size: isPad ? 19 : 17, weight: .bold))
            HStack {
                Text("当前版本")
                Spacer()
                Text("v\(updateChecker.currentVersion)（build \(updateChecker.currentBuild)）")
                    .foregroundColor(AppTheme.secondaryText)
            }
            .font(.system(size: 15))
            Button("检查更新") {
                Task { await updateChecker.check(showUpToDateToast: true) }
            }
            .disabled(updateChecker.state == .checking)
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(AppTheme.blue)

            if case .updateAvailable(let version, let notes, let ipaURL) = updateChecker.state {
                VStack(alignment: .leading, spacing: 8) {
                    Text("发现新版 v\(version)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(AppTheme.blue)
                    Text(notes)
                        .font(.system(size: 13))
                        .foregroundColor(AppTheme.secondaryText)
                    Button("下载安装包") { updateChecker.openDownload(ipaURL) }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AppTheme.blue)
                        .cornerRadius(10)
                }
            } else if updateChecker.state == .upToDate {
                Text("已经是最新版")
                    .font(.system(size: 14))
                    .foregroundColor(AppTheme.secondaryText)
            } else if case .failed(let message) = updateChecker.state {
                Text(message)
                    .font(.system(size: 14))
                    .foregroundColor(AppTheme.secondaryText)
            }

            Text("有新版时点「下载」，Safari 下好安装包后，在「文件」里分享到 SideStore 安装，不用连电脑。7 天有效期到了，在 SideStore 里点一下「刷新」就行，也不用连电脑。App 启动时也会自动查一次，有新版弹个小提示，不会每次都打扰你。")
                .font(.system(size: 12))
                .foregroundColor(AppTheme.secondaryText)
        }
        .padding(16)
        .studyCard()
    }

    private struct WebSheet: Identifiable {
        let id = UUID()
        let title: String
        let url: URL
    }
}
