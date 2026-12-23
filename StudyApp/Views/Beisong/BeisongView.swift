import SwiftUI
import UniformTypeIdentifiers

// MARK: - 教基页（原生）：4 部分 / 32 章 / 628 卡 + 人物总表

struct BeisongView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings

    @State private var searchText = ""
    @State private var selectedChapterId: String?
    /// v2.7.0：章节目录编辑器
    @State private var showDirEditor = false
    /// v2.7.1：iPad 侧栏收起态（自绘停靠侧栏，不再用 NavigationSplitView 的浮层侧栏）
    @AppStorage("beisong.sidebarCollapsed") private var sidebarCollapsed = false
    /// v2.7.1：右侧显示人物总表（原先靠分栏的 NavigationLink 跳转，自绘布局后改状态驱动）
    @State private var showFigures = false
    @State private var showFiguresPhone = false
    @State private var selectedPart = "全部"
    /// 大类折叠态（点大类标题展开/收起该部分）
    @State private var collapsedParts: Set<String> = []
    /// 搜索结果点选（编程式导航，见 searchResults；iOS 16 要用 isPresented 版，
    /// navigationDestination(item:) 要 iOS 17）
    @State private var selectedSearchCard: BeisongSearchDestination?
    @State private var showSearchCard = false
    /// 目录细分（v2.3.2）：章展开态本机记忆，下次打开还在
    @AppStorage("beisong.expandedChapters") private var expandedChaptersData = "[]"
    /// 目录跳转目标：点板块后右侧章详情滚到该板块首卡；nil = 章顶
    @State private var jumpToCardId: String?
    @State private var jumpToken = 0
    /// iPhone 编程式导航目标（iOS 16 用 isPresented 版，见搜索同款）
    @State private var navChapter: BeisongChapterNavTarget?
    @State private var showNavChapter = false
    /// 人物分类目录共享状态：iPad 上目录放左栏人物条目之下，点目录行让右侧人物页跳转
    @StateObject private var figuresDirState = FiguresDirectoryState()

    /// 只按设备分栏（v2.1.0）：iPhone Pro Max 横屏是 regular 宽度，按 sizeClass 判会误进分栏、
    /// 详情空 pane 露一大块黑底——手机端大黑边的来源之一。
    private var isPad: Bool { DeviceInfo.isPad }

    private var parts: [BeisongPart] {
        contentStore.content?.beisong.parts ?? []
    }

    /// 选了某个部分时侧栏/列表只显示该部分；选「全部」才显示四部分
    private var visibleParts: [BeisongPart] {
        if selectedPart == "全部" { return parts }
        return parts.filter { $0.id == selectedPart }
    }

    private var chapters: [BeisongChapter] {
        let all = contentStore.content?.beisong.chapters ?? []
        if selectedPart == "全部" { return all }
        return all.filter { $0.part == selectedPart }
    }

    private var searching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        Group {
            if isPad {
                // 分栏显式分宽：目录栏按窗口宽算、内容栏只占剩余宽，
                // 两栏各自裁剪——打开内容时目录与内容不许互相压住
                // （原先详情无显式宽/裁剪，贪宽内容能画到目录上）。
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
                        .directorySidebarPane(identifier: "beisong.sidebar", width: sidebarWidth)
                        Divider()
                        Group {
                    if showFigures {
                        NavigationStack {
                            FiguresView().environmentObject(figuresDirState)
                        }
                    } else if let chapter = contentStore.beisongChapter(id: selectedChapterId ?? "") {
                        NavigationStack {
                            BeisongChapterCardsView(chapter: chapter, jumpToCardId: jumpToCardId, jumpToken: jumpToken)
                        }
                        // 目录点选总回到章列表（不留在之前钻进去的卡片详情里）
                        .id("beisong-detail-\(chapter.id)-\(jumpToken)")
                    } else {
                        // v2.1.0：空详情不再是光秃秃一行字贴在黑底上，整块铺满底色 + 居中占位
                        VStack(spacing: 12) {
                            Image(systemName: "book.closed.fill")
                                .appFont(40)
                                .foregroundColor(AppTheme.secondaryText)
                            Text("请在左侧选择章节")
                                .appFont(15, .medium)
                                .foregroundColor(AppTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(AppTheme.pageBackground)
                    }
                        }
                        .directoryDetailPane(identifier: "beisong.detail",
                                             width: geo.size.width - sidebarWidth - 1)
                    }
                }
            } else {
                NavigationStack {
                    chapterList
                        .navigationTitle("教基")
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
            BeisongDirectoryEditorView()
        }
        .onChange(of: selectedChapterId) { _ in
            if selectedChapterId != nil { showFigures = false }
        }
        .onAppear {
            // UI 测试直达人物总表（入口点按由肖像用例覆盖；对比用例在
            // 窗口化模拟器里滚侧栏点入口不稳定，见 v2.13.4 CI 记录）
            if ProcessInfo.processInfo.arguments.contains("-uitest-open-figures") {
                showFigures = true
                showFiguresPhone = true
            }
        }
    }

    // MARK: 侧栏 / 章节列表
    //
    // v2.2.0：筛选 chips 从 List 里挪出来（分段 Picker 放在带 selection 的 List 行里，
    // 点按会被 List 的行选择吃掉，点了没反应）；大类标题改成可点按的折叠按钮。

    // v2.8.4：侧栏不再套 NavigationStack。原先 NavigationStack + navigationTitle
    // + searchable 在 iPad 上给 340pt 窄栏留出一大片导航/搜索占位空白，把目录
    // 顶到屏幕三分之一处才开始（用户真机反馈）。改自绘：顶部行 + 内嵌搜索框 +
    // 列表从顶部直接排布；搜索结果点选改为右侧详情跳到该卡（原先是在窄栏里
    // 再推一层卡片页，又挤又绕）。
    private func sidebar(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            sidebarHeader(width: width)
            sidebarSearchField
            if !searching {
                // 「对比」目录入口：搜索框下方、章节列表上方（已保存对比）。
                // 连续排布：与搜索框/chips 同边距、同间距，不再是独立色块。
                SavedComparesEntry()
                    .padding(.horizontal, DirectoryLayout.horizontal)
                    .padding(.top, DirectoryLayout.segmentSpacing)
                partChips
            }
            // spacing=0 连续栈：间距全由 DirectoryLayout 决定，
            // 不再吃 List 的系统段间距/header 占位（目录中间空格根源）。
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                if searching {
                    sidebarSearchResults
                } else {
                    ForEach(visibleParts) { part in
                        Section(header: partHeader(part)) {
                            if !collapsedParts.contains(part.id) {
                                ForEach(chapters.filter { $0.part == part.id }) { chapter in
                                    chapterDirectoryRow(chapter)
                                }
                            }
                        }
                    }
                    Section(header: DirectorySectionHeader(title: "附录")) {
                        Button {
                            showFigures = true
                        } label: {
                            Label("人物总表 · 200 位", systemImage: "person.2.fill")
                                .appFont(15, .medium)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .directoryRow(selected: showFigures)
                    }
                    // 人物目录：只在看人物总表时显示（放左栏人物条目之下）
                    if figuresDirState.figuresVisible {
                        Section(header: DirectorySectionHeader(title: "人物总表")) {
                            FiguresDirectoryView(
                                groups: figureDirectoryGroups(content: contentStore.content,
                                                              query: figuresDirState.searchText,
                                                              starFilter: figuresDirState.starFilter),
                                dirState: figuresDirState,
                                onJump: { figuresDirState.requestJump($0) }
                            )
                        }
                    }
                }
                }
            }
            .directoryScrollStyle()
            .appTextColor()
            .accessibilityIdentifier("beisong.chapterList")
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
                .accessibilityIdentifier("beisong.sidebarSearch")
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

    /// 侧栏搜索结果：点选后右侧详情切到该章并滚到该卡，不在窄栏里推新页。
    private var sidebarSearchResults: some View {
        let groups = searchBeisong(searchText)
        return Group {
            if groups.isEmpty {
                Text("没有找到相关卡片")
                    .appFont(15, .medium)
                    .foregroundColor(AppTheme.secondaryText)
                    .directoryRow()
            } else {
                ForEach(groups) { group in
                    SearchHitGroupRow(group: group, chipLabel: { occ in
                        chapterChipLabel(chapterId: occ.locationId)
                    }, onSelect: { occ in
                        contentStore.ensureFullContent()
                        selectedChapterId = occ.locationId
                        jumpToCardId = occ.cardId
                        jumpToken += 1
                    }, compareRef: CompareItemRef(kind: .beisong, cardId: group.best.cardId,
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
                .accessibilityLabel("教基编辑目录")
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
            .accessibilityLabel("教基编辑目录")
            FontSettingsButton()
            Spacer()
        }
        .padding(.top, 6)
        .frame(width: DirectoryLayout.collapsedRailWidth)
        .background(AppTheme.cardBackground)
    }

    private var chapterList: some View {
        VStack(spacing: 0) {
            if !searching {
                partChips
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                if searching {
                    searchResults
                } else {
                    // 「对比」目录入口：章节列表上方（已保存对比）
                    SavedComparesEntry()
                        .directoryRow()
                    ForEach(visibleParts) { part in
                        Section(header: partHeader(part)) {
                            if !collapsedParts.contains(part.id) {
                                ForEach(chapters.filter { $0.part == part.id }) { chapter in
                                    chapterDirectoryRow(chapter)
                                }
                            }
                        }
                    }
                    Section(header: DirectorySectionHeader(title: "附录")) {
                        NavigationLink(destination: FiguresView().environmentObject(figuresDirState)) {
                            HStack(spacing: 6) {
                                Label("人物总表 · 200 位", systemImage: "person.2.fill")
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
            .accessibilityIdentifier("beisong.chapterList")
        }
        .background(AppTheme.cardBackground)
        .navigationDestination(isPresented: $showFiguresPhone) {
            FiguresView().environmentObject(figuresDirState)
        }
        .navigationDestination(isPresented: $showSearchCard) {
            if let dest = selectedSearchCard,
               let chapter = contentStore.beisongChapter(id: dest.chapterId) {
                BeisongCardPagerView(chapter: chapter, initialCardId: dest.cardId, currentCardId: .constant(nil))
            }
        }
        .navigationDestination(isPresented: $showNavChapter) {
            if let dest = navChapter,
               let chapter = contentStore.beisongChapter(id: dest.chapterId) {
                BeisongChapterCardsView(chapter: chapter, jumpToCardId: dest.jumpToCardId, jumpToken: dest.jumpToken)
            }
        }
    }

    /// 顶部筛选 chips（普通按钮，不放在 List 行里，点按不再被 List 吃掉）。
    /// 教基 iPad 侧栏与 iPhone 列表共用这一份，改一处两边都生效。
    private var partChips: some View {
        // 左对齐紧凑流式排布（2026-12-20 用户截图圈出横向大空档）：
        // 原 LazyVGrid 三列 flexible 把列宽均分给短 chip，列内空白
        // 就是截图里的大空档。改 DirectoryChipFlowLayout 按固有宽
        // 紧贴排（横向间距 7、行距 6），侧栏 340 / 窄侧栏 300
        // 自动换行；iPhone 真实宽（≥375）一行排满，全部露全、不截断。
        DirectoryChipFlowLayout {
            partChip(label: "全部", id: "全部")
            ForEach(parts) { part in
                partChip(label: part.name, id: part.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DirectoryLayout.horizontal)
        .padding(.top, DirectoryLayout.segmentSpacing)
        .padding(.bottom, DirectoryLayout.segmentSpacing)
        // 与目录同底色连续排布，只在底部留一条细分隔线与章节列表分开
        .background(AppTheme.cardBackground)
        .overlay(alignment: .bottom) {
            Divider().padding(.leading, DirectoryLayout.horizontal)
        }
        // 容器标识供 UI 测试截 chips 区特写；contain 不合并子按钮
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("beisong.partChips")
    }

    private func partChip(label: String, id: String) -> some View {
        let selected = selectedPart == id
        return Button(action: { selectedPart = id }) {
            Text(label)
                .appFont(13, .semibold)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundColor(selected ? .white : AppTheme.blue)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(selected ? AppTheme.blue : AppTheme.noteBackground)
                .cornerRadius(14)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("beisong.partChip.\(id)")
    }

    /// 大类标题：点一下展开/收起该部分。
    private func partHeader(_ part: BeisongPart) -> some View {
        Button(action: {
            if collapsedParts.contains(part.id) {
                collapsedParts.remove(part.id)
            } else {
                collapsedParts.insert(part.id)
            }
        }) {
            HStack {
                Text(part.name)
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.secondaryText)
                Spacer()
                Image(systemName: collapsedParts.contains(part.id) ? "chevron.right" : "chevron.down")
                    .appFont(12, .semibold)
                    .foregroundColor(AppTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DirectoryLayout.horizontal)
            .padding(.top, DirectoryLayout.sectionHeaderTop)
            .padding(.bottom, DirectoryLayout.sectionHeaderBottom)
            .background(AppTheme.cardBackground)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 目录细分（v2.3.2）
    //
    // 章行可展开挂板块子行（人物目录同款做法：折叠开关只切换折叠，行点按才跳转；
    // 行里按钮都用 .plain，点按不被 List 的行选择吃掉）。
    // 只有多于 1 个板块的章才给展开箭头（单板块 = 整章，展开没有意义）。

    private var expandedChapterIds: Set<String> {
        Set((try? JSONDecoder().decode([String].self, from: Data(expandedChaptersData.utf8))) ?? [])
    }

    private func toggleChapterExpanded(_ id: String) {
        // 板块数据在完整内容里（索引骨架 tree 为空），展开前先物化，
        // 否则目录首屏没有展开箭头、用户无从展开。
        contentStore.ensureFullContent()
        var s = expandedChapterIds
        if s.contains(id) { s.remove(id) } else { s.insert(id) }
        expandedChaptersData = String(data: (try? JSONEncoder().encode(Array(s))) ?? Data("[]".utf8), encoding: .utf8) ?? "[]"
    }

    private func chapterSections(_ chapter: BeisongChapter) -> [BeisongSection] {
        let s = chapter.sections
        return s.count > 1 ? s : []
    }

    /// 点章名：进整章（章顶）；iPhone 上走编程式导航推详情
    private func selectChapter(_ chapter: BeisongChapter) {
        // P0-2 懒解析：点进章节才物化完整内容（目录本身走索引骨架）。
        contentStore.ensureFullContent()
        selectedChapterId = chapter.id
        jumpToCardId = nil
        jumpToken += 1
        navChapter = BeisongChapterNavTarget(chapterId: chapter.id, jumpToCardId: nil, jumpToken: jumpToken)
        showNavChapter = true
    }

    /// 点板块：进该章并滚到该板块首卡
    private func selectSection(chapter: BeisongChapter, section: BeisongSection) {
        contentStore.ensureFullContent()
        selectedChapterId = chapter.id
        jumpToCardId = section.cards.first?.id
        jumpToken += 1
        navChapter = BeisongChapterNavTarget(chapterId: chapter.id, jumpToCardId: jumpToCardId, jumpToken: jumpToken)
        showNavChapter = true
    }

    private func chapterDirectoryRow(_ chapter: BeisongChapter) -> some View {
        let sections = chapterSections(chapter)
        let expanded = expandedChapterIds.contains(chapter.id)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                // 展开箭头恒显示：骨架阶段算不出板块数，点开时物化完整内容再算
                Button { toggleChapterExpanded(chapter.id) } label: {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .appFont(12, .semibold)
                        .foregroundColor(AppTheme.secondaryText)
                        .frame(width: 20, height: 22)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("beisong.chapterExpand.\(chapter.id)")
                .accessibilityLabel(expanded ? "收起板块" : "展开板块")
                Button { selectChapter(chapter) } label: {
                    chapterRow(chapter)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("beisong.chapter.\(chapter.id)")
            }
            if expanded {
                ForEach(sections) { section in
                    sectionDirectoryRow(chapter: chapter, section: section)
                }
            }
        }
        // 目录连续排布：统一行内边距/底色/细分隔线，选中章浅蓝底
        .directoryRow(selected: selectedChapterId == chapter.id)
    }

    private func sectionDirectoryRow(chapter: BeisongChapter, section: BeisongSection) -> some View {
        let done = progressStore.checkedCount(in: section.cards.map { $0.id })
        let isCurrent = selectedChapterId == chapter.id && jumpToCardId != nil && section.cards.first?.id == jumpToCardId
        return Button { selectSection(chapter: chapter, section: section) } label: {
            HStack(spacing: 6) {
                Text(section.title)
                    .appFont(14, isCurrent ? .semibold : .medium)
                    .foregroundColor(isCurrent ? AppTheme.blue : display.textColor)
                    .lineLimit(1)
                Text("· \(section.cards.count) 条")
                    .appFont(12, .medium)
                    .foregroundColor(AppTheme.secondaryText)
                Spacer()
                Text("\(done)/\(section.cards.count)")
                    .appFont(12, .semibold)
                    .foregroundColor(AppTheme.blue)
            }
            .padding(.leading, 28)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("beisong.section.\(section.cards.first?.id ?? section.title)")
    }

    private func chapterRow(_ chapter: BeisongChapter) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                // v2.8.4：标题独占一行（原先标题与 ★、高频徽标挤在同一行，
                // 长标题被徽标挤成逐字竖排）；徽标挪到副行，与条数统计并排。
                // 紧凑化（2026-12-10 用户看目录截图后要求）：字号与行距收紧，
                // 元素不变（标题/计数/星级/高频徽标/进度都在）。
                Text(chapter.title)
                    .appFont(15, .semibold)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Text("\(chapter.cards.count) 条 · ★★★ \(chapter.star3Count) 条")
                        .appFont(12, .medium)
                        .foregroundColor(AppTheme.secondaryText)
                    if chapter.star3Count >= 10 {
                        Text("★")
                            .appFont(12, .bold)
                            .foregroundColor(.red)
                    }
                    AutoFreqChapterBadge(chapterId: chapter.id,
                                         accessibilityId: "autofreq.chapter.\(chapter.id)",
                                         jumpTitle: chapter.title)
                }
            }
            Spacer()
            Text("\(progressStore.checkedCount(in: chapter.cards.map { $0.id })) / \(chapter.cards.count)")
                .appFont(13, .semibold)
                .foregroundColor(AppTheme.blue)
        }
    }

    // MARK: 搜索（标题命中在前，★★★ 优先；同一题跨章节合并成一条挂章节标签；最多 30 组）

    private var searchResults: some View {
        let groups = searchBeisong(searchText)
        return Group {
            if groups.isEmpty {
                Text("没有找到相关卡片")
                    .appFont(15, .medium)
                    .foregroundColor(AppTheme.secondaryText)
                    .directoryRow()
            } else {
                ForEach(groups) { group in
                    SearchHitGroupRow(group: group, chipLabel: { occ in
                        chapterChipLabel(chapterId: occ.locationId)
                    }, onSelect: { occ in
                        contentStore.ensureFullContent()
                        selectedSearchCard = BeisongSearchDestination(chapterId: occ.locationId, cardId: occ.cardId)
                        showSearchCard = true
                    }, compareRef: CompareItemRef(kind: .beisong, cardId: group.best.cardId,
                                                  title: group.best.title, stars: group.best.stars))
                }
            }
        }
    }

    /// 章节标签文案：部分名·第N章（浏览器同款；只写第N章会在各部分间重号）。
    private func chapterChipLabel(chapterId: String) -> String {
        guard let chapter = contentStore.beisongChapter(id: chapterId) else { return "" }
        let partName = parts.first(where: { $0.id == chapter.part })?.name ?? ""
        let short: String
        if let range = chapter.title.range(of: "章") {
            short = String(chapter.title[..<range.upperBound])
        } else {
            short = chapter.title
        }
        return partName.isEmpty ? short : partName + "·" + short
    }

    private func searchBeisong(_ query: String) -> [SearchHitGroup] {
        guard let content = contentStore.content else { return [] }
        let q = query.lowercased()
        var hits: [SearchHit] = []
        for ch in content.beisong.chapters {
            for card in ch.cards {
                let titleHit = card.title.lowercased().contains(q)
                let bodyHit = card.body.lowercased().contains(q)
                guard titleHit || bodyHit else { continue }
                var snippet = ""
                if bodyHit, let range = card.body.lowercased().range(of: q) {
                    let start = card.body.index(range.lowerBound, offsetBy: -20, limitedBy: card.body.startIndex) ?? card.body.startIndex
                    let end = card.body.index(range.upperBound, offsetBy: 40, limitedBy: card.body.endIndex) ?? card.body.endIndex
                    snippet = String(card.body[start..<end])
                }
                hits.append(SearchHit(cardId: card.id, locationId: ch.id, title: card.title, subtitle: ch.title,
                                      stars: card.level, titleHit: titleHit, snippet: snippet,
                                      autoFreqKey: card.webKey))
            }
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
struct BeisongSearchDestination {
    let chapterId: String
    let cardId: String
}

/// 目录点选目标（v2.3.2 目录细分：章名进整章，板块进该板块首卡）。
struct BeisongChapterNavTarget {
    let chapterId: String
    let jumpToCardId: String?
    let jumpToken: Int
}

// MARK: - 章内卡片列表
///
/// v2.1.0：iPad 卡片网格（LazyVGrid，按设置 2 列 / 3 列 / 单列列表）；
/// iPhone 永远单列列表。卡片样式与网页版同款：圆角、阴影、星级徽标、勾选。

struct BeisongChapterCardsView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    @EnvironmentObject var overrides: CardOverridesStore
    let chapter: BeisongChapter
    /// 卡片拖拽态（长按拖动换位；@StateObject，见 CardDragSupport 注释）。
    @StateObject private var dragState = CardDragState()
    /// 同一视图只能挂一个 .sheet（两个 isPresented 会互相遮挡，添加表单打不开）；
    /// 用枚举二选一：加卡 / 登录。
    private enum ActiveSheet: Identifiable {
        case addCard
        case login
        case treeEditor
        var id: Self { self }
    }
    @State private var activeSheet: ActiveSheet?
    /// 目录跳转目标（v2.3.2）：点板块后滚到该板块首卡；nil = 章顶 / 回列表定位
    var jumpToCardId: String? = nil
    var jumpToken: Int = 0
    /// 当前在看的卡（详情页切卡后回列表时高亮 + 定位到这一行）
    @State private var currentCardId: String?
    /// 编程式导航进卡片详情：行里有高频徽标 / 勾选等内层按钮，
    /// 不能用 NavigationLink 包整行——List 行会把子元素合并成一个
    /// 无障碍元素，内层按钮的 identifier 不暴露、辅助技术也点不到
    /// （v2.8.3 CI 实测）。普通 Button 包行则内层按钮各自暴露
    /// （目录章行同款，已验）。
    @State private var navCardId: String?
    @State private var showNavCard = false

    /// iPad 卡片网格（设置里选了列表才回单列）；iPhone 永远单列列表。
    private var useGrid: Bool { DeviceInfo.isPad && display.padLayout != .list }

    /// 章内分组（v2.2.2）：按导图树顶层节分组；没有树时退回整章一节。
    private var sections: [BeisongSection] {
        let s = chapter.sections
        return s.isEmpty ? [BeisongSection(title: "全部", cards: chapter.cards)] : s
    }

    var body: some View {
        Group {
            if useGrid {
                GeometryReader { geo in
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                if !chapter.overview.isEmpty {
                                    Text(chapter.overview)
                                        .appFont(13, .medium)
                                        .foregroundColor(AppTheme.secondaryText)
                                        .padding(12)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(AppTheme.noteBackground)
                                        .cornerRadius(10)
                                }
                                if chapter.tree != nil {
                                    NavigationLink(destination: MindmapOutlineView(chapter: chapter, currentCardId: $currentCardId)) {
                                        Label("导图大纲", systemImage: "list.bullet.indent")
                                            .appFont(15, .semibold)
                                            .foregroundColor(AppTheme.blue)
                                    }
                                }
                                ForEach(sections) { section in
                                    BeisongSectionHeader(title: section.title, count: section.cards.count)
                                    LazyVGrid(columns: cardGridColumns(layout: display.padLayout, width: geo.size.width, spacing: 12), spacing: 12) {
                                        ForEach(section.cards) { card in
                                            BeisongCardCell(card: card, highlighted: currentCardId == card.id, dragState: dragState) {
                                                navCardId = card.id
                                                showNavCard = true
                                            }
                                                .id(card.id)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 16)
                                                        .stroke(AppTheme.blue, lineWidth: dragState.dropTargetCardId == card.id ? 2 : 0)
                                                )
                                                .onDrop(of: [.text], delegate: CardDropDelegate(targetId: card.id, dragState: dragState) { dragged, target in
                                                    commitBeisongMove(draggedId: dragged, targetId: target, chapter: chapter, cloudSync: contentStore.cloudSync, dragState: dragState)
                                                })
                                        }
                                    }
                                }
                            }
                            .padding(16)
                        }
                        .background(AppTheme.pageBackground)
                        .appTextColor()
                        .onAppear {
                            // 目录跳转优先（点板块进该板块首卡），否则回列表定位到正在看的卡
                            if let jump = jumpToCardId {
                                proxy.scrollTo(jump, anchor: .top)
                            } else if let id = currentCardId {
                                proxy.scrollTo(id, anchor: .center)
                            }
                        }
                        .onChange(of: jumpToken) { _ in
                            if let jump = jumpToCardId {
                                proxy.scrollTo(jump, anchor: .top)
                            }
                        }
                    }
                }
            } else {
                ScrollViewReader { proxy in
                    List {
                        if !chapter.overview.isEmpty {
                            Text(chapter.overview)
                                .appFont(13, .medium)
                                .foregroundColor(AppTheme.secondaryText)
                                .listRowBackground(AppTheme.noteBackground)
                        }
                        if chapter.tree != nil {
                            NavigationLink(destination: MindmapOutlineView(chapter: chapter, currentCardId: $currentCardId)) {
                                Label("导图大纲", systemImage: "list.bullet.indent")
                                    .appFont(15, .semibold)
                                    .foregroundColor(AppTheme.blue)
                            }
                        }
                        ForEach(sections) { section in
                            Section(header: BeisongSectionHeader(title: section.title, count: section.cards.count)) {
                                ForEach(section.cards) { card in
                                    // 徽标/勾选/导航/拖拽把手并列为独立兄弟元素：
                                    // 整行容器（Button/NavigationLink/onTap+contain/
                                    // 整行 .onDrag）会吞掉徽标 identifier（CI 三轮实测）。
                                    HStack(spacing: 10) {
                                        CheckButton(checked: progressStore.isChecked(card.id)) {
                                            progressStore.toggle(card.id)
                                        }
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                StarBadge(stars: card.level)
                                                AutoFreqKnowledgeBadge(knowledgeId: card.webKey,
                                                                       accessibilityId: "autofreq.knowledge.\(card.id)",
                                                                       jumpTitle: card.title)
                                                if overrides.hasAnnotation(card.id) {
                                                    Image(systemName: "pencil.circle.fill")
                                                        .appFont(13)
                                                        .foregroundColor(AppTheme.blue)
                                                        .accessibilityLabel("已标注")
                                                }
                                                Spacer()
                                            }
                                            Button {
                                                navCardId = card.id
                                                showNavCard = true
                                            } label: {
                                                VStack(alignment: .leading, spacing: 4) {
                                                    Text(card.title)
                                                        .appFont(15, .semibold)
                                                        .foregroundColor(display.textColor)
                                                        .multilineTextAlignment(.leading)
                                                    Text(overrides.effectiveBody(card))
                                                        .appFont(13, .medium)
                                                        .foregroundColor(AppTheme.secondaryText)
                                                        .lineLimit(2)
                                                        .multilineTextAlignment(.leading)
                                                    Text(card.exam)
                                                        .appFont(12, .medium)
                                                        .foregroundColor(AppTheme.secondaryText)
                                                }
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityIdentifier("beisong.card.\(card.id)")
                                        }
                                        Image(systemName: "chevron.right")
                                            .appFont(12, .semibold)
                                            .foregroundColor(AppTheme.secondaryText)
                                            .accessibilityHidden(true)
                                        CardDragHandle(cardId: card.id, dragState: dragState)
                                        CompareToggleButton(ref: .beisong(card))
                                    }
                                    .padding(.vertical, 2)
                                    .id(card.id)
                                    .listRowBackground(dragState.dropTargetCardId == card.id ? AppTheme.blue.opacity(0.20) : (currentCardId == card.id ? AppTheme.blue.opacity(0.10) : Color.clear))
                                    .onDrop(of: [.text], delegate: CardDropDelegate(targetId: card.id, dragState: dragState) { dragged, target in
                                        commitBeisongMove(draggedId: dragged, targetId: target, chapter: chapter, cloudSync: contentStore.cloudSync, dragState: dragState)
                                    })
                                }
                            }
                        }
                    }
                    .pageListStyle()
                    .appTextColor()
                    .onAppear {
                        if let jump = jumpToCardId {
                            proxy.scrollTo(jump, anchor: .top)
                        } else if let id = currentCardId {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                    .onChange(of: jumpToken) { _ in
                        if let jump = jumpToCardId {
                            proxy.scrollTo(jump, anchor: .top)
                        }
                    }
                }
            }
        }
        .navigationTitle(chapter.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showNavCard) {
            if let navCardId {
                BeisongCardPagerView(chapter: chapter, initialCardId: navCardId, currentCardId: $currentCardId)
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
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    activeSheet = .treeEditor
                } label: {
                    Image(systemName: "list.bullet.indent")
                }
                .accessibilityLabel("目录编辑")
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .addCard:
                AddBeisongCardSheet(chapter: chapter)
            case .login:
                LoginView(auth: contentStore.cloudSync.auth)
            case .treeEditor:
                NavigationStack {
                    ChapterTreeEditorView(chapterId: chapter.id)
                }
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

/// 章内一节的标题行（v2.2.2 分组用）：节名 + 张数；列表和网格共用。
struct BeisongSectionHeader: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .appFont(16, .bold)
            Text("· \(count) 条")
                .appFont(13, .medium)
                .foregroundColor(AppTheme.secondaryText)
            Spacer()
        }
        .padding(.top, 4)
    }
}

/// 章内卡片的卡片式单元格（iPad 网格用）。
struct BeisongCardCell: View {
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    @EnvironmentObject var overrides: CardOverridesStore
    let card: BeisongCard
    var highlighted = false
    @ObservedObject var dragState: CardDragState
    /// 点单元格进详情（编程式导航，理由见 BeisongChapterCardsView.navCardId）。
    let onSelect: () -> Void

    var body: some View {
        // 同列表行：徽标/勾选/导航/拖拽把手并列独立，整格容器
        // 手势 + contain + 整格 .onDrag 会吞徽标 identifier（CI 实测）。
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                StarBadge(stars: card.level)
                AutoFreqKnowledgeBadge(knowledgeId: card.webKey,
                                       accessibilityId: "autofreq.knowledge.\(card.id)",
                                       jumpTitle: card.title)
                if overrides.hasAnnotation(card.id) {
                    Image(systemName: "pencil.circle.fill")
                        .appFont(13)
                        .foregroundColor(AppTheme.blue)
                        .accessibilityLabel("已标注")
                }
                Spacer()
                CheckButton(checked: progressStore.isChecked(card.id)) {
                    progressStore.toggle(card.id)
                }
                CardDragHandle(cardId: card.id, dragState: dragState)
                CompareToggleButton(ref: .beisong(card))
            }
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(card.title)
                        .appFont(15, .semibold)
                        .foregroundColor(display.textColor)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(overrides.effectiveBody(card))
                        .appFont(13, .medium)
                        .foregroundColor(AppTheme.secondaryText)
                        .lineLimit(display.density == .compact ? 1 : 2)
                        .multilineTextAlignment(.leading)
                    Text(card.exam)
                        .appFont(12, .medium)
                        .foregroundColor(AppTheme.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("beisong.card.\(card.id)")
        }
        .padding(display.density == .compact ? 10 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .studyCard()
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(AppTheme.blue, lineWidth: highlighted ? 2 : 0)
        )
    }
}

// MARK: - 导图大纲（可折叠；点 kind=item 的节点跳卡片）
//
// v2.2.0：节点跳转改走编程式导航（选中的卡存在 @State，navigationDestination 推详情）。
// v2.1.0 是每行里嵌 NavigationLink + 折叠按钮，行点按会串到别的卡、返回还会一路翻卡；
// 现在行里只有普通按钮，点谁就推谁，返回只弹一层回到导图原位置。
// 节点到卡片按 key（webKey）优先、标题兜底精确对应（数据已全量核对：628 个 item 节点
// key 与标题双匹配且一致，无重名）。

struct MindmapOutlineView: View {
    let chapter: BeisongChapter
    @Binding var currentCardId: String?
    @State private var selectedCard: BeisongCard?
    @State private var showSelectedCard = false

    var body: some View {
        List {
            if let tree = chapter.tree {
                OutlineNodeView(node: tree, chapter: chapter) { card in
                    selectedCard = card
                    showSelectedCard = true
                }
            } else {
                Text("本章没有导图")
                    .appFont(15, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            }
        }
        .pageListStyle()
        .appTextColor()
        .navigationTitle("\(chapter.title) · 导图")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showSelectedCard) {
            if let card = selectedCard {
                BeisongCardPagerView(chapter: chapter, initialCardId: card.id, currentCardId: $currentCardId)
            }
        }
    }
}

struct OutlineNodeView: View {
    @EnvironmentObject var display: DisplaySettings
    let node: MindmapNode
    let chapter: BeisongChapter
    let onSelect: (BeisongCard) -> Void
    @State private var isExpanded = true

    private var children: [MindmapNode] { node.children ?? [] }
    private var card: BeisongCard? {
        guard node.kind == "item" else { return nil }
        if let key = node.key, !key.isEmpty,
           let byKey = chapter.cards.first(where: { $0.webKey == key }) {
            return byKey
        }
        return chapter.cards.first { $0.title == node.title }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 6) {
                if !children.isEmpty {
                    Button(action: { isExpanded.toggle() }) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .appFont(12, .semibold)
                            .foregroundColor(AppTheme.secondaryText)
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                } else {
                    Color.clear.frame(width: 20, height: 20)
                }
                if let card {
                    Button(action: { onSelect(card) }) {
                        nodeLabel
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    // 分组节点没有卡：点标题展开/收起该组
                    Button(action: { if !children.isEmpty { isExpanded.toggle() } }) {
                        nodeLabel
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(children.isEmpty)
                }
            }
            .padding(.vertical, 3)
            if isExpanded {
                ForEach(children) { child in
                    OutlineNodeView(node: child, chapter: chapter, onSelect: onSelect)
                        .padding(.leading, 18)
                }
            }
        }
    }

    private var nodeLabel: some View {
        HStack(spacing: 6) {
            if let level = node.level, !level.isEmpty {
                Text(level)
                    .appFont(12, .bold)
                    .foregroundColor(.red)
            }
            Text(node.title)
                .appFont(node.kind == "item" ? 15 : 14,
                         node.kind == "item" ? .semibold : (node.kind == "group" ? .bold : .medium))
                .foregroundColor(node.kind == "item" ? display.textColor : AppTheme.secondaryText)
        }
    }
}
