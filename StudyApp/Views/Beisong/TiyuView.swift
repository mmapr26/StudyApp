import SwiftUI
import UniformTypeIdentifiers

// MARK: - 学科体育页（原生）：21 科 / 116 子章节 / 1830 卡

struct TiyuView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings

    @State private var searchText = ""
    @State private var selectedSubjectName: String?
    /// v2.7.0：学科目录编辑器
    @State private var showDirEditor = false
    /// v2.7.1：iPad 侧栏收起态（自绘停靠侧栏，不再用 NavigationSplitView 的浮层侧栏）
    @AppStorage("tiyu.sidebarCollapsed") private var sidebarCollapsed = false
    /// 目录细分（v2.3.2）：学科展开态本机记忆，下次打开还在
    @AppStorage("tiyu.expandedSubjects") private var expandedSubjectsData = "[]"
    /// 目录小节跳转：点小节后右侧直接显示该小节卡片；nil = 显示小节列表
    @State private var selectedSubchapterName: String?
    /// 搜索结果点选（编程式导航，见 searchResults；iOS 16 要用 isPresented 版，
    /// navigationDestination(item:) 要 iOS 17）
    @State private var selectedSearchCard: TiyuSearchDestination?
    @State private var showSearchCard = false
    /// iPhone 编程式导航目标（iOS 16 用 isPresented 版，见搜索同款）
    @State private var navTiyu: TiyuNavTarget?
    @State private var showNavTiyu = false

    /// 只按设备分栏（v2.1.0）：iPhone Pro Max 横屏误进分栏会露黑空 pane，见教基页同款修复。
    private var isPad: Bool { DeviceInfo.isPad }
    private var searching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    private var subjects: [TiyuSubject] {
        contentStore.content?.tiyu.subjects ?? []
    }

    private func cards(of subjectName: String) -> [TiyuCard] {
        contentStore.content?.tiyu.cards.filter { $0.subject == subjectName } ?? []
    }

    /// 重点科目红 ★：主观题 ★★★（stars>=3）满 15 条的科目，和网页一致（7 科）；
    /// v2.8.4 起在 subjectRow 内用已取的 cards 直接算（见 subjectRow 的 hot）。

    var body: some View {
        Group {
            if isPad {
                // 分栏显式分宽（同教基）：目录栏按窗口宽算、内容栏
                // 只占剩余宽，两栏各自裁剪，打开内容不互相压住。
                GeometryReader { geo in
                    let sidebarWidth = DirectoryLayout.sidebarWidth(windowWidth: geo.size.width,
                                                                    collapsed: sidebarCollapsed)
                    HStack(spacing: 0) {
                        Group {
                            if sidebarCollapsed {
                                collapsedRail
                            } else {
                                sidebar(width: sidebarWidth)
                            }
                        }
                        .directorySidebarPane(identifier: "tiyu.sidebar", width: sidebarWidth)
                        Divider()
                        Group {
                    if let name = selectedSubjectName {
                        if name == "atlas-module" {
                            NavigationStack {
                                AtlasWebViewScreen()
                            }
                        } else if name == "anatomy-module" {
                            NavigationStack {
                                AnatomyWebViewScreen()
                            }
                        } else if name == "exercise-page" {
                            NavigationStack {
                                ExerciseWebViewScreen()
                            }
                        } else if name == "mindmap-units" {
                            NavigationStack {
                                MindmapUnitsView()
                            }
                        } else if let subject = subjects.first(where: { $0.name == name }) {
                            NavigationStack {
                                if let sub = selectedSubchapterName,
                                   subject.subchapters.contains(where: { $0.name == sub }) {
                                    TiyuSubchapterCardsView(subject: subject, subchapterName: sub)
                                } else {
                                    TiyuSubjectView(subject: subject)
                                }
                            }
                            // 目录点选总回到对应列表（不留在之前钻进去的卡片详情里）
                            .id("tiyu-detail-\(subject.name)-\(selectedSubchapterName ?? "")")
                        } else {
                            // v2.1.0：空详情整块铺满底色 + 居中占位，不再露黑底
                            VStack(spacing: 12) {
                                Image(systemName: "sportscourt.fill")
                                    .appFont(40)
                                    .foregroundColor(AppTheme.secondaryText)
                                Text("请在左侧选择科目")
                                    .appFont(15, .medium)
                                    .foregroundColor(AppTheme.secondaryText)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(AppTheme.pageBackground)
                        }
                    } else {
                        // v2.1.0：空详情整块铺满底色 + 居中占位，不再露黑底
                        VStack(spacing: 12) {
                            Image(systemName: "sportscourt.fill")
                                .appFont(40)
                                .foregroundColor(AppTheme.secondaryText)
                            Text("请在左侧选择科目")
                                .appFont(15, .medium)
                                .foregroundColor(AppTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(AppTheme.pageBackground)
                    }
                        }
                        .directoryDetailPane(identifier: "tiyu.detail",
                                             width: geo.size.width - sidebarWidth - 1)
                    }
                }
            } else {
                NavigationStack {
                    subjectList
                        .navigationTitle("学科体育")
                        .navigationBarTitleDisplayMode(.inline)
                        .searchable(text: $searchText, prompt: "搜卡片标题或正文")
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                FontSettingsButton()
                            }
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("编辑目录") { showDirEditor = true }
                            }
                        }
                }
            }
        }
        .sheet(isPresented: $showDirEditor) {
            TiyuDirectoryEditorView()
        }
        // P2-12 预热：体育 Tab 生命周期内在层级底部挂 1pt 不可见宿主，
        // 空闲时预创建 3D WebView 并预加载（必须在真实窗口层级里，离窗会停摆；
        // 详见 AnatomyWebView.swift 的 AnatomySession 注释）。
        .background(alignment: .bottomLeading) {
            AnatomyPrewarmHost()
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)
        }
    }

    // v2.8.4：同教基侧栏——去掉 NavigationStack + searchable 的顶部占位空白，
    // 改自绘顶部行 + 内嵌搜索框，目录从顶部排布；搜索点选改为右侧详情切到
    // 该卡所在子章节。
    private func sidebar(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            sidebarHeader(width: width)
            sidebarSearchField
            if !searching {
                // 「对比」目录入口：搜索框下方、学科列表上方（已保存对比，与教基共用）。
                // 连续排布：与搜索框同边距、同间距，底部细分隔线与学科列表分开。
                SavedComparesEntry()
                    .padding(.horizontal, DirectoryLayout.horizontal)
                    .padding(.top, DirectoryLayout.segmentSpacing)
                    .padding(.bottom, DirectoryLayout.segmentSpacing)
                    .overlay(alignment: .bottom) {
                        Divider().padding(.leading, DirectoryLayout.horizontal)
                    }
            }
            // spacing=0 连续栈（同教基）：不吃 List 系统段间距。
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
            if searching {
                sidebarSearchResults
            } else {
                ForEach(subjects) { subject in
                    subjectDirectoryRow(subject)
                }
                // v2.6.0：体育思维导图 55 单元（独立入口，不并入 21 学科）
                Section(header: DirectorySectionHeader(title: "思维导图")) {
                    // Button 直接驱动选中态（与教基附录行同款）。
                    Button { selectedSubjectName = "mindmap-units" } label: {
                        Label("体育思维导图 · 55单元", systemImage: "list.bullet.indent")
                            .appFont(15, .medium)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .directoryRow(selected: selectedSubjectName == "mindmap-units")
                }
                // 人体图谱恢复（用户 2026-12-13 要求）：旧版入口原样回到
                // 学科体育目录——「三维图谱」分组 +「人体图谱」person.fill
                // （v2.9.0 移除前的位置与名称），与下方 3D 解剖入口并列。
                Section(header: DirectorySectionHeader(title: "三维图谱")) {
                    Button { selectedSubjectName = "atlas-module" } label: {
                        Label("人体图谱", systemImage: "person.fill")
                            .appFont(15, .medium)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .directoryRow(selected: selectedSubjectName == "atlas-module")
                }
                // v2.10.0：3D 解剖与训练（anatomy-training-module 离线集成，
                // 单入口全屏 WebView；分组名不用旧「三维图谱」——v2.9.0 移除
                // 验证用例断言该字符串不存在且不许改，两边都要绿）
                Section(header: DirectorySectionHeader(title: "3D 解剖")) {
                    // 训练动作独立页：881 条按人体结构分类（同一模块第二入口
                    // exercises.html）；入口编排：人体图谱、训练动作在前，
                    // 旧「3D 解剖与训练」保留不删。
                    Button { selectedSubjectName = "exercise-page" } label: {
                        Label("训练动作", systemImage: "dumbbell.fill")
                            .appFont(15, .medium)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .directoryRow(selected: selectedSubjectName == "exercise-page")
                    Button { selectedSubjectName = "anatomy-module" } label: {
                        Label("3D 解剖与训练", systemImage: "cube.transparent.fill")
                            .appFont(15, .medium)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .directoryRow(selected: selectedSubjectName == "anatomy-module")
                }

            }
                }
            }
            .directoryScrollStyle()
            .appTextColor()
            .accessibilityIdentifier("tiyu.subjectList")
            }
            .frame(width: width)
            .background(AppTheme.cardBackground)
    }

    /// 侧栏内嵌搜索框（代 searchable）：与列表共用 searchText 状态。
    private var sidebarSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .appFont(13, .semibold)
                .foregroundColor(AppTheme.secondaryText)
            TextField("搜卡片标题或正文", text: $searchText)
                .appFont(14, .medium)
                .accessibilityIdentifier("tiyu.sidebarSearch")
            if searching {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .appFont(14, .semibold)
                        .foregroundColor(AppTheme.secondaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(AppTheme.noteBackground)
        .cornerRadius(8)
        .padding(.horizontal, DirectoryLayout.horizontal)
    }

    /// 侧栏搜索结果：点选后右侧详情切到该卡所在学科/子章节。
    private var sidebarSearchResults: some View {
        let groups = searchTiyu(searchText)
        return Group {
            if groups.isEmpty {
                Text("没有找到相关卡片")
                    .appFont(15, .medium)
                    .foregroundColor(AppTheme.secondaryText)
                    .directoryRow()
            } else {
                ForEach(groups) { group in
                    SearchHitGroupRow(group: group, chipLabel: { occ in
                        occ.locationId
                    }, onSelect: { occ in
                        contentStore.ensureFullContent()
                        if let card = contentStore.tiyuCard(id: occ.cardId) {
                            selectedSubjectName = card.subject
                            selectedSubchapterName = card.subchapter
                        }
                    }, compareRef: CompareItemRef(kind: .tiyu, cardId: group.best.cardId,
                                                  title: group.best.title, stars: group.best.stars))
                }
            }
        }
    }

    /// 侧栏顶部行：收起按钮 + 编辑目录（v2.7.1 自绘布局后工具栏不再有宿主，放这里）。
    private func sidebarHeader(width: CGFloat) -> some View {
        HStack(spacing: 10) {
            Button {
                sidebarCollapsed = true
            } label: {
                Image(systemName: "sidebar.leading")
            }
            .accessibilityLabel("收起目录")
            Spacer()
            FontSettingsButton()
            Button("编辑目录") { showDirEditor = true }
                .appFont(14, .semibold)
                .accessibilityLabel("体育编辑目录")
        }
        .padding(.horizontal, DirectoryLayout.horizontal)
        .padding(.top, 2)
        .padding(.bottom, DirectoryLayout.segmentSpacing)
        .frame(width: width)
    }

    /// 侧栏收起后留的窄条：展开 + 编辑目录。
    private var collapsedRail: some View {
        VStack(spacing: 16) {
            Button {
                sidebarCollapsed = false
            } label: {
                Image(systemName: "sidebar.leading")
            }
            .accessibilityLabel("展开目录")
            Button {
                showDirEditor = true
            } label: {
                Image(systemName: "square.and.pencil")
            }
            .accessibilityLabel("体育编辑目录")
            FontSettingsButton()
            Spacer()
        }
        .padding(.top, 6)
        .frame(width: DirectoryLayout.collapsedRailWidth)
        .background(AppTheme.cardBackground)
    }

    private var subjectList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
            if searching {
                searchResults
            } else {
                // 「对比」目录入口：学科列表上方（已保存对比，与教基共用）
                SavedComparesEntry()
                    .directoryRow()
                ForEach(subjects) { subject in
                    subjectDirectoryRow(subject)
                }
                // v2.6.0：体育思维导图 55 单元（独立入口，不并入 21 学科）
                Section(header: DirectorySectionHeader(title: "思维导图")) {
                    NavigationLink(destination: MindmapUnitsView()) {
                        HStack(spacing: 6) {
                            Label("体育思维导图 · 55单元", systemImage: "list.bullet.indent")
                                .appFont(15, .medium)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .appFont(12, .semibold)
                                .foregroundColor(AppTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .directoryRow()
                }
                // 人体图谱恢复：旧版入口（理由同 iPad 侧栏）
                Section(header: DirectorySectionHeader(title: "三维图谱")) {
                    NavigationLink(destination: AtlasWebViewScreen()) {
                        HStack(spacing: 6) {
                            Label("人体图谱", systemImage: "person.fill")
                                .appFont(15, .medium)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .appFont(12, .semibold)
                                .foregroundColor(AppTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .directoryRow()
                }
                // v2.10.0：3D 解剖与训练（单入口，理由同 iPad 侧栏）
                Section(header: DirectorySectionHeader(title: "3D 解剖")) {
                    // 训练动作独立页（同 iPad 侧栏：图谱、训练动作在前，旧入口保留）
                    NavigationLink(destination: ExerciseWebViewScreen()) {
                        HStack(spacing: 6) {
                            Label("训练动作", systemImage: "dumbbell.fill")
                                .appFont(15, .medium)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .appFont(12, .semibold)
                                .foregroundColor(AppTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .directoryRow()
                    NavigationLink(destination: AnatomyWebViewScreen()) {
                        HStack(spacing: 6) {
                            Label("3D 解剖与训练", systemImage: "cube.transparent.fill")
                                .appFont(15, .medium)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .appFont(12, .semibold)
                                .foregroundColor(AppTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .directoryRow()
                }

            }
            }
        }
        .directoryScrollStyle()
        .appTextColor()
        .accessibilityIdentifier("tiyu.subjectList")
        .navigationDestination(isPresented: $showSearchCard) {
            if let dest = selectedSearchCard,
               let card = contentStore.tiyuCard(id: dest.cardId) {
                TiyuCardPagerView.pager(for: card, contentStore: contentStore, currentCardId: .constant(nil))
            }
        }
        .navigationDestination(isPresented: $showNavTiyu) {
            if let dest = navTiyu,
               let subject = subjects.first(where: { $0.name == dest.subjectName }) {
                if let sub = dest.subchapterName {
                    TiyuSubchapterCardsView(subject: subject, subchapterName: sub)
                } else {
                    TiyuSubjectView(subject: subject)
                }
            }
        }
    }

    // MARK: 目录细分（v2.3.2）
    //
    // 学科行可展开挂小节子行（教基目录同款做法：折叠开关只切换折叠，行点按才跳转；
    // 行里按钮都用 .plain，点按不被 List 的行选择吃掉）。
    // 只有多于 1 个小节的学科才给展开箭头（单小节 = 整科，展开没有意义）。

    private var expandedSubjectNames: Set<String> {
        Set((try? JSONDecoder().decode([String].self, from: Data(expandedSubjectsData.utf8))) ?? [])
    }

    private func toggleSubjectExpanded(_ name: String) {
        var s = expandedSubjectNames
        if s.contains(name) { s.remove(name) } else { s.insert(name) }
        expandedSubjectsData = String(data: (try? JSONEncoder().encode(Array(s))) ?? Data("[]".utf8), encoding: .utf8) ?? "[]"
    }

    /// 点学科名：进小节列表； iPhone 上走编程式导航推详情
    private func selectSubject(_ subject: TiyuSubject) {
        // P0-2 懒解析：点进学科才物化完整内容（目录本身走索引骨架）。
        contentStore.ensureFullContent()
        selectedSubjectName = subject.name
        selectedSubchapterName = nil
        navTiyu = TiyuNavTarget(subjectName: subject.name, subchapterName: nil)
        showNavTiyu = true
    }

    /// 点小节：直接进该小节的卡片列表
    private func selectSubchapter(subject: TiyuSubject, subchapter: TiyuSubchapter) {
        contentStore.ensureFullContent()
        selectedSubjectName = subject.name
        selectedSubchapterName = subchapter.name
        navTiyu = TiyuNavTarget(subjectName: subject.name, subchapterName: subchapter.name)
        showNavTiyu = true
    }

    private func subjectDirectoryRow(_ subject: TiyuSubject) -> some View {
        let subs = subject.subchapters
        let expandable = subs.count > 1
        let expanded = expandedSubjectNames.contains(subject.name)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                if expandable {
                    Button { toggleSubjectExpanded(subject.name) } label: {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .appFont(12, .semibold)
                            .foregroundColor(AppTheme.secondaryText)
                            .frame(width: 20, height: 22)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tiyu.subjectExpand.\(subject.name)")
                    .accessibilityLabel(expanded ? "收起小节" : "展开小节")
                } else {
                    Color.clear.frame(width: 20, height: 22)
                }
                Button { selectSubject(subject) } label: {
                    subjectRow(subject)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tiyu.subject.\(subject.name)")
            }
            if expanded {
                ForEach(subs) { sub in
                    subchapterDirectoryRow(subject: subject, subchapter: sub)
                }
            }
        }
        // 目录连续排布：同教基目录，统一行内边距/底色/细分隔线，选中学科浅蓝底
        .directoryRow(selected: selectedSubjectName == subject.name)
    }

    private func subchapterDirectoryRow(subject: TiyuSubject, subchapter: TiyuSubchapter) -> some View {
        let done = progressStore.checkedCount(in: subchapter.cardIds)
        let isCurrent = selectedSubjectName == subject.name && selectedSubchapterName == subchapter.name
        return Button { selectSubchapter(subject: subject, subchapter: subchapter) } label: {
            HStack(spacing: 6) {
                Text(subchapter.name)
                    .appFont(14, isCurrent ? .semibold : .medium)
                    .foregroundColor(isCurrent ? AppTheme.blue : display.textColor)
                    .lineLimit(1)
                Text("· \(subchapter.cardIds.count) 卡")
                    .appFont(12, .medium)
                    .foregroundColor(AppTheme.secondaryText)
                Spacer()
                Text("\(done)/\(subchapter.cardIds.count)")
                    .appFont(12, .semibold)
                    .foregroundColor(AppTheme.blue)
            }
            .padding(.leading, 28)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tiyu.subchapter.\(subject.name).\(subchapter.name)")
    }

    private func subjectRow(_ subject: TiyuSubject) -> some View {
        // v2.8.4 性能：热门判定直接用本行已取的 cards 算，不再重复整表 filter。
        let cards = cards(of: subject.name)
        let hot = cards.filter { $0.kind == "zg" && $0.stars >= 3 }.count >= 15
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                // v2.8.4：同教基目录行——名称独占一行，徽标挪到副行防挤窄竖排。
                // 紧凑化（2026-12-10，与教基目录同批）：字号与行距收紧，元素不变。
                Text(subject.name)
                    .appFont(15, .semibold)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Text("\(subject.subchapters.count) 节 · \(cards.count) 卡")
                        .appFont(12, .medium)
                        .foregroundColor(AppTheme.secondaryText)
                    if hot {
                        Text("★")
                            .appFont(12, .bold)
                            .foregroundColor(.red)
                    }
                    AutoFreqChapterBadge(chapterId: subject.name,
                                         accessibilityId: "autofreq.chapter.\(subject.name)",
                                         jumpTitle: subject.name)
                }
            }
            Spacer()
            Text("\(progressStore.checkedCount(in: cards.map { $0.id })) / \(cards.count)")
                .appFont(13, .semibold)
                .foregroundColor(AppTheme.blue)
        }
    }

    // MARK: 搜索（标题命中在前，星级 / 高频优先；同一题跨小节合并成一条挂小节标签；最多 30 组）

    private var searchResults: some View {
        let groups = searchTiyu(searchText)
        return Group {
            if groups.isEmpty {
                Text("没有找到相关卡片")
                    .appFont(15, .medium)
                    .foregroundColor(AppTheme.secondaryText)
                    .directoryRow()
            } else {
                ForEach(groups) { group in
                    SearchHitGroupRow(group: group, chipLabel: { occ in
                        occ.locationId
                    }, onSelect: { occ in
                        contentStore.ensureFullContent()
                        selectedSearchCard = TiyuSearchDestination(cardId: occ.cardId)
                        showSearchCard = true
                    }, compareRef: CompareItemRef(kind: .tiyu, cardId: group.best.cardId,
                                                  title: group.best.title, stars: group.best.stars))
                }
            }
        }
    }

    private func searchTiyu(_ query: String) -> [SearchHitGroup] {
        guard let content = contentStore.content else { return [] }
        let q = query.lowercased()
        var hits: [SearchHit] = []
        for card in content.tiyu.cards {
            let titleText = card.displayTitle
            let titleHit = titleText.lowercased().contains(q)
            let bodyHit = card.answer.lowercased().contains(q)
            guard titleHit || bodyHit else { continue }
            var snippet = ""
            if bodyHit, let range = card.answer.lowercased().range(of: q) {
                let start = card.answer.index(range.lowerBound, offsetBy: -20, limitedBy: card.answer.startIndex) ?? card.answer.startIndex
                let end = card.answer.index(range.upperBound, offsetBy: 40, limitedBy: card.answer.endIndex) ?? card.answer.endIndex
                snippet = String(card.answer[start..<end])
            }
            hits.append(SearchHit(cardId: card.id, locationId: card.subchapter, title: titleText,
                                  subtitle: "\(card.subject) · \(card.subchapter)",
                                  stars: card.stars, titleHit: titleHit, snippet: snippet,
                                  autoFreqKey: card.id))
        }
        hits.sort {
            if $0.titleHit != $1.titleHit { return $0.titleHit }
            if $0.stars != $1.stars { return $0.stars > $1.stars }
            return $0.title < $1.title
        }
        return groupSearchHits(hits)
    }
}

/// 搜索结果点选目标（编程式导航用：先存目标、再把 showSearchCard 置 true 推详情）。
struct TiyuSearchDestination {
    let cardId: String
}

/// 目录点选目标（v2.3.2 目录细分：学科名进小节列表，小节直接进该小节卡片）。
struct TiyuNavTarget {
    let subjectName: String
    let subchapterName: String?
}

// MARK: - 科目内子章节列表
///
/// v2.1.0：iPad 子章节也走卡片网格（设置里选了列表才回单列）；iPhone 永远单列列表。

struct TiyuSubjectView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    let subject: TiyuSubject
    /// v2.7.0：子章节目录编辑器
    @State private var showSubEditor = false

    private func cards(of subchapter: String) -> [TiyuCard] {
        contentStore.content?.tiyu.cards.filter { $0.subject == subject.name && $0.subchapter == subchapter } ?? []
    }

    /// v2.6.1：本学科对应的思维导图单元（双入口：学科页里也能进，独立入口保留）。
    private var mindmapUnits: [MindmapUnit] {
        MindmapUnitIndex.units(for: subject.name, in: contentStore.content?.mindmapUnits ?? [])
    }

    /// iPad 卡片网格（设置里选了列表才回单列）；iPhone 永远单列列表。
    private var useGrid: Bool { DeviceInfo.isPad && display.padLayout != .list }

    var body: some View {
        Group {
            if useGrid {
                GeometryReader { geo in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if !mindmapUnits.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("思维导图单元")
                                        .appFont(16, .semibold)
                                    ForEach(mindmapUnits) { unit in
                                        NavigationLink(destination: MindmapUnitDetailView(unit: unit)) {
                                            MindmapUnitRow(unit: unit)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(12)
                                                .studyCard()
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            LazyVGrid(columns: cardGridColumns(layout: display.padLayout, width: geo.size.width, spacing: 12), spacing: 12) {
                            ForEach(subject.subchapters) { sub in
                                let cards = cards(of: sub.name)
                                NavigationLink(destination: TiyuSubchapterCardsView(subject: subject, subchapterName: sub.name)) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(sub.name)
                                            .appFont(15, .semibold)
                                            .lineLimit(2)
                                        Text("\(cards.count) 卡")
                                            .appFont(12, .medium)
                                            .foregroundColor(AppTheme.secondaryText)
                                        Text("\(progressStore.checkedCount(in: cards.map { $0.id })) / \(cards.count) 已勾")
                                            .appFont(13, .semibold)
                                            .foregroundColor(AppTheme.blue)
                                    }
                                    .padding(display.density == .compact ? 10 : 14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .studyCard()
                                }
                                .buttonStyle(.plain)
                            }
                            }
                        }
                        .padding(16)
                    }
                    .background(AppTheme.pageBackground)
                    .appTextColor()
                }
            } else {
                List {
                    if !mindmapUnits.isEmpty {
                        Section("思维导图单元") {
                            ForEach(mindmapUnits) { unit in
                                NavigationLink(destination: MindmapUnitDetailView(unit: unit)) {
                                    MindmapUnitRow(unit: unit)
                                }
                            }
                        }
                    }
                    ForEach(subject.subchapters) { sub in
                        let cards = cards(of: sub.name)
                        NavigationLink(destination: TiyuSubchapterCardsView(subject: subject, subchapterName: sub.name)) {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sub.name)
                                        .appFont(15, .semibold)
                                    Text("\(cards.count) 卡")
                                        .appFont(12, .medium)
                                        .foregroundColor(AppTheme.secondaryText)
                                }
                                Spacer()
                                Text("\(progressStore.checkedCount(in: cards.map { $0.id })) / \(cards.count)")
                                    .appFont(13, .semibold)
                                    .foregroundColor(AppTheme.blue)
                            }
                        }
                    }
                }
                .pageListStyle()
                .appTextColor()
            }
        }
        .navigationTitle(subject.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showSubEditor = true
                } label: {
                    Image(systemName: "list.bullet.indent")
                }
                .accessibilityLabel("子章节编辑")
            }
        }
        .sheet(isPresented: $showSubEditor) {
            NavigationStack {
                TiyuSubchapterEditorView(
                    docId: contentStore.cloudSync.effectiveTiyuSubjects()
                        .first { $0.name == subject.name }?.docId
                        ?? TiyuFirestore.docId(forSubject: subject.name) ?? ""
                )
            }
        }
    }
}

// MARK: - 子章节内卡片（分 18考点 / 客观题 / 判断 / 问答）
///
/// v2.1.0：iPad 每组走卡片网格；TiyuCardRow 包一层卡片样式即可复用。

struct TiyuSubchapterCardsView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    let subject: TiyuSubject
    let subchapterName: String
    /// 当前在看的卡（详情页切卡后回列表时高亮 + 定位到这一行）
    @State private var currentCardId: String?
    /// 卡片拖拽态（长按拖动换位；@StateObject，见 CardDragSupport 注释）。
    @StateObject private var dragState = CardDragState()
    /// 同一视图只能挂一个 .sheet（两个 isPresented 会互相遮挡，添加表单打不开）；
    /// 用枚举二选一：加卡 / 登录。
    private enum ActiveSheet: Identifiable {
        case addCard
        case login
        var id: Self { self }
    }
    @State private var activeSheet: ActiveSheet?
    /// 编程式导航进卡片详情：行里有高频徽标 / 勾选等内层按钮，
    /// 不能用 NavigationLink 包整行（List 行合并无障碍子元素，
    /// 内层按钮 identifier 不暴露；普通 Button 包行则各自暴露）。
    @State private var navCardId: String?
    @State private var showNavCard = false

    private var cards: [TiyuCard] {
        contentStore.content?.tiyu.cards.filter { $0.subject == subject.name && $0.subchapter == subchapterName } ?? []
    }

    /// iPad 卡片网格（设置里选了列表才回单列）；iPhone 永远单列列表。
    private var useGrid: Bool { DeviceInfo.isPad && display.padLayout != .list }

    private func section(_ title: String, cards: [TiyuCard]) -> some View {
        Section(title) {
            ForEach(cards) { card in
                // 徽标/勾选/导航/拖拽把手并列独立（见 TiyuCardRow）；
                // 整行容器 + 整行 .onDrag 会吞徽标 identifier（CI 实测）。
                HStack(spacing: 8) {
                    TiyuCardRow(card: card, dragState: dragState) {
                        navCardId = card.id
                        showNavCard = true
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .appFont(12, .semibold)
                        .foregroundColor(AppTheme.secondaryText)
                        .accessibilityHidden(true)
                }
                .listRowBackground(dragState.dropTargetCardId == card.id ? AppTheme.blue.opacity(0.20) : (currentCardId == card.id ? AppTheme.blue.opacity(0.10) : Color.clear))
                .onDrop(of: [.text], delegate: CardDropDelegate(targetId: card.id, dragState: dragState) { dragged, target in
                    commitTiyuMove(draggedId: dragged, targetId: target, subject: subject.name, subchapter: subchapterName, cards: self.cards, cloudSync: contentStore.cloudSync, dragState: dragState)
                })
            }
        }
    }

    private func gridSection(_ title: String, cards: [TiyuCard], width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .appFont(14, .bold)
                .foregroundColor(AppTheme.secondaryText)
            LazyVGrid(columns: cardGridColumns(layout: display.padLayout, width: width, spacing: 12), spacing: 12) {
                ForEach(cards) { card in
                    // 同列表行：徽标/导航/把手并列独立，徽标可达。
                    TiyuCardRow(card: card, dragState: dragState) {
                        navCardId = card.id
                        showNavCard = true
                    }
                            .padding(display.density == .compact ? 10 : 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .studyCard()
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(AppTheme.blue, lineWidth: currentCardId == card.id ? 2 : 0)
                            )
                    .id(card.id)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(AppTheme.blue, lineWidth: dragState.dropTargetCardId == card.id ? 2 : 0)
                    )
                    .onDrop(of: [.text], delegate: CardDropDelegate(targetId: card.id, dragState: dragState) { dragged, target in
                        commitTiyuMove(draggedId: dragged, targetId: target, subject: subject.name, subchapter: subchapterName, cards: self.cards, cloudSync: contentStore.cloudSync, dragState: dragState)
                    })
                }
            }
        }
    }

    var body: some View {
        let k18 = cards.filter { $0.kind == "k18" }
        let obj = cards.filter { $0.kind == "tk_obj" }
        let jdg = cards.filter { $0.kind == "pd" || $0.kind == "tk_jdg" }
        let qa = cards.filter { $0.kind == "zg" || $0.kind == "tk_qa" }
        return Group {
            if useGrid {
                GeometryReader { geo in
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                if !k18.isEmpty { gridSection("18考点速记 · 华图《考前30分》", cards: k18, width: geo.size.width) }
                                if !obj.isEmpty { gridSection("客观题", cards: obj, width: geo.size.width) }
                                if !jdg.isEmpty { gridSection("判断", cards: jdg, width: geo.size.width) }
                                if !qa.isEmpty { gridSection("问答", cards: qa, width: geo.size.width) }
                            }
                            .padding(16)
                        }
                        .background(AppTheme.pageBackground)
                        .appTextColor()
                        .onAppear {
                            if let id = currentCardId {
                                proxy.scrollTo(id, anchor: .center)
                            }
                        }
                    }
                }
            } else {
                List {
                    if !k18.isEmpty { section("18考点速记 · 华图《考前30分》", cards: k18) }
                    if !obj.isEmpty { section("客观题", cards: obj) }
                    if !jdg.isEmpty { section("判断", cards: jdg) }
                    if !qa.isEmpty { section("问答", cards: qa) }
                }
                .pageListStyle()
                .appTextColor()
            }
        }
        .navigationTitle(subchapterName)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showNavCard) {
            if let navCardId, let card = cards.first(where: { $0.id == navCardId }) {
                TiyuCardPagerView.pager(for: card, contentStore: contentStore, currentCardId: $currentCardId)
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                FontSettingsButton()
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    activeSheet = .addCard
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("添加卡片")
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .addCard:
                AddTiyuCardSheet(subject: subject.name, subchapter: subchapterName)
            case .login:
                LoginView(auth: contentStore.cloudSync.auth)
            }
        }
        .onChange(of: dragState.needsLogin) { needsLogin in
            if needsLogin {
                activeSheet = .login
                dragState.needsLogin = false
            }
        }
        .alert("拖动失败", isPresented: Binding(
            get: { dragState.errorMessage != nil },
            set: { if !$0 { dragState.errorMessage = nil } }
        )) {
            Button("好") { dragState.errorMessage = nil }
        } message: {
            Text(dragState.errorMessage ?? "")
        }
    }
}

struct TiyuCardRow: View {
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var overrides: CardOverridesStore
    @EnvironmentObject var display: DisplaySettings
    let card: TiyuCard
    @ObservedObject var dragState: CardDragState
    let onSelect: () -> Void

    var body: some View {
        // 徽标/勾选/导航/拖拽把手并列独立：整行容器 + 整行 .onDrag
        // 会吞徽标 identifier（教基 CI 三轮实测，体育同款结构）。
        HStack(spacing: 10) {
            CheckButton(checked: progressStore.isChecked(card.id)) {
                progressStore.toggle(card.id)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    StarBadge(stars: card.stars)
                    AutoFreqKnowledgeBadge(knowledgeId: card.id,
                                           accessibilityId: "autofreq.knowledge.\(card.id)",
                                           jumpTitle: card.displayTitle)
                    if card.kind == "k18" {
                        Text("18考点")
                            .appFont(12, .bold)
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AppTheme.blue)
                            .cornerRadius(6)
                    }
                    if overrides.hasAnnotation(card.id) {
                        Image(systemName: "pencil.circle.fill")
                            .appFont(13)
                            .foregroundColor(AppTheme.blue)
                            .accessibilityLabel("已标注")
                    }
                    Spacer()
                }
                Button(action: onSelect) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(card.displayTitle)
                            .appFont(15, .semibold)
                            .foregroundColor(display.textColor)
                            .multilineTextAlignment(.leading)
                        Text(overrides.effectivePreviewText(card))
                            .appFont(13, .medium)
                            .foregroundColor(AppTheme.secondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 8) {
                            Text(card.type)
                                .appFont(12, .medium)
                            if !card.freq.isEmpty {
                                Text(card.freq)
                                    .appFont(12, .medium)
                                    .foregroundColor(card.freq == "高频" ? .red : AppTheme.secondaryText)
                            }
                        }
                        .foregroundColor(AppTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tiyu.card.\(card.id)")
            }
            CardDragHandle(cardId: card.id, dragState: dragState)
            CompareToggleButton(ref: .tiyu(card))
        }
        .padding(.vertical, 2)
    }
}
