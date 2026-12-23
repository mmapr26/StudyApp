import Combine
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 刷题首页（v2.8.0）
//
// 教基按四大部分 → 超格 32 章；体育按学科 → 子章节。
// 正式题库优先私人包内置（离线可刷），私有同步降为可选的检查更新，
// 也可本地导入；公开包未灌入前只显示自写样例题并明确标注来源。
// 刷题页字体先按清晰标准做：题干 18 semibold、选项 16 medium、
// 次要信息不低于 13 且用深次要色；全量字体审计拆 v2.8.1。

struct QuizView: View {
    @EnvironmentObject var contentStore: ContentStore
    @ObservedObject private var store = QuizStore.shared
    @ObservedObject private var subjectiveStore = SubjectiveStore.shared
    @ObservedObject private var auth = FirebaseAuthStore.shared

    @State private var subject: QuizSubject = .beisong
    @State private var showImporter = false
    @State private var showLogin = false
    /// 编程式导航：分类行里有高频章徽标内层按钮，不能用
    /// NavigationLink 包整行（List 行合并无障碍子元素，徽标
    /// identifier 不暴露）；普通 Button 包行则各自暴露。
    @State private var navCategory: QuizCategory?
    @State private var showNavCategory = false
    @State private var navSubjectName: String?
    @State private var showNavSubject = false
    @State private var sequenceDescriptor: QuizCustomDescriptor?
    @State private var showSequence = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    headerCard
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.clear)
                }

                Section {
                    Picker("科目", selection: $subject) {
                        ForEach(QuizSubject.allCases, id: \.self) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("quiz.subjectPicker")
                }

                // v2.9.0：错题本 / 收藏入口（跨科目，数量实时派生）。
                Section {
                    NavigationLink {
                        QuizWrongBookView()
                    } label: {
                        HStack {
                            Label("错题本", systemImage: "exclamationmark.circle.fill")
                                .appFont(16, .semibold)
                                .foregroundColor(.primary)
                            Spacer()
                            Text("\(store.wrongQuestions().count) 道")
                                .appFont(15, .bold)
                                .foregroundColor(store.wrongQuestions().isEmpty
                                    ? AppTheme.deepSecondaryText : .red)
                        }
                        .padding(.vertical, 4)
                    }
                    .accessibilityIdentifier("quiz.wrongBookEntry")

                    NavigationLink {
                        QuizFavoritesView()
                    } label: {
                        HStack {
                            Label("收藏题目", systemImage: "star.fill")
                                .appFont(16, .semibold)
                                .foregroundColor(.primary)
                            Spacer()
                            Text("\(store.favoriteQuestions().count) 道")
                                .appFont(15, .bold)
                                .foregroundColor(store.favoriteQuestions().isEmpty
                                    ? AppTheme.deepSecondaryText : .orange)
                        }
                        .padding(.vertical, 4)
                    }
                    .accessibilityIdentifier("quiz.favoritesEntry")
                }

                // v2.13.8：主观题独立入口（填空/名词/简答/论述，与客观题
                // 并列不混排）；数据走私人包注入 subjective-bank.json，
                // 公开包无数据时入口照常显示、进去是空状态。
                Section {
                    NavigationLink {
                        SubjectiveHomeView()
                    } label: {
                        HStack {
                            Label("主观题", systemImage: "text.book.closed.fill")
                                .appFont(16, .semibold)
                                .foregroundColor(.primary)
                            Spacer()
                            Text(subjectiveStore.questions.isEmpty
                                 ? "暂无数据"
                                 : "\(QuizCountFormatter.string(subjectiveStore.questions.count)) 题 · 已背 \(subjectiveStore.memorizedCount)")
                                .appFont(15, .bold)
                                .foregroundColor(subjectiveStore.questions.isEmpty
                                    ? AppTheme.deepSecondaryText : AppTheme.blue)
                        }
                        .padding(.vertical, 4)
                    }
                    .accessibilityIdentifier("quiz.subjectiveEntry")
                }

                modesSection

                if subject == .beisong {
                    beisongSections
                } else {
                    tiyuSections
                }

                uncategorizedSection
            }
            .pageListStyle()
            .navigationTitle("刷题")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    FontSettingsButton()
                }
            }
            // P0-2 懒解析：刷题分类要读完整章节/学科数据，进刷题 Tab 时物化。
            .onAppear {
                contentStore.ensureFullContent()
                subjectiveStore.ensureLoaded()
            }
            .accessibilityIdentifier("quiz.home")
            .navigationDestination(isPresented: $showNavCategory) {
                if let navCategory {
                    QuizSessionView(category: navCategory)
                }
            }
            .navigationDestination(isPresented: $showSequence) {
                if let sequenceDescriptor {
                    QuizSessionView(custom: sequenceDescriptor)
                }
            }
            .navigationDestination(isPresented: $showNavSubject) {
                if let navSubjectName {
                    QuizTiyuSubjectView(subjectName: navSubjectName,
                                        categories: tiyuCategories(subjectName: navSubjectName))
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                importFile(result)
            }
            .sheet(isPresented: $showLogin) {
                LoginView(auth: auth)
            }
            .alert(
                "刷题",
                isPresented: Binding(
                    get: { store.message != nil },
                    set: { if !$0 { store.message = nil } }
                )
            ) {
                Button("好", role: .cancel) { store.message = nil }
            } message: {
                Text(store.message ?? "")
            }
        }
    }

    // MARK: 做题模式入口（顺序 / 随机 / 专项 / 模考 / 统计）

    private var modesContext: QuizModesContext {
        QuizModesContext.build(content: contentStore.content)
    }

    @ViewBuilder
    private var modesSection: some View {
        let context = modesContext
        Section("做题模式") {
            Button {
                sequenceDescriptor = makeSequenceDescriptor(context: context)
                showSequence = sequenceDescriptor != nil
            } label: {
                modeRow(title: "顺序练 · \(subject.title)",
                        subtitle: sequenceSubtitle,
                        systemImage: "list.number")
            }
            .buttonStyle(.plain)
            .disabled(store.questions.filter { $0.subject == subject }.isEmpty)
            .accessibilityIdentifier("quiz.mode.sequence")

            NavigationLink {
                QuizRandomSetupView(context: context)
            } label: {
                modeRow(title: "随机练", subtitle: "全库或按科目随机抽题",
                        systemImage: "shuffle")
            }
            .accessibilityIdentifier("quiz.mode.random")

            NavigationLink {
                QuizSpecialSetupView(context: context)
            } label: {
                modeRow(title: "专项练", subtitle: "题型 / 星级 / 真题 / 未做 / 错题筛选",
                        systemImage: "scope")
            }
            .accessibilityIdentifier("quiz.mode.special")

            NavigationLink {
                QuizMockSetupView(context: context)
            } label: {
                modeRow(title: "计时模考",
                        subtitle: store.activeMockSession == nil
                            ? "组卷倒计时 · 成绩单 · 记录回看"
                            : "有一卷进行中，点开继续",
                        systemImage: "timer")
            }
            .accessibilityIdentifier("quiz.mode.mock")

            NavigationLink {
                QuizStatsView(context: context)
            } label: {
                modeRow(title: "学习统计", subtitle: "章节排行 · 薄弱点 · 近 14 天趋势",
                        systemImage: "chart.bar.fill")
            }
            .accessibilityIdentifier("quiz.mode.stats")
        }
    }

    private func modeRow(title: String, subtitle: String, systemImage: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .appFont(17, .semibold)
                .foregroundColor(AppTheme.blue)
                .frame(width: 30, height: 30)
                .background(AppTheme.noteBackground)
                .cornerRadius(8)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .appFont(16, .semibold)
                    .foregroundColor(.primary)
                Text(subtitle)
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .appFont(12, .semibold)
                .foregroundColor(AppTheme.secondaryText)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var sequenceSubtitle: String {
        let total = store.questions.filter { $0.subject == subject }.count
        guard total > 0 else { return "暂无题目" }
        let cursor = min(store.sequenceCursor(subject: subject), total)
        if cursor >= total {
            return "已完成一轮 · 共 \(total) 题，点开重新开始"
        }
        return "按章节顺序 · 进度 \(cursor) / \(total)，接着上次做"
    }

    /// 顺序练组批：全科顺序 100 题一组。未完成批次按原批次恢复
    /// （位置/selections 不丢）；已完成批次进下一组；做完一轮从头。
    private func makeSequenceDescriptor(context: QuizModesContext) -> QuizCustomDescriptor? {
        let pool = store.questions.filter { $0.subject == subject }
        guard !pool.isEmpty else { return nil }
        let batchSize = 100
        var start = min(store.sequenceCursor(subject: subject), pool.count)
        if let existing = store.session,
           existing.sessionKind == "sequence",
           existing.subject == subject,
           let existingStart = existing.sequenceStartIndex {
            if existing.finished {
                start = min(existingStart + existing.questionIds.count, pool.count)
            } else {
                start = min(existingStart, pool.count - 1)
            }
        }
        if start >= pool.count {
            store.resetSequence(subject: subject)
            start = 0
        }
        let end = min(start + batchSize, pool.count)
        let batch = Array(pool[start..<end])
        return QuizCustomDescriptor(
            id: "sequence-\(subject.rawValue)",
            title: "顺序练 · \(subject.title)",
            questionIds: batch.map(\.id),
            mode: .practice,
            kind: "sequence",
            sequenceStartIndex: start,
            resumeExisting: true,
            chapterLabels: context.chapterLabels
        )
    }

    // MARK: 头部：来源、统计、检查更新（可选）/导入

    private var headerCard: some View {
        let stats = store.overallStats()
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.bankOrigin == .bundled ? "正式题库" : store.bank.sourceLabel)
                        .appFont(18, .bold)
                        .foregroundColor(.primary)
                        .accessibilityIdentifier("quiz.bankTitle")
                    Text("共 \(QuizCountFormatter.string(store.questions.count)) 题 · revision \(store.bank.revision)")
                        .appFont(13, .medium)
                        .foregroundColor(AppTheme.deepSecondaryText)
                        .accessibilityIdentifier("quiz.bankMeta")
                    if store.bankOrigin == .bundled {
                        Label("已内置本地 · 离线可刷", systemImage: "checkmark.circle.fill")
                            .appFont(13, .semibold)
                            .foregroundColor(.green)
                            .accessibilityIdentifier("quiz.bankOfflineBadge")
                    } else if store.bankOrigin == .local {
                        Label("本地题库 · 离线可刷", systemImage: "checkmark.circle.fill")
                            .appFont(13, .semibold)
                            .foregroundColor(.green)
                            .accessibilityIdentifier("quiz.bankOfflineBadge")
                    }
                }
                Spacer()
                if store.bankOrigin == .sample {
                    Text("样例")
                        .appFont(13, .bold)
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(AppTheme.star2Background)
                        .cornerRadius(999)
                }
            }

            // 题库加载诊断（内置损坏 / 缓存损坏等）：非阻断提示，
            // 不弹窗、不挡刷题，但绝不静默回退样例题。
            if let diagnostic = store.bankDiagnostic {
                noticeBanner(text: diagnostic, isError: true,
                             identifier: "quiz.bankDiagnostic", onDismiss: nil)
            }

            // 检查题库更新的结果（成功 / 失败 / 未登录）：inline 通知。
            if let notice = store.syncNotice {
                noticeBanner(text: notice.text, isError: notice.isError,
                             identifier: "quiz.syncNotice",
                             onDismiss: { store.clearSyncNotice() })
            }

            HStack(spacing: 10) {
                statBlock(title: "已答", value: "\(stats.attempted)")
                statBlock(title: "首次正确率", value: percentText(stats.firstAccuracy))
                statBlock(title: "当前正确率", value: percentText(stats.currentAccuracy))
                statBlock(title: "错题", value: "\(stats.wrong)")
            }

            HStack(spacing: 10) {
                Button {
                    // 同步是可选更新：未登录也只出 inline 提示，不弹登录页；
                    // 登录入口单独放在下方小按钮。
                    Task { await store.syncPrivateBank() }
                } label: {
                    Label(
                        store.isSyncing ? "检查中" : "检查题库更新",
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                    .appFont(15, .semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isSyncing)
                .accessibilityIdentifier("quiz.syncPrivate")

                Button {
                    showImporter = true
                } label: {
                    Label("导入题库", systemImage: "square.and.arrow.down")
                        .appFont(15, .semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("quiz.import")
            }

            if !auth.isSignedIn
                || (store.hasBundledBank && store.bankOrigin == .local)
                || (!store.hasBundledBank && store.bankOrigin != .sample) {
            HStack(spacing: 16) {
                if !auth.isSignedIn {
                    Button("登录账号") {
                        showLogin = true
                    }
                    .appFont(14, .medium)
                    .accessibilityIdentifier("quiz.login")
                }
                if store.hasBundledBank, store.bankOrigin == .local {
                    // 有内置时只给「恢复内置题库」，不提供切回样例题，
                    // 免得误触把全量题库换成 8 道样例。
                    Button("恢复内置题库") {
                        store.clearCustomBank()
                    }
                    .appFont(14, .medium)
                    .accessibilityIdentifier("quiz.restoreBundled")
                } else if !store.hasBundledBank, store.bankOrigin != .sample {
                    Button("切回自写样例题", role: .destructive) {
                        store.clearCustomBank()
                    }
                    .appFont(14, .medium)
                    .accessibilityIdentifier("quiz.clearCustom")
                }
            }
            }

            Text(headerFooterText)
                .appFont(13, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
                .lineSpacing(4)
        }
        .padding(16)
        .studyCard()
    }

    private var headerFooterText: String {
        switch store.bankOrigin {
        case .bundled:
            return "题库已随私人包内置到本机，无需登录或联网即可刷；检查题库更新只是可选操作。"
        case .local:
            return "当前题库已保存在本机，可离线刷；检查题库更新只是可选操作。"
        case .sample:
            return "正式题库只走私人包内置、登录后的私有通道或本机导入，不进公开包和公开网页。"
        }
    }

    /// 头部非阻断通知条（诊断 / 同步结果共用）。
    private func noticeBanner(text: String, isError: Bool,
                              identifier: String,
                              onDismiss: (() -> Void)?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isError
                  ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .appFont(14, .semibold)
                .foregroundColor(isError ? .orange : .green)
            Text(text)
                .appFont(13, .medium)
                .foregroundColor(.primary)
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let onDismiss {
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .appFont(14, .semibold)
                        .foregroundColor(AppTheme.secondaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭提示")
            }
        }
        .padding(10)
        .background(isError ? AppTheme.warnBackground : AppTheme.noteBackground)
        .cornerRadius(10)
        .accessibilityIdentifier(identifier)
    }

    private func statBlock(title: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .appFont(17, .bold)
                .foregroundColor(.primary)
            Text(title)
                .appFont(13, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(AppTheme.noteBackground)
        .cornerRadius(12)
    }

    // MARK: 教基分类

    @ViewBuilder
    private var beisongSections: some View {
        if let content = contentStore.content {
            ForEach(content.beisong.parts) { part in
                Section(part.name) {
                    ForEach(content.beisong.chapters.filter { $0.part == part.id }) { chapter in
                        categoryRow(category(for: chapter))
                    }
                }
            }
        } else {
            Section("教基") {
                ForEach(derivedCategories(subject: .beisong)) { category in
                    categoryRow(category)
                }
            }
        }
    }

    private func category(for chapter: BeisongChapter) -> QuizCategory {
        QuizCategory(
            id: chapter.id,
            title: chapter.title,
            subtitle: chapter.partName,
            subject: .beisong,
            partId: chapter.part,
            chapterId: chapter.id,
            chapterTitle: chapter.title,
            subchapterId: nil,
            subchapterTitle: nil
        )
    }

    // MARK: 体育分类

    @ViewBuilder
    private var tiyuSections: some View {
        if let content = contentStore.content {
            Section("学科") {
                ForEach(content.tiyu.subjects) { subjectItem in
                    let categories = subjectItem.subchapters.map {
                        category(subject: subjectItem, subchapter: $0)
                    }
                    let stats = store.stats(for: categories)
                    Button {
                        navSubjectName = subjectItem.name
                        showNavSubject = true
                    } label: {
                        categoryLabel(
                            title: subjectItem.name,
                            subtitle: "\(subjectItem.subchapters.count) 个子章节",
                            stats: stats,
                            chapterId: subjectItem.name
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("quiz.subject.\(subjectItem.name)")
                }
            }
        } else {
            Section("学科体育") {
                ForEach(derivedCategories(subject: .tiyu)) { category in
                    categoryRow(category)
                }
            }
        }
    }

    private func category(subject: TiyuSubject, subchapter: TiyuSubchapter) -> QuizCategory {
        QuizCategory(
            id: "tiyu-\(subject.name)-\(subchapter.name)",
            title: subchapter.name,
            subtitle: subject.name,
            subject: .tiyu,
            partId: nil,
            chapterId: subject.name,
            chapterTitle: subject.name,
            subchapterId: subchapter.name,
            subchapterTitle: subchapter.name
        )
    }

    // MARK: 未归类与派生分类

    @ViewBuilder
    private var uncategorizedSection: some View {
        let categories = uncategorizedCategories(subject: subject)
        if !categories.isEmpty {
            Section("未归类题目") {
                ForEach(categories) { category in
                    categoryRow(category)
                }
            }
        }
    }

    private func knownCategories() -> [QuizCategory] {
        guard let content = contentStore.content else { return [] }
        let beisong = content.beisong.chapters.map { category(for: $0) }
        let tiyu = content.tiyu.subjects.flatMap { subjectItem in
            subjectItem.subchapters.map { category(subject: subjectItem, subchapter: $0) }
        }
        return beisong + tiyu
    }

    private func uncategorizedCategories(subject: QuizSubject) -> [QuizCategory] {
        let known = knownCategories()
        guard !known.isEmpty else { return [] }
        // v2.8.4 性能：原先每道题都遍历全部已知分类做 contains，是 O(题数×分类数)；
        // 改为一趟扫描：先把已被任一分类命中的题 id 收成集合，再取剩余。
        var matchedIds = Set<String>()
        for category in known {
            for q in store.questions(in: category, filter: .all) {
                matchedIds.insert(q.id)
            }
        }
        let leftover = store.questions.filter { q in
            q.subject == subject && !matchedIds.contains(q.id)
        }
        return groupedCategories(from: leftover)
    }

    private func derivedCategories(subject: QuizSubject) -> [QuizCategory] {
        groupedCategories(from: store.questions.filter { $0.subject == subject })
    }

    private func groupedCategories(from questions: [QuizQuestion]) -> [QuizCategory] {
        var seen = Set<String>()
        var result: [QuizCategory] = []
        for q in questions {
            let key = "\(q.subject.rawValue)|\(q.chapterId)|\(q.subchapterId ?? "")"
            guard seen.insert(key).inserted else { continue }
            result.append(
                QuizCategory(
                    id: "derived-\(key)",
                    title: q.subchapterTitle ?? q.subchapterId ?? q.chapterTitle ?? q.chapterId,
                    subtitle: q.chapterTitle ?? q.chapterId,
                    subject: q.subject,
                    partId: q.partId,
                    chapterId: q.chapterId,
                    chapterTitle: q.chapterTitle,
                    subchapterId: q.subchapterId,
                    subchapterTitle: q.subchapterTitle
                )
            )
        }
        return result
    }

    // MARK: 行

    private func categoryRow(_ category: QuizCategory) -> some View {
        let stats = store.stats(for: category)
        return Button {
            navCategory = category
            showNavCategory = true
        } label: {
            // 章节级分类（无子章节）挂 autoFreq 高频章徽标；子章节行不挂。
            categoryLabel(title: category.title, subtitle: category.subtitle, stats: stats,
                          chapterId: category.subchapterId == nil ? category.chapterId : nil)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quiz.category.\(category.id)")
    }

    /// 体育学科页的子章节分类（编程式导航时按学科名重算，与行内一致）。
    private func tiyuCategories(subjectName: String) -> [QuizCategory] {
        guard let subjectItem = contentStore.content?.tiyu.subjects
            .first(where: { $0.name == subjectName }) else { return [] }
        return subjectItem.subchapters.map { category(subject: subjectItem, subchapter: $0) }
    }

    private func categoryLabel(title: String, subtitle: String, stats: QuizStats,
                               chapterId: String? = nil) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(title)
                        .appFont(16, .semibold)
                        .foregroundColor(.primary)
                        .lineSpacing(3)
                    if let chapterId {
                        AutoFreqChapterBadge(chapterId: chapterId,
                                             accessibilityId: "autofreq.chapter.\(chapterId)",
                                             jumpTitle: title)
                    }
                }
                Text(subtitle)
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(stats.total > 0 ? "\(stats.total) 题" : "暂无题")
                    .appFont(15, .bold)
                    .foregroundColor(stats.total > 0 ? AppTheme.blue : AppTheme.deepSecondaryText)
                Text("已答 \(stats.attempted) · 错题 \(stats.wrong)")
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
            }
            Image(systemName: "chevron.right")
                .appFont(12, .semibold)
                .foregroundColor(AppTheme.secondaryText)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
    }

    private func percentText(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "\(Int((value * 100).rounded()))%"
    }

    private func importFile(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let data = try Data(contentsOf: url)
                store.importBank(data: data)
            } catch {
                store.message = "导入失败：读不到所选文件。"
            }
        case .failure:
            store.message = "导入已取消或文件不可用。"
        }
    }
}

private struct QuizTiyuSubjectView: View {
    let subjectName: String
    let categories: [QuizCategory]
    @ObservedObject private var store = QuizStore.shared

    var body: some View {
        List {
            ForEach(categories) { category in
                let stats = store.stats(for: category)
                NavigationLink {
                    QuizSessionView(category: category)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(category.title)
                                .appFont(16, .semibold)
                                .foregroundColor(.primary)
                            Text("已答 \(stats.attempted) · 错题 \(stats.wrong)")
                                .appFont(13, .medium)
                                .foregroundColor(AppTheme.deepSecondaryText)
                        }
                        Spacer()
                        Text(stats.total > 0 ? "\(stats.total) 题" : "暂无题")
                            .appFont(15, .bold)
                            .foregroundColor(stats.total > 0 ? AppTheme.blue : AppTheme.deepSecondaryText)
                    }
                    .padding(.vertical, 4)
                }
                .accessibilityIdentifier("quiz.category.\(category.id)")
            }
        }
        .pageListStyle()
        .navigationTitle(subjectName)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - v2.9.0 跨分类题单（错题本 / 收藏）

/// 错题本与收藏共用一套答题页（QuizSessionView 的题单模式），
/// 区别只在题目来源与判分口径：
/// - 错题本：题目 = QuizStore.wrongQuestions()（wrongCount>0 且未掌握，
///   与章节内「错题」筛选同一口径）；会话 filter 固定 .wrong，选项重排、
///   连对 2 次置已掌握移出，与章节内错题重练完全同规。
/// - 收藏：题目 = QuizStore.favoriteQuestions()；filter 固定 .all 普通练习。
enum QuizListKind {
    case wrongBook
    case favorites

    var sessionId: String {
        switch self {
        case .wrongBook: return "list-wrongbook"
        case .favorites: return "list-favorites"
        }
    }

    var title: String {
        switch self {
        case .wrongBook: return "错题本"
        case .favorites: return "收藏题目"
        }
    }

    var fixedFilter: QuizFilter {
        switch self {
        case .wrongBook: return .wrong
        case .favorites: return .all
        }
    }

    /// 答题页内部仍以 category 驱动标题等展示，题单模式给一个合成分类。
    var syntheticCategory: QuizCategory {
        QuizCategory(
            id: sessionId, title: title, subtitle: "",
            subject: .beisong, partId: nil,
            chapterId: sessionId, chapterTitle: title,
            subchapterId: nil, subchapterTitle: nil
        )
    }
}

// MARK: - 答题页

struct QuizSessionView: View {
    let category: QuizCategory
    /// v2.9.0：非 nil 时为跨分类题单模式（错题本/收藏），题目不走章节分类。
    let listKind: QuizListKind?
    let listStartIndex: Int
    /// v2.13.6：非 nil 时为自定义题单（顺序/随机/专项/模考/回顾）。
    let custom: QuizCustomDescriptor?

    init(category: QuizCategory) {
        self.category = category
        self.listKind = nil
        self.listStartIndex = 0
        self.custom = nil
    }

    init(listKind: QuizListKind, startIndex: Int = 0) {
        self.category = listKind.syntheticCategory
        self.listKind = listKind
        self.listStartIndex = startIndex
        self.custom = nil
    }

    init(custom: QuizCustomDescriptor) {
        self.category = QuizCategory(
            id: custom.id, title: custom.title, subtitle: "",
            subject: .beisong, partId: nil,
            chapterId: custom.id, chapterTitle: custom.title,
            subchapterId: nil, subchapterTitle: nil)
        self.listKind = nil
        self.listStartIndex = custom.initialIndex
        self.custom = custom
    }

    @Environment(\.dismiss) private var dismiss
    /// iPhone 竖屏 / iPad 窄分栏为 compact：底部四按钮与信息栏走
    /// 短标签单行布局（特大字号下也不竖排、不互相挤压）。
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var contentStore: ContentStore
    @ObservedObject private var store = QuizStore.shared

    @State private var mode: QuizMode = .practice
    @State private var filter: QuizFilter = .all
    @State private var session: QuizSessionState?
    @State private var showAnswerCard = false
    @State private var showSubmitConfirm = false
    @State private var mockReport: QuizMockRecord?
    @State private var nowDate = Date()
    /// v2.13.10 章节随机入口（章节答题页信息栏下方一行）。
    @State private var showChapterRandom = false
    @State private var chapterRandomContext = QuizModesContext()

    private var isCompactWidth: Bool { horizontalSizeClass == .compact }

    var body: some View {
        Group {
            if let session {
                sessionBody(session)
            } else {
                ProgressView("正在打开题目")
                    .appFont(15, .medium)
            }
        }
        .background(AppTheme.pageBackground.ignoresSafeArea())
        .navigationTitle(custom?.title ?? category.title)
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { tick in
            nowDate = tick
            checkMockDeadline()
        }
        .sheet(item: $mockReport) { record in
            NavigationStack {
                QuizMockReportView(
                    record: record,
                    context: QuizModesContext(
                        chapterLabels: custom?.chapterLabels ?? [:],
                        knowledgeTitles: custom?.knowledgeTitles ?? [:]))
            }
        }
        .navigationDestination(isPresented: $showChapterRandom) {
            QuizChapterRandomSetupView(category: category,
                                      context: chapterRandomContext)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showAnswerCard = true
                } label: {
                    Label("答题卡", systemImage: "square.grid.3x3.fill")
                }
                .disabled(session?.questionIds.isEmpty != false)
                .accessibilityIdentifier("quiz.answerCardButton")
            }
        }
        .sheet(isPresented: $showAnswerCard) {
            if let session {
                answerCard(session)
            }
        }
        .alert("还有未答题目", isPresented: $showSubmitConfirm) {
            Button("取消", role: .cancel) {}
            Button("仍要提交") { submitExam() }
        } message: {
            Text("未答题目会按答错记录。确定提交吗？")
        }
        .onAppear {
            guard session == nil else { return }
            if let custom {
                mode = custom.mode
                filter = custom.filter
                if custom.resumeActiveMock, let resumed = store.resumeActiveMock() {
                    session = resumed
                } else {
                    session = store.startCustomSession(
                        id: custom.id,
                        title: custom.title,
                        questionIds: custom.questionIds,
                        mode: custom.mode,
                        filter: custom.filter,
                        kind: custom.kind,
                        timeLimitSeconds: custom.timeLimitSeconds,
                        sequenceStartIndex: custom.sequenceStartIndex,
                        mockScope: custom.mockScope,
                        resumeExisting: custom.resumeExisting,
                        forceRestart: custom.forceRestart,
                        initialSelections: custom.initialSelections,
                        initialMarkedIds: custom.initialMarkedIds,
                        submitted: custom.submitted,
                        initialIndex: custom.initialIndex,
                        requestedCount: custom.requestedCount,
                        chapterId: custom.chapterId
                    )
                }
                nowDate = Date()
                checkMockDeadline()
            } else if let listKind {
                if let existing = store.session, existing.categoryId == listKind.sessionId {
                    mode = existing.mode
                }
                session = store.startListSession(
                    listId: listKind.sessionId,
                    title: listKind.title,
                    questionIds: currentListQuestionIds(),
                    mode: mode,
                    filter: listKind.fixedFilter,
                    startIndex: listStartIndex
                )
            } else {
                if let existing = store.session, existing.categoryId == category.id {
                    mode = existing.mode
                    filter = existing.filter
                }
                session = store.startOrResumeSession(category: category, mode: mode, filter: filter)
            }
        }
    }

    @ViewBuilder
    private func sessionBody(_ current: QuizSessionState) -> some View {
        VStack(spacing: 0) {
            controls(current)
            Divider().background(AppTheme.divider)
            if current.questionIds.isEmpty {
                emptyState(current)
            } else if let question = currentQuestion(current) {
                // v2.8.4 横滑切题：用 TabView 分页样式（与题目跳转页 QuizJump 同款，
                // 系统原生分页：跟手翻页、边界自然停住、页内纵向滚动互不干扰）。
                // 第一版曾用自绘 DragGesture 挂在 ScrollView 上，CI 实测合成横滑
                // 被滚动视图的平移手势吃掉、切不动题，故改原生分页。
                TabView(selection: pageSelection(current)) {
                    ForEach(Array(current.questionIds.enumerated()), id: \.element) { pageIndex, qid in
                        if let pageQuestion = store.question(id: qid) {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 16) {
                                    progressHeader(current, pageIndex: pageIndex)
                                    if current.finished || current.submitted {
                                        summaryCard(current)
                                    }
                                    questionCard(current, question: pageQuestion)
                                    if isRevealed(current, question: pageQuestion) {
                                        explanationCard(current, question: pageQuestion)
                                    }
                                }
                                // 顶部留白防题干首行贴着 controls 被裁；
                                // 底部多留一截，末选项/解析能完整滚到
                                // bottomBar 上方，不被底栏盖住滚不出来。
                                .padding(.horizontal, isCompactWidth ? 12 : 16)
                                .padding(.top, 16)
                                .padding(.bottom, 32)
                                .frame(maxWidth: 860)
                                .frame(maxWidth: .infinity)
                            }
                            .tag(pageIndex)
                        }
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                // 分页区只占 controls 与 bottomBar 之间的剩余高度并裁剪，
                // 页内滚动内容不得溢出到信息栏/底栏下面被盖住。
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .accessibilityIdentifier("quiz.questionArea")
                bottomBar(current, question: question)
            } else {
                emptyState(current)
            }
        }
    }

    /// 题单模式的题目来源（每次按最新派生结果取，保证重练后已掌握的题
    /// 在下一次重开时已经移出、收藏增减即时生效）。
    private func currentListQuestionIds() -> [String] {
        switch listKind {
        case .wrongBook: return store.wrongQuestions().map(\.id)
        case .favorites: return store.favoriteQuestions().map(\.id)
        case nil: return []
        }
    }

    private func restartCurrentSession() {
        if let custom {
            // 自定义题单再做一遍：同题单重开（模考不走这里，成绩单已保存）。
            // 章节随机换新会话 id，免得结算幂等命中上一份成绩记录。
            session = store.startCustomSession(
                id: custom.kind == "chapterRandom"
                    ? "chapterRandom-\(UUID().uuidString)" : custom.id,
                title: custom.title,
                questionIds: custom.questionIds,
                mode: custom.mode,
                filter: custom.filter,
                kind: custom.kind,
                sequenceStartIndex: custom.sequenceStartIndex,
                mockScope: custom.mockScope,
                forceRestart: true,
                requestedCount: custom.requestedCount,
                chapterId: custom.chapterId
            )
        } else if let listKind {
            // 「再做一遍」必须真重开：已答的题在新会话里恢复未答状态，
            // 错题本里靠这个完成第 2 次重排连对（掌握口径）。
            session = store.startListSession(
                listId: listKind.sessionId,
                title: listKind.title,
                questionIds: currentListQuestionIds(),
                mode: mode,
                filter: listKind.fixedFilter,
                forceRestart: true
            )
        } else {
            session = store.restartSession(category: category, mode: mode, filter: filter)
        }
    }

    private func controls(_ current: QuizSessionState) -> some View {
        if custom != nil {
            return AnyView(customControls(current))
        }
        return AnyView(VStack(spacing: 10) {
            Picker("模式", selection: $mode) {
                ForEach(QuizMode.allCases, id: \.self) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("quiz.modePicker")
            .onChange(of: mode) { newMode in
                if let listKind {
                    session = store.startListSession(
                        listId: listKind.sessionId,
                        title: listKind.title,
                        questionIds: currentListQuestionIds(),
                        mode: newMode,
                        filter: listKind.fixedFilter
                    )
                } else {
                    session = store.startOrResumeSession(category: category, mode: newMode, filter: filter)
                }
            }

            // 题单模式范围固定（错题本恒 .wrong、收藏恒 .all），不显示范围切换。
            if listKind == nil {
                Picker("范围", selection: $filter) {
                    ForEach(QuizFilter.allCases, id: \.self) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("quiz.filterPicker")
                .onChange(of: filter) { newFilter in
                    session = store.startOrResumeSession(category: category, mode: mode, filter: newFilter)
                }

                chapterRandomEntryRow
            }
        }
        .padding(.horizontal, isCompactWidth ? 12 : 16)
        .padding(.vertical, isCompactWidth ? 8 : 12)
        .background(AppTheme.cardBackground)
        )
    }

    /// 本章随机刷题入口：选章节后抽 20/30 题、提交后错题分析。
    private var chapterRandomEntryRow: some View {
        Button {
            contentStore.ensureFullContent()
            chapterRandomContext = QuizModesContext.build(content: contentStore.content)
            showChapterRandom = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "shuffle")
                    .appFont(15, .semibold)
                    .foregroundColor(AppTheme.blue)
                    .frame(width: 28, height: 28)
                    .background(AppTheme.cardBackground)
                    .cornerRadius(8)
                Text("本章随机刷题")
                    .appFont(15, .semibold)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(2)
                Text(isCompactWidth ? "抽 20/30 题" : "随机抽 20 / 30 题 · 提交后错题分析")
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .appFont(12, .semibold)
                    .foregroundColor(AppTheme.secondaryText)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(AppTheme.noteBackground)
            .cornerRadius(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quiz.chapterRandom.entry")
        .accessibilityLabel("本章随机刷题，随机抽 20 或 30 题，提交后错题分析")
    }

    /// 自定义题单信息栏：模式固定不切换，显示已答/标记/跳过与模考倒计时。
    private func customControls(_ current: QuizSessionState) -> some View {
        let answered = current.questionIds.filter {
            !(current.selections[$0] ?? []).isEmpty
        }.count
        return HStack(spacing: isCompactWidth ? 8 : 12) {
            Text(customKindTitle(current))
                .appFont(15, .bold)
                .foregroundColor(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .layoutPriority(2)
            Text("已答 \(answered)/\(current.questionIds.count)")
                .appFont(13, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if !(current.markedIds ?? []).isEmpty {
                Label("\(current.markedIds?.count ?? 0)", systemImage: "flag.fill")
                    .appFont(13, .semibold)
                    .foregroundColor(.orange)
                    .lineLimit(1)
                    .fixedSize()
            }
            if !(current.skippedIds ?? []).isEmpty {
                Label("\(current.skippedIds?.count ?? 0)", systemImage: "forward.fill")
                    .appFont(13, .semibold)
                    .foregroundColor(AppTheme.deepSecondaryText)
                    .lineLimit(1)
                    .fixedSize()
            }
            Spacer(minLength: 4)
            if current.sessionKind == "mock", !current.submitted,
               let deadline = current.deadline {
                let remaining = max(Int(deadline.timeIntervalSince(nowDate)), 0)
                Label(countdownText(remaining), systemImage: "timer")
                    .appFont(16, .bold)
                    .foregroundColor(remaining <= 60 ? .red : AppTheme.blue)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(2)
                    .accessibilityIdentifier("quiz.mock.countdown")
            } else if current.sessionKind == "chapterRandom", !current.submitted {
                Label(countdownText(max(Int(nowDate.timeIntervalSince(current.startedAt)), 0)),
                      systemImage: "timer")
                    .appFont(15, .bold)
                    .foregroundColor(AppTheme.blue)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(2)
                    .accessibilityIdentifier("quiz.chapterRandom.elapsed")
            } else if current.sessionKind == "sequence" {
                Text("全科第 \((current.sequenceStartIndex ?? 0) + current.index + 1) 题")
                    .appFont(13, .semibold)
                    .foregroundColor(AppTheme.blue)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, isCompactWidth ? 12 : 16)
        .padding(.vertical, isCompactWidth ? 8 : 12)
        .background(AppTheme.cardBackground)
    }

    private func customKindTitle(_ current: QuizSessionState) -> String {
        switch current.sessionKind {
        case "sequence": return "顺序练"
        case "random": return "随机练"
        case "special": return "专项练"
        case "mock": return current.submitted ? "模考已交卷" : "计时模考"
        case "chapterRandom": return current.submitted ? "本章随机已提交" : "本章随机"
        case "wrongRetry": return "错题重练"
        case "review": return "逐题回顾"
        default: return current.mode.title + "模式"
        }
    }

    private func countdownText(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let sec = seconds % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
        return String(format: "%02d:%02d", m, sec)
    }

    private func emptyState(_ current: QuizSessionState) -> some View {
        VStack(spacing: 12) {
            Image(systemName: current.filter == .wrong ? "checkmark.seal.fill" : "tray")
                .appFont(42, .medium)
                .foregroundColor(AppTheme.blue)
            Text(emptyTitle(current))
                .appFont(18, .bold)
                .foregroundColor(.primary)
            Text(emptyMessage(current))
                .appFont(15, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(5)
            if current.filter != .all && listKind == nil && custom == nil {
                Button("查看全部题目") {
                    filter = .all
                }
                .buttonStyle(.borderedProminent)
                .appFont(15, .semibold)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func emptyTitle(_ current: QuizSessionState) -> String {
        if custom != nil { return "暂无符合条件的题目" }
        if listKind == .favorites { return "暂无收藏题目" }
        switch current.filter {
        case .all: return "本章暂无题目"
        case .wrong: return "暂无错题"
        case .unanswered: return "都答过了"
        }
    }

    private func emptyMessage(_ current: QuizSessionState) -> String {
        if custom != nil { return "换个筛选条件或科目再试。" }
        if listKind == .favorites { return "在答题页点题干上方的星标就能收藏题目，收藏的题会集中在这里。" }
        switch current.filter {
        case .all: return "正式题库灌入后会显示在这里；当前可先用样例题联调。"
        case .wrong: return "答错的题会自动进错题；错题重练时选项会重排，连对 2 次移出。"
        case .unanswered: return "这一章的题都已经答过，可以切到全部或错题继续练。"
        }
    }

    private func progressHeader(_ current: QuizSessionState, pageIndex: Int) -> some View {
        let answered = current.questionIds.filter { !(current.selections[$0] ?? []).isEmpty }.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: isCompactWidth ? 8 : 10) {
                Text("第 \(pageIndex + 1) / \(current.questionIds.count) 题")
                    .appFont(15, .bold)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(2)
                if current.questionIds.indices.contains(pageIndex) {
                    let qid = current.questionIds[pageIndex]
                    let marked = (current.markedIds ?? []).contains(qid)
                    Button {
                        toggleMark(questionId: qid)
                    } label: {
                        Label(marked ? "已标记" : (isCompactWidth ? "标记" : "标记待复查"),
                              systemImage: marked ? "flag.fill" : "flag")
                            .appFont(13, .semibold)
                            .foregroundColor(marked ? .orange : AppTheme.deepSecondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("quiz.markButton")
                    .accessibilityLabel(marked ? "取消标记" : "标记待复查")
                    if (current.skippedIds ?? []).contains(qid) {
                        Label("已跳过", systemImage: "forward.fill")
                            .appFont(13, .semibold)
                            .foregroundColor(AppTheme.deepSecondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                Spacer(minLength: 4)
                Text(isCompactWidth
                     ? "已选 \(answered)"
                     : "已选 \(answered) · \(current.mode.title)模式")
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            ProgressView(
                value: Double(pageIndex + 1),
                total: Double(max(current.questionIds.count, 1))
            )
            .tint(AppTheme.blue)
        }
    }

    /// 分页选择绑定：读当前题号，滑动/点按落到哪题就 move 到哪题。
    private func pageSelection(_ current: QuizSessionState) -> Binding<Int> {
        Binding(get: { current.index }, set: { move(to: $0) })
    }

    private func summaryCard(_ current: QuizSessionState) -> some View {
        let questions = current.questionIds.compactMap { store.question(id: $0) }
        let correct = questions.filter {
            $0.isCorrect(selected: current.selections[$0.id] ?? [])
        }.count
        // 题单模式没有章节统计口径，用本组题目现算；章节模式沿用分类统计。
        let stats = (listKind == nil && custom == nil)
            ? store.stats(for: category) : store.stats(for: questions)
        let mockRecord = (current.sessionKind == "mock"
            || current.sessionKind == "chapterRandom")
            ? store.mockRecords.first { $0.id == (current.mockRecordId ?? current.categoryId) }
            : nil
        return VStack(alignment: .leading, spacing: 12) {
            Text(mockRecord.map {
                    "\($0.isChapterRandom ? "本章随机完成" : "模考完成")：\($0.score) 分 · 答对 \(correct) / \(questions.count)"
                 }
                 ?? "本组完成：答对 \(correct) / \(questions.count)")
                .accessibilityIdentifier("quiz.summary")
                .appFont(18, .bold)
                .foregroundColor(.primary)
            Text("\(listKind == nil && custom == nil ? "本章" : "本组")首次正确率 \(percentText(stats.firstAccuracy)) · 当前正确率 \(percentText(stats.currentAccuracy)) · 错题 \(stats.wrong) · 已掌握 \(stats.mastered)")
                .appFont(14, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
                .lineSpacing(4)
            HStack(spacing: 10) {
                if listKind == nil && custom == nil {
                    Button("错题重练") {
                        mode = .practice
                        filter = .wrong
                        session = store.restartSession(category: category, mode: .practice, filter: .wrong)
                    }
                    .buttonStyle(.borderedProminent)
                    .appFont(15, .semibold)
                    .accessibilityIdentifier("quiz.retryWrong")
                }

                if let mockRecord {
                    Button(mockRecord.isChapterRandom ? "查看错题分析" : "查看成绩单") {
                        self.mockReport = mockRecord
                    }
                    .buttonStyle(.borderedProminent)
                    .appFont(15, .semibold)
                    .accessibilityIdentifier(mockRecord.isChapterRandom
                        ? "quiz.chapterRandom.reportButton"
                        : "quiz.mock.reportButton")
                } else if current.sessionKind != "review" {
                    Button("再做一遍") {
                        restartCurrentSession()
                    }
                    .buttonStyle(.bordered)
                    .appFont(15, .semibold)
                }

                Button(custom == nil ? "返回目录" : "返回刷题首页") { dismiss() }
                    .buttonStyle(.bordered)
                    .appFont(15, .semibold)
            }
        }
        .padding(16)
        .studyCard()
    }

    private func questionCard(_ current: QuizSessionState, question: QuizQuestion) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Text(question.type.title)
                    .appFont(13, .bold)
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(AppTheme.blue)
                    .cornerRadius(999)
                if let source = question.source, !source.isEmpty {
                    Text(source)
                        .appFont(13, .medium)
                        .foregroundColor(AppTheme.deepSecondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 4)
                if let record = store.records[question.id], record.wrongCount > 0, !record.mastered {
                    Label("错题", systemImage: "exclamationmark.circle.fill")
                        .appFont(13, .bold)
                        .foregroundColor(.red)
                        .lineLimit(1)
                        .fixedSize()
                }
                // v2.9.0 收藏星标：放在题卡头部行，不遮挡选项与横滑切题区域。
                Button {
                    store.toggleFavorite(question.id)
                } label: {
                    Image(systemName: store.isFavorite(question.id) ? "star.fill" : "star")
                        .appFont(18, .semibold)
                        .foregroundColor(store.isFavorite(question.id) ? .orange : AppTheme.deepSecondaryText)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("quiz.favoriteButton")
                .accessibilityLabel(store.isFavorite(question.id) ? "取消收藏" : "收藏")
            }

            if let material = question.material, !material.isEmpty {
                Text(material)
                    .appFont(15, .medium)
                    .foregroundColor(.primary)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.noteBackground)
                    .cornerRadius(12)
            }

            Text(question.stem)
                .appFont(18, .semibold)
                .foregroundColor(.primary)
                .lineSpacing(6)
                // 纵向按内容撑满：分页容器高度提案不足时题干上下
                // 不被截断，靠外层 ScrollView 滚动看全。
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("quiz.stem")

            if let imageURL = question.stemImageURL, let url = URL(string: imageURL) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                    case .failure:
                        Label("题干图片加载失败", systemImage: "photo")
                            .appFont(14, .medium)
                            .foregroundColor(AppTheme.deepSecondaryText)
                    default:
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity)
                .cornerRadius(12)
            }

            VStack(spacing: 12) {
                ForEach(Array(displayOptions(current, question: question).enumerated()), id: \.element.key) { index, option in
                    optionButton(
                        current,
                        question: question,
                        option: option,
                        displayLabel: displayLabel(index)
                    )
                }
            }

            if question.type == .multiple && !isRevealed(current, question: question) {
                Text("多选题：选好后点下方确认/提交。")
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
            }
        }
        .padding(isCompactWidth ? 14 : 18)
        .studyCard()
    }

    private func optionButton(
        _ current: QuizSessionState,
        question: QuizQuestion,
        option: QuizOption,
        displayLabel: String
    ) -> some View {
        let selected = (current.selections[question.id] ?? []).contains(option.key)
        let revealed = isRevealed(current, question: question)
        let isCorrect = question.correctAnswerSet.contains(option.key)
        let background: Color = {
            if revealed && isCorrect { return Color.green.opacity(0.16) }
            if revealed && selected && !isCorrect { return Color.red.opacity(0.14) }
            if selected { return AppTheme.blue.opacity(0.14) }
            return AppTheme.pageBackground
        }()
        let border: Color = {
            if revealed && isCorrect { return .green }
            if revealed && selected && !isCorrect { return .red }
            if selected { return AppTheme.blue }
            return AppTheme.divider
        }()

        return Button {
            toggleOption(question: question, key: option.key)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Text(displayLabel)
                    .appFont(16, .bold)
                    .foregroundColor(selected || (revealed && isCorrect) ? .white : AppTheme.blue)
                    .frame(width: 34, height: 34)
                    .background(selected || (revealed && isCorrect) ? AppTheme.blue : AppTheme.noteBackground)
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 8) {
                    if !option.text.isEmpty {
                        Text(option.text)
                            .appFont(16, .medium)
                            .foregroundColor(.primary)
                            .lineSpacing(5)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let imageURL = option.imageURL, let url = URL(string: imageURL) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().scaledToFit()
                            case .failure:
                                Label("选项图片加载失败", systemImage: "photo")
                                    .appFont(14, .medium)
                                    .foregroundColor(AppTheme.deepSecondaryText)
                            default:
                                ProgressView()
                            }
                        }
                        .frame(maxHeight: 180)
                        .cornerRadius(10)
                    }
                }
                Spacer()
                if revealed && isCorrect {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                } else if revealed && selected {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.red)
                } else if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(AppTheme.blue)
                }
            }
            .padding(isCompactWidth ? 12 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(border, lineWidth: selected || revealed ? 2 : 1)
            )
            .cornerRadius(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(revealed || current.finished)
        .accessibilityIdentifier("quiz.option.\(displayLabel)")
        .accessibilityLabel("选项 \(displayLabel)：\(option.text)")
    }

    private func explanationCard(_ current: QuizSessionState, question: QuizQuestion) -> some View {
        let selected = current.selections[question.id] ?? []
        let correct = question.isCorrect(selected: selected)
        return VStack(alignment: .leading, spacing: 10) {
            Label(
                correct ? "回答正确" : "回答错误",
                systemImage: correct ? "checkmark.circle.fill" : "xmark.circle.fill"
            )
            .appFont(17, .bold)
            .foregroundColor(correct ? .green : .red)
            .accessibilityIdentifier("quiz.result")

            Text("正确答案：\(correctDisplayLabels(current, question: question))")
                .appFont(15, .bold)
                .foregroundColor(.primary)

            Text(question.explanation.isEmpty ? "暂无解析。" : question.explanation)
                .appFont(15, .medium)
                .foregroundColor(.primary)
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("quiz.explanation")

            let meta = metaText(question)
            if !meta.isEmpty {
                Text(meta)
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
                    .lineSpacing(4)
            }
            if !question.knowledgeTags.isEmpty {
                Text("知识点：\(question.knowledgeTags.joined(separator: "、"))")
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
            }
            // 一题多处标记反向显示（第 7 项）：主考点 + 次考点，
            // 点任一考点跳回对应卡片；无映射 / 标识开关关时不显示。
            QuestionKnowledgeRefsView(questionId: question.id,
                                      accessibilityPrefix: "quiz")
            let flags = question.qualityFlags.filter { $0 != "sample" }
            if !flags.isEmpty {
                Text("质量标记：\(flags.joined(separator: "、"))")
                    .appFont(13, .medium)
                    .foregroundColor(.orange)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(correct ? Color.green.opacity(0.10) : Color.red.opacity(0.08))
        .cornerRadius(16)
    }

    /// 底部四按钮：上一题 / 主按钮（确认·提交）/ 跳过 / 下一题。
    /// compact 宽度（iPhone 竖屏）走短标签（上题/确认/下题）+ 跳过
    /// 图标化（固定 44pt 窄钮），其余三钮等宽分剩余空间；全部文字
    /// 单行 + 可缩小，特大字号下不竖排、不撑高底栏。无障碍标签与
    /// identifier 保持全称不变（quiz.previous/confirm/skip/next 等）。
    private func bottomBar(_ current: QuizSessionState, question: QuizQuestion) -> some View {
        HStack(spacing: isCompactWidth ? 8 : 10) {
            Button {
                move(to: current.index - 1)
            } label: {
                bottomBarLabel(isCompactWidth ? "上题" : "上一题",
                               systemImage: "chevron.left")
            }
            .buttonStyle(.bordered)
            .disabled(current.index == 0)
            .accessibilityIdentifier("quiz.previous")
            .accessibilityLabel("上一题")

            primaryButton(current, question: question)

            Button {
                skipQuestion(question: question)
            } label: {
                if isCompactWidth {
                    Image(systemName: "forward.fill")
                        .appFont(15, .semibold)
                        .frame(width: 44)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "forward.fill")
                        Text("跳过")
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .appFont(15, .semibold)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 4)
                }
            }
            .buttonStyle(.bordered)
            .disabled(current.finished || current.submitted)
            .accessibilityIdentifier("quiz.skip")
            .accessibilityLabel("跳过")

            Button {
                move(to: current.index + 1)
            } label: {
                bottomBarLabel(isCompactWidth ? "下题" : "下一题",
                               systemImage: "chevron.right", iconTrailing: true)
            }
            .buttonStyle(.bordered)
            .disabled(current.index >= current.questionIds.count - 1)
            .accessibilityIdentifier("quiz.next")
            .accessibilityLabel("下一题")
        }
        .padding(.horizontal, isCompactWidth ? 12 : 16)
        .padding(.vertical, isCompactWidth ? 8 : 10)
        .background(AppTheme.cardBackground)
        .overlay(alignment: .top) {
            Rectangle().fill(AppTheme.divider).frame(height: 0.5)
        }
    }

    /// 底栏按钮标签（图标 + 单行文字）：等宽撑满分配到的宽度，
    /// 文字只许单行缩小、不许换行竖排。
    private func bottomBarLabel(_ title: String, systemImage: String,
                                iconTrailing: Bool = false) -> some View {
        HStack(spacing: 4) {
            if !iconTrailing {
                Image(systemName: systemImage)
            }
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .allowsTightening(true)
            if iconTrailing {
                Image(systemName: systemImage)
            }
        }
        .appFont(isCompactWidth ? 14 : 15, .semibold)
        .frame(maxWidth: .infinity)
        .padding(.vertical, isCompactWidth ? 10 : 12)
        .contentShape(Rectangle())
    }

    /// 主按钮标签（纯文字）：同底栏口径，单行可缩小、等宽。
    private func primaryButtonLabel(_ title: String) -> some View {
        Text(title)
            .appFont(isCompactWidth ? 15 : 16, .bold)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .allowsTightening(true)
            .frame(maxWidth: .infinity)
            .padding(.vertical, isCompactWidth ? 10 : 12)
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private func primaryButton(_ current: QuizSessionState, question: QuizQuestion) -> some View {
        if current.mode == .practice {
            if isRevealed(current, question: question) {
                let isLast = current.index >= current.questionIds.count - 1
                Button {
                    if isLast {
                        mutateSession { $0.finished = true }
                    } else {
                        move(to: current.index + 1)
                    }
                } label: {
                    primaryButtonLabel(isLast
                        ? (isCompactWidth ? "完成" : "完成本组")
                        : (isCompactWidth ? "下题" : "下一题"))
                }
                .buttonStyle(.borderedProminent)
                .disabled(current.finished)
                .accessibilityIdentifier("quiz.primary")
                .accessibilityLabel(isLast ? "完成本组" : "下一题")
            } else {
                Button {
                    confirmPractice(question: question)
                } label: {
                    primaryButtonLabel(isCompactWidth ? "确认" : "确认答案")
                }
                .buttonStyle(.borderedProminent)
                .disabled((current.selections[question.id] ?? []).isEmpty)
                .accessibilityIdentifier("quiz.confirm")
                .accessibilityLabel("确认答案")
            }
        } else {
            Button {
                let unanswered = current.questionIds.filter {
                    (current.selections[$0] ?? []).isEmpty
                }.count
                if unanswered > 0 {
                    showSubmitConfirm = true
                } else {
                    submitExam()
                }
            } label: {
                primaryButtonLabel(current.submitted ? "已提交"
                                   : (current.sessionKind == "mock" ? "交卷" : "提交"))
            }
            .buttonStyle(.borderedProminent)
            .disabled(current.submitted)
            .accessibilityIdentifier("quiz.submit")
            .accessibilityLabel(current.submitted ? "已提交"
                                : (current.sessionKind == "mock" ? "交卷" : "提交"))
        }
    }

    private func answerCard(_ current: QuizSessionState) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        legend(color: AppTheme.blue, title: "已答")
                        legend(color: .green, title: "答对")
                        legend(color: .red, title: "答错")
                        legend(color: AppTheme.divider, title: "未答")
                        Label("标记", systemImage: "flag.fill")
                            .appFont(13, .medium)
                            .foregroundColor(.orange)
                        Label("跳过", systemImage: "forward.fill")
                            .appFont(13, .medium)
                            .foregroundColor(AppTheme.deepSecondaryText)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 12)], spacing: 12) {
                        ForEach(Array(current.questionIds.enumerated()), id: \.element) { index, questionId in
                            Button {
                                move(to: index)
                                showAnswerCard = false
                            } label: {
                                Text("\(index + 1)")
                                    .appFont(16, .bold)
                                    .foregroundColor(answerCardTextColor(current, index: index, questionId: questionId))
                                    .frame(width: 52, height: 52)
                                    .background(answerCardBackground(current, index: index, questionId: questionId))
                                    .overlay(
                                        Circle().stroke(
                                            index == current.index ? AppTheme.blue : AppTheme.divider,
                                            lineWidth: index == current.index ? 3 : 1
                                        )
                                    )
                                    .clipShape(Circle())
                                    .overlay(alignment: .topTrailing) {
                                        if (current.markedIds ?? []).contains(questionId) {
                                            Image(systemName: "flag.fill")
                                                .appFont(11, .bold)
                                                .foregroundColor(.orange)
                                                .offset(x: 3, y: -3)
                                        }
                                    }
                                    .overlay(alignment: .bottomTrailing) {
                                        if (current.skippedIds ?? []).contains(questionId),
                                           (current.selections[questionId] ?? []).isEmpty {
                                            Image(systemName: "forward.fill")
                                                .appFont(10, .bold)
                                                .foregroundColor(AppTheme.deepSecondaryText)
                                                .offset(x: 3, y: 3)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("quiz.answerCard.\(index + 1)")
                            .accessibilityLabel(answerCardLabel(current, index: index, questionId: questionId))
                        }
                    }
                }
                .padding(18)
            }
            .background(AppTheme.pageBackground.ignoresSafeArea())
            .navigationTitle("答题卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showAnswerCard = false }
                }
            }
        }
    }

    private func legend(color: Color, title: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 12, height: 12)
            Text(title)
                .appFont(13, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
        }
    }

    // MARK: 状态计算与操作

    private func currentQuestion(_ current: QuizSessionState) -> QuizQuestion? {
        guard current.questionIds.indices.contains(current.index) else { return nil }
        return store.question(id: current.questionIds[current.index])
    }

    private func isRevealed(_ current: QuizSessionState, question: QuizQuestion) -> Bool {
        if current.mode == .exam { return current.submitted }
        return current.revealedIds.contains(question.id)
    }

    private func displayOptions(_ current: QuizSessionState, question: QuizQuestion) -> [QuizOption] {
        let order = current.optionOrders[question.id] ?? question.options.map(\.key)
        let byKey = Dictionary(uniqueKeysWithValues: question.options.map { ($0.key, $0) })
        let ordered = order.compactMap { byKey[$0] }
        return ordered.count == question.options.count ? ordered : question.options
    }

    private func displayLabel(_ index: Int) -> String {
        let labels = ["A", "B", "C", "D", "E", "F", "G", "H"]
        return labels.indices.contains(index) ? labels[index] : "\(index + 1)"
    }

    private func correctDisplayLabels(_ current: QuizSessionState, question: QuizQuestion) -> String {
        let options = displayOptions(current, question: question)
        let labels = options.enumerated().compactMap { index, option in
            question.correctAnswerSet.contains(option.key) ? displayLabel(index) : nil
        }
        return labels.joined(separator: "、")
    }

    private func toggleOption(question: QuizQuestion, key: String) {
        guard let current = session, !isRevealed(current, question: question), !current.finished else {
            return
        }
        mutateSession { state in
            var selected = state.selections[question.id] ?? []
            if question.type == .multiple {
                if selected.contains(key) {
                    selected.removeAll { $0 == key }
                } else {
                    selected.append(key)
                }
            } else {
                selected = [key]
            }
            state.selections[question.id] = selected
            if !selected.isEmpty {
                state.skippedIds = (state.skippedIds ?? []).filter { $0 != question.id }
            }
        }
        // v2.8.5：提交模式（未判分前）单选/判断点选后自动切下一题——
        // 先记答案（上面的 selections 更新）再切题，切题走 move 驱动
        // TabView 分页 selection，动画由系统分页负责，不加延时 hack。
        // 练习模式保持手动切题（解析留给用户看），多选题不变；
        // 每次点选都触发（含回头改答案），已是最后一题不切。
        if current.mode == .exam, question.type != .multiple,
           let answeredIndex = current.questionIds.firstIndex(of: question.id),
           answeredIndex < current.questionIds.count - 1 {
            move(to: answeredIndex + 1)
        }
    }

    private func confirmPractice(question: QuizQuestion) {
        guard let current = session else { return }
        let selected = current.selections[question.id] ?? []
        guard !selected.isEmpty, !current.revealedIds.contains(question.id) else { return }
        store.recordAnswer(
            question: question,
            selected: selected,
            shuffledRetry: current.filter == .wrong
        )
        mutateSession { state in
            if !state.revealedIds.contains(question.id) {
                state.revealedIds.append(question.id)
            }
            state.skippedIds = (state.skippedIds ?? []).filter { $0 != question.id }
        }
    }

    private func submitExam() {
        guard let current = session, !current.submitted else { return }
        for questionId in current.questionIds {
            guard let question = store.question(id: questionId) else { continue }
            store.recordAnswer(
                question: question,
                selected: current.selections[questionId] ?? [],
                shuffledRetry: current.filter == .wrong
            )
        }
        mutateSession { state in
            state.submitted = true
            state.finished = true
            state.revealedIds = state.questionIds
        }
        if current.sessionKind == "mock", let submittedSession = session {
            mockReport = store.finalizeMock(
                session: submittedSession,
                chapterLabels: custom?.chapterLabels ?? [:])
        } else if current.sessionKind == "chapterRandom",
                  let submittedSession = session {
            mockReport = store.finalizeChapterRandom(
                session: submittedSession,
                chapterLabels: custom?.chapterLabels ?? [:],
                knowledgeTitles: custom?.knowledgeTitles ?? [:])
        }
    }

    /// 模考到时自动交卷（倒计时归零或离开后回来已超时都走这里）。
    private func checkMockDeadline() {
        guard let current = session,
              current.sessionKind == "mock",
              !current.submitted,
              let deadline = current.deadline,
              Date() >= deadline else { return }
        submitExam()
    }

    private func toggleMark(questionId: String) {
        mutateSession { state in
            var marked = state.markedIds ?? []
            if marked.contains(questionId) {
                marked.removeAll { $0 == questionId }
            } else {
                marked.append(questionId)
            }
            state.markedIds = marked
        }
    }

    /// 跳过：未作答记为已跳过并去下一题；最后一题跳过打开答题卡。
    private func skipQuestion(question: QuizQuestion) {
        guard let current = session, !current.finished, !current.submitted else { return }
        if (current.selections[question.id] ?? []).isEmpty,
           !isRevealed(current, question: question) {
            mutateSession { state in
                var skipped = state.skippedIds ?? []
                if !skipped.contains(question.id) {
                    skipped.append(question.id)
                }
                state.skippedIds = skipped
            }
        }
        if current.index < current.questionIds.count - 1 {
            move(to: current.index + 1)
        } else {
            showAnswerCard = true
        }
    }

    private func answerCardLabel(_ current: QuizSessionState, index: Int, questionId: String) -> String {
        var parts = ["第 \(index + 1) 题"]
        if index == current.index { parts.append("当前") }
        if let question = store.question(id: questionId),
           isRevealed(current, question: question) {
            parts.append(question.isCorrect(selected: current.selections[questionId] ?? [])
                ? "答对" : "答错")
        } else if !(current.selections[questionId] ?? []).isEmpty {
            parts.append("已答")
        } else if (current.skippedIds ?? []).contains(questionId) {
            parts.append("已跳过")
        } else {
            parts.append("未答")
        }
        if (current.markedIds ?? []).contains(questionId) {
            parts.append("已标记待复查")
        }
        return parts.joined(separator: "，")
    }

    private func move(to index: Int) {
        mutateSession { state in
            guard !state.questionIds.isEmpty else { return }
            state.index = min(max(index, 0), state.questionIds.count - 1)
        }
    }


    private func mutateSession(_ change: (inout QuizSessionState) -> Void) {
        guard var state = session else { return }
        change(&state)
        session = state
        store.updateSession(state)
    }

    private func answerCardBackground(_ current: QuizSessionState, index: Int, questionId: String) -> Color {
        guard let question = store.question(id: questionId) else { return AppTheme.cardBackground }
        let selected = current.selections[questionId] ?? []
        if isRevealed(current, question: question) {
            return question.isCorrect(selected: selected)
                ? Color.green.opacity(0.18)
                : Color.red.opacity(0.16)
        }
        if !selected.isEmpty {
            return AppTheme.blue.opacity(0.16)
        }
        if (current.skippedIds ?? []).contains(questionId) {
            return AppTheme.divider.opacity(0.55)
        }
        return AppTheme.cardBackground
    }

    private func answerCardTextColor(_ current: QuizSessionState, index: Int, questionId: String) -> Color {
        guard let question = store.question(id: questionId) else { return .primary }
        let selected = current.selections[questionId] ?? []
        if isRevealed(current, question: question) {
            return question.isCorrect(selected: selected) ? .green : .red
        }
        return !selected.isEmpty ? AppTheme.blue : .primary
    }

    private func metaText(_ question: QuizQuestion) -> String {
        var parts: [String] = []
        if let source = question.source, !source.isEmpty { parts.append(source) }
        if let year = question.year { parts.append("\(year)年") }
        if let originalChapter = question.originalChapter, !originalChapter.isEmpty {
            parts.append("原章节：\(originalChapter)")
        }
        if let page = question.originalPage { parts.append("原页码：\(page)") }
        return parts.joined(separator: " · ")
    }

    private func percentText(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "\(Int((value * 100).rounded()))%"
    }
}
