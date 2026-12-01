import SwiftUI

// MARK: - 教基页（原生）：4 部分 / 32 章 / 628 卡 + 人物总表

struct BeisongView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore

    @State private var searchText = ""
    @State private var selectedChapterId: String?
    @State private var selectedPart = "全部"
    /// 大类折叠态（点大类标题展开/收起该部分）
    @State private var collapsedParts: Set<String> = []
    /// 搜索结果点选（编程式导航，见 searchResults；iOS 16 要用 isPresented 版，
    /// navigationDestination(item:) 要 iOS 17）
    @State private var selectedSearchCard: BeisongSearchDestination?
    @State private var showSearchCard = false
    /// 人物分类目录共享状态：iPad 上目录放左栏人物条目之下，点目录行让右侧人物页跳转
    @StateObject private var figuresDirState = FiguresDirectoryState()

    /// 只按设备分栏（v2.1.0）：iPhone Pro Max 横屏是 regular 宽度，按 sizeClass 判会误进分栏、
    /// 详情空 pane 露一大块黑底——手机端大黑边的来源之一。
    private var isPad: Bool { DeviceInfo.isPad }

    private var parts: [BeisongPart] {
        contentStore.content?.beisong.parts ?? []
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
                NavigationSplitView {
                    sidebar
                } detail: {
                    if let chapter = contentStore.beisongChapter(id: selectedChapterId ?? "") {
                        NavigationStack {
                            BeisongChapterCardsView(chapter: chapter)
                        }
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
            } else {
                NavigationStack {
                    chapterList
                        .navigationTitle("教基")
                        .searchable(text: $searchText, prompt: "搜卡片标题或正文")
                }
            }
        }
    }

    // MARK: 侧栏 / 章节列表
    //
    // v2.2.0：筛选 chips 从 List 里挪出来（分段 Picker 放在带 selection 的 List 行里，
    // 点按会被 List 的行选择吃掉，点了没反应）；大类标题改成可点按的折叠按钮。

    private var sidebar: some View {
        VStack(spacing: 0) {
            if !searching {
                partChips
            }
            List(selection: $selectedChapterId) {
                if searching {
                    searchResults
                } else {
                    ForEach(parts) { part in
                        Section(header: partHeader(part)) {
                            if !collapsedParts.contains(part.id) {
                                ForEach(chapters.filter { $0.part == part.id }) { chapter in
                                    chapterRow(chapter)
                                        .tag(chapter.id)
                                }
                            }
                        }
                    }
                    Section("附录") {
                        NavigationLink(destination: FiguresView().environmentObject(figuresDirState)) {
                            Label("人物总表 · 200 位", systemImage: "person.2.fill")
                        }
                    }
                    // 人物目录：只在看人物总表时显示（放左栏人物条目之下）
                    if figuresDirState.figuresVisible {
                        Section("人物总表") {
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
            .pageListStyle()
        }
        .navigationTitle("教基")
        .searchable(text: $searchText, prompt: "搜卡片标题或正文")
        .navigationDestination(isPresented: $showSearchCard) {
            if let dest = selectedSearchCard,
               let chapter = contentStore.beisongChapter(id: dest.chapterId) {
                BeisongCardPagerView(chapter: chapter, initialCardId: dest.cardId, currentCardId: .constant(nil))
            }
        }
    }

    private var chapterList: some View {
        VStack(spacing: 0) {
            if !searching {
                partChips
            }
            List {
                if searching {
                    searchResults
                } else {
                    ForEach(parts) { part in
                        Section(header: partHeader(part)) {
                            if !collapsedParts.contains(part.id) {
                                ForEach(chapters.filter { $0.part == part.id }) { chapter in
                                    NavigationLink(destination: BeisongChapterCardsView(chapter: chapter)) {
                                        chapterRow(chapter)
                                    }
                                }
                            }
                        }
                    }
                    Section("附录") {
                        NavigationLink(destination: FiguresView().environmentObject(figuresDirState)) {
                            Label("人物总表 · 200 位", systemImage: "person.2.fill")
                        }
                    }
                }
            }
            .pageListStyle()
        }
        .navigationDestination(isPresented: $showSearchCard) {
            if let dest = selectedSearchCard,
               let chapter = contentStore.beisongChapter(id: dest.chapterId) {
                BeisongCardPagerView(chapter: chapter, initialCardId: dest.cardId, currentCardId: .constant(nil))
            }
        }
    }

    /// 顶部筛选 chips（普通按钮，不放在 List 行里，点按不再被 List 吃掉）。
    private var partChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                partChip(label: "全部", id: "全部")
                ForEach(parts) { part in
                    partChip(label: part.name, id: part.id)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(AppTheme.cardBackground)
    }

    private func partChip(label: String, id: String) -> some View {
        let selected = selectedPart == id
        return Button(action: { selectedPart = id }) {
            Text(label)
                .appFont(13, .semibold)
                .foregroundColor(selected ? .white : AppTheme.blue)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(selected ? AppTheme.blue : AppTheme.noteBackground)
                .cornerRadius(16)
        }
        .buttonStyle(.plain)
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func chapterRow(_ chapter: BeisongChapter) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(chapter.title)
                        .appFont(16, .semibold)
                    if chapter.star3Count >= 10 {
                        Text("★")
                            .appFont(12, .bold)
                            .foregroundColor(.red)
                    }
                }
                Text("\(chapter.cards.count) 条 · ★★★ \(chapter.star3Count) 条")
                    .appFont(12, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            }
            Spacer()
            Text("\(progressStore.checkedCount(in: chapter.cards.map { $0.id })) / \(chapter.cards.count)")
                .appFont(13, .semibold)
                .foregroundColor(AppTheme.blue)
        }
        .padding(.vertical, 2)
    }

    // MARK: 搜索（标题命中在前，★★★ 优先；同一题跨章节合并成一条挂章节标签；最多 30 组）

    private var searchResults: some View {
        let groups = searchBeisong(searchText)
        return Group {
            if groups.isEmpty {
                Text("没有找到相关卡片")
                    .foregroundColor(AppTheme.secondaryText)
            } else {
                ForEach(groups) { group in
                    SearchHitGroupRow(group: group, chipLabel: { occ in
                        chapterChipLabel(chapterId: occ.locationId)
                    }) { occ in
                        selectedSearchCard = BeisongSearchDestination(chapterId: occ.locationId, cardId: occ.cardId)
                        showSearchCard = true
                    }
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
                                      stars: card.level, titleHit: titleHit, snippet: snippet))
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

// MARK: - 章内卡片列表
///
/// v2.1.0：iPad 卡片网格（LazyVGrid，按设置 2 列 / 3 列 / 单列列表）；
/// iPhone 永远单列列表。卡片样式与网页版同款：圆角、阴影、星级徽标、勾选、自测遮正文。

struct BeisongChapterCardsView: View {
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    let chapter: BeisongChapter
    /// 当前在看的卡（详情页切卡后回列表时高亮 + 定位到这一行）
    @State private var currentCardId: String?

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
                                            BeisongCardCell(chapter: chapter, card: card, highlighted: currentCardId == card.id, currentCardId: $currentCardId)
                                                .id(card.id)
                                        }
                                    }
                                }
                            }
                            .padding(16)
                        }
                        .background(AppTheme.pageBackground)
                        .onAppear {
                            if let id = currentCardId {
                                proxy.scrollTo(id, anchor: .center)
                            }
                        }
                    }
                }
            } else {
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
                                NavigationLink(destination: BeisongCardPagerView(chapter: chapter, initialCardId: card.id, currentCardId: $currentCardId)) {
                                    HStack(spacing: 10) {
                                        CheckButton(checked: progressStore.isChecked(card.id)) {
                                            progressStore.toggle(card.id)
                                        }
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                StarBadge(stars: card.level)
                                                Text(card.title)
                                                    .appFont(15, .semibold)
                                            }
                                            if !progressStore.selfTest {
                                                Text(card.body)
                                                    .appFont(13, .medium)
                                                    .foregroundColor(AppTheme.secondaryText)
                                                    .lineLimit(2)
                                            }
                                            Text(card.exam)
                                                .appFont(11, .medium)
                                                .foregroundColor(AppTheme.secondaryText)
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                                .listRowBackground(currentCardId == card.id ? AppTheme.blue.opacity(0.10) : Color.clear)
                            }
                        }
                    }
                }
                .pageListStyle()
            }
        }
        .navigationTitle(chapter.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(progressStore.selfTest ? "退出自测" : "自测") {
                    progressStore.selfTest.toggle()
                }
                .appFont(14, .semibold)
                .foregroundColor(AppTheme.blue)
            }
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
    let chapter: BeisongChapter
    let card: BeisongCard
    var highlighted = false
    @Binding var currentCardId: String?

    var body: some View {
        NavigationLink(destination: BeisongCardPagerView(chapter: chapter, initialCardId: card.id, currentCardId: $currentCardId)) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    StarBadge(stars: card.level)
                    Text(card.title)
                        .appFont(15, .semibold)
                        .lineLimit(2)
                    Spacer()
                    CheckButton(checked: progressStore.isChecked(card.id)) {
                        progressStore.toggle(card.id)
                    }
                }
                if !progressStore.selfTest {
                    Text(card.body)
                        .appFont(13, .medium)
                        .foregroundColor(AppTheme.secondaryText)
                        .lineLimit(display.density == .compact ? 1 : 2)
                }
                Text(card.exam)
                    .appFont(11, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            }
            .padding(display.density == .compact ? 10 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .studyCard()
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(AppTheme.blue, lineWidth: highlighted ? 2 : 0)
            )
        }
        .buttonStyle(.plain)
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
                    .foregroundColor(AppTheme.secondaryText)
            }
        }
        .pageListStyle()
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
                    .appFont(11, .bold)
                    .foregroundColor(.red)
            }
            Text(node.title)
                .appFont(node.kind == "item" ? 15 : 14,
                         node.kind == "item" ? .semibold : (node.kind == "group" ? .bold : .regular))
                .foregroundColor(node.kind == "item" ? .primary : AppTheme.secondaryText)
        }
    }
}
