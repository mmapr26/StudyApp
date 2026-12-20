import SwiftUI
import UIKit

/// 「我的」页（原生）：头像、昵称、学习进度（本机勾选）、内容更新、工具链接、检查更新。
/// 配色按用户参考图：白卡片 + 蓝色主色，底色浅灰蓝；深色模式自动变深灰。
/// iPad：内容居中，最大宽 680pt，字号间距稍大； iPhone：单列满宽。
struct ProfileView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var avatarStore: AvatarStore
    @EnvironmentObject var updateChecker: UpdateChecker
    @EnvironmentObject var display: DisplaySettings
    @EnvironmentObject var overrides: CardOverridesStore
    @Binding var selectedTab: Int

    @AppStorage("nickname") private var nickname = ""
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// 同一视图只能挂一个 .sheet（两个 isPresented 会互相遮挡）；用枚举二选一。
    private enum ActiveSheet: Identifiable {
        case picker
        case login
        var id: Self { self }
    }
    @State private var activeSheet: ActiveSheet?
    @State private var showClearAllAlert = false
    @State private var showLogShare = false
    /// 直接观察 auth + cloudSync（登录/同步状态变化后账号卡要立即刷新；
    /// 只读 contentStore.cloudSync 不会触发视图更新）。
    @ObservedObject private var auth = FirebaseAuthStore.shared
    @ObservedObject private var cloudSync = CloudSyncStore.shared
    @ObservedObject private var autoFreq = AutoFreqStore.shared

    private var isPad: Bool { sizeClass == .regular }
    private var contentMaxWidth: CGFloat { isPad ? 680 : .infinity }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                profileCard
                cloudAccountCard
                progressCard
                displaySettingsCard
                contentUpdateCard
                editAnnotationCard
                toolsCard
                versionCard
                diagnosticsCard
            }
            .frame(maxWidth: contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, isPad ? 32 : 16)
            .padding(.vertical, 16)
        }
        .background(AppTheme.pageBackground)
        .onAppear {
            // 内容更新后，已删卡的勾选记录要清掉，否则“已勾”计数虚增
            progressStore.prune(knownIds: allCardIds)
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .picker:
                PhotoPicker { image in
                    avatarStore.save(image)
                }
            case .login:
                LoginView(auth: contentStore.cloudSync.auth)
            }
        }
    }

    // MARK: - 账号与云端同步（Route 2：登录后才能写云端）

    private var cloudAccountCard: some View {
        let sync = cloudSync
        return VStack(alignment: .leading, spacing: 12) {
            Text("账号与云端同步")
                .appFont(isPad ? 19 : 17, .bold)
            if auth.isSignedIn {
                HStack {
                    Text("已登录")
                    Spacer()
                    Text(auth.email ?? "")
                        .foregroundColor(AppTheme.secondaryText)
                }
                .appFont(15)
                if let last = sync.lastSyncAt {
                    HStack {
                        Text("上次同步")
                        Spacer()
                        Text(last, style: .relative)
                            .foregroundColor(AppTheme.secondaryText)
                    }
                    .appFont(13, .medium)
                }
                HStack(spacing: 16) {
                    Button("立即同步") {
                        Task { await contentStore.refreshCloud() }
                    }
                    .disabled(sync.isSyncing)
                    .appFont(15, .semibold)
                    .foregroundColor(AppTheme.blue)
                    Button("退出登录") {
                        auth.signOut()
                    }
                    .appFont(15, .semibold)
                    .foregroundColor(.red)
                }
                if let err = sync.syncError {
                    Text(err)
                        .appFont(13, .medium)
                        .foregroundColor(AppTheme.secondaryText)
                }
            } else {
                Text("未登录。登录后才能添加卡片、拖动排序并同步到网页。")
                    .appFont(14, .medium)
                    .foregroundColor(AppTheme.secondaryText)
                // 标题里不能带邮箱：iOS 会把邮箱识别成 mailto 链接、点一下打开邮件 App。
                Button("登录") {
                    activeSheet = .login
                }
                .appFont(15, .semibold)
                .foregroundColor(AppTheme.blue)
            }
            Text("新卡和拖动后的顺序会写进共享内容库，网页上立即能看到，另一台设备同步后也有。")
                .appFont(12, .medium)
                .foregroundColor(AppTheme.secondaryText)
        }
        .padding(16)
        .studyCard()
    }

    // MARK: - 账号卡片：头像 + 昵称 + 账号

    private var profileCard: some View {
        VStack(spacing: 14) {
            Button(action: { activeSheet = .picker }) {
                ZStack(alignment: .bottomTrailing) {
                    avatarImage
                        .frame(width: 88, height: 88)
                        .clipShape(Circle())
                    Image(systemName: "camera.fill")
                        .appFont(13, .bold)
                        .foregroundColor(.white)
                        .frame(width: 28, height: 28)
                        .background(AppTheme.blue)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.white, lineWidth: 2))
                }
            }
            .accessibilityLabel("更换头像")

            TextField("给自己起个昵称", text: $nickname)
                .appFont(isPad ? 22 : 19, .bold)
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)

            HStack(spacing: 4) {
                Image(systemName: "envelope.fill")
                    .appFont(12)
                Text("mmmapr26@gmail.com")
                    .appFont(14, .medium)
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
                        .appFont(40)
                        .foregroundColor(.white)
                }
            }
        }
    }

    // MARK: - 学习进度：本机勾选

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("学习进度")
                .appFont(isPad ? 19 : 17, .bold)

            progressRow(
                title: "教基背诵清单",
                subtitle: "教育学 · 心理学 · 教育心理学 · 小四门",
                checked: progressStore.beisongChecked,
                total: contentStore.beisongTotal,
                tab: 0
            )
            Divider().background(AppTheme.divider)
            progressRow(
                title: "学科体育",
                subtitle: "21 科 · 116 子章节",
                checked: progressStore.tiyuChecked,
                total: contentStore.tiyuTotal,
                tab: 1
            )

            Text("点一行跳到对应页面继续背；勾选存在 App 本机，和网页 localStorage 不是同一份。")
                .appFont(12, .medium)
                .foregroundColor(AppTheme.secondaryText)
        }
        .padding(16)
        .studyCard()
    }

    private func progressRow(title: String, subtitle: String, checked: Int, total: Int, tab: Int) -> some View {
        Button(action: { selectedTab = tab }) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .appFont(isPad ? 18 : 16, .semibold)
                            .foregroundColor(.primary)
                        Text(subtitle)
                            .appFont(12, .medium)
                            .foregroundColor(AppTheme.secondaryText)
                    }
                    Spacer()
                    Text("已勾 \(checked) / \(total)")
                        .appFont(15, .semibold)
                        .foregroundColor(AppTheme.blue)
                }
                ProgressView(value: Double(checked), total: Double(total))
                    .tint(AppTheme.blue)
                Text("已完成 \(percent(checked, total))")
                    .appFont(12, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            }
        }
        .buttonStyle(.plain)
    }

    private func percent(_ checked: Int, _ total: Int) -> String {
        guard total > 0 else { return "0%" }
        return "\(Int(round(Double(checked) / Double(total) * 100)))%"
    }

    // MARK: - 显示与布局（v2.1.0 新增；本机保存，改完即时生效）

    /// autoFreq 状态说明：频次是本机题库 primary 映射题次，不是真题考频。
    private var autoFreqStatusText: String {
        if autoFreq.hasMappings {
            return "按本机题库映射题次统计：高频章取前 \(AutoFreqConfig.chapterTopN) 章，"
                + "知识点主考点题次 ≥ \(AutoFreqConfig.knowledgeMinFrequency) 挂橙色「高频」徽标，"
                + "作为关联考点的知识点挂蓝色虚线「关联」徽标（不计考频）；"
                + "当前高频知识点 \(autoFreq.index.highFreqKnowledge.count) 个、"
                + "高频章 \(autoFreq.index.highFreqChapters.count) 章、"
                + "关联标记知识点 \(autoFreq.index.secondaryFrequency.count) 个。"
                + "点徽标可跳到映射题目，题目详情可点主/次考点跳回卡片。"
                + "人工星级不受影响，关掉开关只藏标识层徽标与考点区。"
        }
        return "当前题库没有知识点映射数据，暂不显示。导入含 mappings 的题库 JSON、"
            + "同步私有题库（需带映射分片）或使用私人包内置题库后自动统计；"
            + "人工星级不受影响。"
    }

    private var displaySettingsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("显示与布局")
                .appFont(isPad ? 19 : 17, .bold)

            // 界面字号：全 App 统一一套 5 档，与颜色一起走「Aa」面板
            //（各页工具栏的按钮是同一个组件、同一份 DisplaySettings 设置，
            // 不留两套入口互相打架；颜色只管目录/卡片主色）
            HStack {
                Text("界面字号").appFont(15)
                Spacer()
                Text("\(display.fontSize.label) · \(display.textColorPreset.label)")
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.secondaryText)
                FontSettingsButton()
            }

            Divider().background(AppTheme.divider)

            VStack(alignment: .leading, spacing: 6) {
                Text("卡片密度").appFont(15)
                Picker("卡片密度", selection: $display.densityRaw) {
                    ForEach(DisplaySettings.Density.allCases, id: \.self) { opt in
                        Text(opt.label).tag(opt.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            }

            Divider().background(AppTheme.divider)

            // iPad 布局只在 iPad 上显示；iPhone 永远单列列表
            if isPad {
                VStack(alignment: .leading, spacing: 6) {
                    Text("iPad 布局").appFont(15)
                    Picker("iPad 布局", selection: $display.padLayoutRaw) {
                        ForEach(DisplaySettings.PadLayout.allCases, id: \.self) { opt in
                            Text(opt.label).tag(opt.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Divider().background(AppTheme.divider)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("人物视图切换").appFont(15)
                Picker("人物视图切换", selection: $display.switchModeRaw) {
                    ForEach(DisplaySettings.SwitchMode.allCases, id: \.self) { opt in
                        Text(opt.label).tag(opt.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            }

            Divider().background(AppTheme.divider)

            VStack(alignment: .leading, spacing: 6) {
                Text("外观").appFont(15)
                Picker("外观", selection: $display.appearanceRaw) {
                    ForEach(DisplaySettings.Appearance.allCases, id: \.self) { opt in
                        Text(opt.label).tag(opt.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            }

            Divider().background(AppTheme.divider)

            // autoFreq 自动高频标识层：与人工星级分层，关掉只藏标识层徽标与考点区，
            // 人工 ★★★/★★/★ 完整保留、不重排。
            VStack(alignment: .leading, spacing: 6) {
                Toggle("自动高频标识", isOn: $autoFreq.enabled)
                    .appFont(15)
                    .accessibilityIdentifier("autofreq.toggle")
                Text(autoFreqStatusText)
                    .appFont(12, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            }

            Button("恢复默认设置") {
                display.restoreDefaults()
            }
            .appFont(15, .semibold)
            .foregroundColor(AppTheme.blue)

            Text("设置存在本机，改完立即生效；iPhone 与 iPad 各自独立保存。")
                .appFont(12, .medium)
                .foregroundColor(AppTheme.secondaryText)
        }
        .padding(16)
        .studyCard()
    }

    // MARK: - 内容更新（content.json，点一下就更新，不用重装 App）

    private var contentUpdateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("内容更新")
                .appFont(isPad ? 19 : 17, .bold)
            HStack {
                Text("当前内容版本")
                Spacer()
                Text("revision \(contentStore.revision)")
                    .foregroundColor(AppTheme.secondaryText)
            }
            .appFont(15)
            if !contentStore.updatedAt.isEmpty {
                HStack {
                    Text("更新时间")
                    Spacer()
                    Text(contentStore.updatedAt)
                        .foregroundColor(AppTheme.secondaryText)
                }
                .appFont(13, .medium)
            }
            Button("检查内容更新") {
                Task { await contentStore.checkForUpdate() }
            }
            .disabled(contentStore.updateState == .checking)
            .appFont(15, .semibold)
            .foregroundColor(AppTheme.blue)

            switch contentStore.updateState {
            case .upToDate:
                Text("内容已经是最新版")
                    .appFont(14, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            case .available(let rev):
                VStack(alignment: .leading, spacing: 8) {
                    Text("发现新内容 revision \(rev)")
                        .appFont(15, .semibold)
                        .foregroundColor(AppTheme.blue)
                    Button("下载内容更新") {
                        Task { await contentStore.applyUpdate() }
                    }
                    .appFont(15, .semibold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(AppTheme.blue)
                    .cornerRadius(10)
                }
            case .applied(let rev):
                Text("内容已更新到 revision \(rev)")
                    .appFont(14, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            case .failed(let message):
                Text(message)
                    .appFont(14, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            case .checking:
                Text("正在检查…")
                    .appFont(14, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            case .idle:
                EmptyView()
            }

            if FileManager.default.fileExists(atPath: contentStore.prevURL.path) {
                Button("回滚到上一版内容") {
                    contentStore.rollback()
                }
                .appFont(14, .medium)
                .foregroundColor(AppTheme.secondaryText)
            }

            Text("内容只换 JSON，不用重装 App；改代码、改功能才需要下新安装包。")
                .appFont(12, .medium)
                .foregroundColor(AppTheme.secondaryText)
        }
        .padding(16)
        .studyCard()
    }

    // MARK: - v2.3.0 编辑与标注（本机覆盖层管理）

    /// 全部卡片 id（教基 + 体育）：用来判断覆盖/墨迹是不是孤儿（内容更新后 id 消失的卡）
    private var allCardIds: Set<String> {
        var ids = Set<String>()
        if let content = contentStore.content {
            for chapter in content.beisong.chapters {
                for card in chapter.cards { ids.insert(card.id) }
            }
            for card in content.tiyu.cards { ids.insert(card.id) }
        }
        return ids
    }

    private var editAnnotationCard: some View {
        let orphans = overrides.orphanIds(knownIds: allCardIds)
        return VStack(alignment: .leading, spacing: 12) {
            Text("编辑与标注")
                .appFont(isPad ? 19 : 17, .bold)
            HStack {
                Text("已编辑卡片")
                Spacer()
                Text("\(overrides.editedCardIds.count) 张")
                    .foregroundColor(AppTheme.secondaryText)
            }
            .appFont(15)
            HStack {
                Text("已标注卡片")
                Spacer()
                Text("\(overrides.annotatedIds.count) 张")
                    .foregroundColor(AppTheme.secondaryText)
            }
            .appFont(15)
            if !orphans.isEmpty {
                Button("清理孤儿数据（\(orphans.count) 张）") {
                    overrides.clearOrphans(knownIds: allCardIds)
                }
                .appFont(15, .semibold)
                .foregroundColor(.orange)
            }
            Button("清除全部编辑与标注") {
                showClearAllAlert = true
            }
            .appFont(15, .semibold)
            .foregroundColor(.red)
            .alert("清除全部？", isPresented: $showClearAllAlert) {
                Button("清除", role: .destructive) { overrides.clearAll() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("会删除本机全部文字覆盖与 Pencil 墨迹，不可恢复。")
            }
            Text("编辑与标注只存本机，不会同步到网页；换手机或删 App 会丢。内容更新后，id 不变的卡改动还在。")
                .appFont(12, .medium)
                .foregroundColor(AppTheme.secondaryText)
        }
        .padding(16)
        .studyCard()
    }

    // MARK: - 工具链接（原来大首页上的入口，Safari 打开）

    private var toolsCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("工具")
                .appFont(isPad ? 19 : 17, .bold)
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
        Button(action: { UIApplication.shared.open(url) }) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .appFont(20)
                    .foregroundColor(AppTheme.blue)
                    .frame(width: 40, height: 40)
                    .background(AppTheme.blue.opacity(0.1))
                    .cornerRadius(10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .appFont(isPad ? 17 : 16, .semibold)
                        .foregroundColor(.primary)
                    Text(subtitle)
                        .appFont(12, .medium)
                        .foregroundColor(AppTheme.secondaryText)
                }
                Spacer()
                Image(systemName: "arrow.up.forward.app")
                    .appFont(13, .semibold)
                    .foregroundColor(AppTheme.secondaryText)
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 版本与更新（安装包）

    private var versionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("版本")
                .appFont(isPad ? 19 : 17, .bold)
            HStack {
                Text("当前版本")
                Spacer()
                Text("v\(updateChecker.currentVersion)（build \(updateChecker.currentBuild)）")
                    .foregroundColor(AppTheme.secondaryText)
            }
            .appFont(15)
            Button("检查更新") {
                Task { await updateChecker.check(showUpToDateToast: true) }
            }
            .disabled(updateChecker.state == .checking)
            .appFont(15, .semibold)
            .foregroundColor(AppTheme.blue)

            if case .updateAvailable(let version, let notes, let ipaURL) = updateChecker.state {
                VStack(alignment: .leading, spacing: 8) {
                    Text("发现新版 v\(version)")
                        .appFont(15, .semibold)
                        .foregroundColor(AppTheme.blue)
                    Text(notes)
                        .appFont(13, .medium)
                        .foregroundColor(AppTheme.secondaryText)
                    Button("下载安装包") { updateChecker.openDownload(ipaURL) }
                        .appFont(15, .semibold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AppTheme.blue)
                        .cornerRadius(10)
                }
            } else if updateChecker.state == .upToDate {
                Text("已经是最新版")
                    .appFont(14, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            } else if case .failed(let message) = updateChecker.state {
                Text(message)
                    .appFont(14, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            }

            Text("有新版时点「下载」，Safari 下好安装包后，在「文件」里分享到 AltStore 安装，不用连电脑。7 天有效期到了，在 AltStore 里点一下「刷新」就行，也不用连电脑。App 启动时也会自动查一次，有新版弹个小提示，不会每次都打扰你。")
                .appFont(12, .medium)
                .foregroundColor(AppTheme.secondaryText)
        }
        .padding(16)
        .studyCard()
    }
}

// MARK: - P1-6 诊断日志（导出本进程的结构化事件，供排查问题时发给开发者）

extension ProfileView {
    fileprivate var diagnosticsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("诊断日志")
                .appFont(isPad ? 19 : 17, .bold)
            Text("只记录事件与耗时（内容加载、同步、3D 页面状态），不含卡片正文和账号信息；仅保存在本进程内存里，关掉 App 即清空。")
                .appFont(12, .medium)
                .foregroundColor(AppTheme.secondaryText)
            Button("导出诊断日志") {
                AppLog.event(.ui, "diagnosticLogExported")
                showLogShare = true
            }
            .appFont(15, .semibold)
            .foregroundColor(AppTheme.blue)
            .accessibilityIdentifier("profile.exportDiagnostics")
        }
        .padding(16)
        .studyCard()
        .sheet(isPresented: $showLogShare) {
            LogShareSheet(text: AppLog.exportText())
        }
    }
}

/// 系统分享面板（纯文本）：不引入第三方依赖。
struct LogShareSheet: UIViewControllerRepresentable {
    let text: String

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [text], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
