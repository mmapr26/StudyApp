import SwiftUI

// MARK: - 教基页（原生）：4 部分 / 32 章 / 628 卡 + 人物总表

struct BeisongView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore

    @State private var searchText = ""
    @State private var selectedChapterId: String?
    @State private var selectedPart = "全部"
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
                                .appFont(15)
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

    private var sidebar: some View {
        List(selection: $selectedChapterId) {
            if searching {
                searchResults
            } else {
                partPicker
                ForEach(parts) { part in
                    Section(part.name) {
                        ForEach(chapters.filter { $0.part == part.id }) { chapter in
                            chapterRow(chapter)
                                .tag(chapter.id)
                        }
                    }
                }
                Section("附录") {
                    NavigationLink(destination: FiguresView().environmentObject(figuresDirState)) {
                        Label("人物总表 · 198 位", systemImage: "person.2.fill")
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
        .navigationTitle("教基")
        .searchable(text: $searchText, prompt: "搜卡片标题或正文")
    }

    private var chapterList: some View {
        List {
            if searching {
                searchResults
            } else {
                partPicker
                ForEach(parts) { part in
                    Section(part.name) {
                        ForEach(chapters.filter { $0.part == part.id }) { chapter in
                            NavigationLink(destination: BeisongChapterCardsView(chapter: chapter)) {
                                chapterRow(chapter)
                            }
                        }
                    }
                }
                Section("附录") {
                    NavigationLink(destination: FiguresView().environmentObject(figuresDirState)) {
                        Label("人物总表 · 198 位", systemImage: "person.2.fill")
                    }
                }
            }
        }
        .pageListStyle()
    }

    private var partPicker: some View {
        Picker("部分", selection: $selectedPart) {
            Text("全部").tag("全部")
            ForEach(parts) { part in
                Text(part.name).tag(part.id)
            }
        }
        .pickerStyle(.segmented)
        .listRowBackground(Color.clear)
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
                    .appFont(12)
                    .foregroundColor(AppTheme.secondaryText)
            }
            Spacer()
            Text("\(progressStore.checkedCount(in: chapter.cards.map { $0.id })) / \(chapter.cards.count)")
                .appFont(13, .semibold)
                .foregroundColor(AppTheme.blue)
        }
        .padding(.vertical, 2)
    }

    // MARK: 搜索（标题命中在前，★★★ 优先，最多 50 条）

    private var searchResults: some View {
        let hits = searchBeisong(searchText)
        return Group {
            if hits.isEmpty {
                Text("没有找到相关卡片")
                    .foregroundColor(AppTheme.secondaryText)
            } else {
                ForEach(hits) { hit in
                    if let chapter = chapterContaining(cardId: hit.cardId),
                       let card = chapter.cards.first(where: { $0.id == hit.cardId }) {
                        NavigationLink(destination: BeisongCardDetailView(chapter: chapter, card: card)) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    StarBadge(stars: hit.stars)
                                    Text(hit.title)
                                        .appFont(15, .semibold)
                                }
                                Text(hit.subtitle)
                                    .appFont(12)
                                    .foregroundColor(AppTheme.secondaryText)
                                if !hit.snippet.isEmpty {
                                    Text(hit.snippet)
                                        .appFont(13)
                                        .foregroundColor(AppTheme.secondaryText)
                                        .lineLimit(2)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
        }
    }

    private func chapterContaining(cardId: String) -> BeisongChapter? {
        contentStore.content?.beisong.chapters.first { ch in
            ch.cards.contains { $0.id == cardId }
        }
    }

    private func searchBeisong(_ query: String) -> [SearchHit] {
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
                hits.append(SearchHit(cardId: card.id, title: card.title, subtitle: ch.title,
                                      stars: card.level, titleHit: titleHit, snippet: snippet))
            }
        }
        hits.sort {
            if $0.titleHit != $1.titleHit { return $0.titleHit }
            if $0.stars != $1.stars { return $0.stars > $1.stars }
            return $0.title < $1.title
        }
        return Array(hits.prefix(50))
    }
}

// MARK: - 章内卡片列表
///
/// v2.1.0：iPad 卡片网格（LazyVGrid，按设置 2 列 / 3 列 / 单列列表）；
/// iPhone 永远单列列表。卡片样式与网页版同款：圆角、阴影、星级徽标、勾选、自测遮正文。

struct BeisongChapterCardsView: View {
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    let chapter: BeisongChapter

    /// iPad 卡片网格（设置里选了列表才回单列）；iPhone 永远单列列表。
    private var useGrid: Bool { DeviceInfo.isPad && display.padLayout != .list }

    var body: some View {
        Group {
            if useGrid {
                GeometryReader { geo in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if !chapter.overview.isEmpty {
                                Text(chapter.overview)
                                    .appFont(13)
                                    .foregroundColor(AppTheme.secondaryText)
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(AppTheme.noteBackground)
                                    .cornerRadius(10)
                            }
                            if chapter.tree != nil {
                                NavigationLink(destination: MindmapOutlineView(chapter: chapter)) {
                                    Label("导图大纲", systemImage: "list.bullet.indent")
                                        .appFont(15, .semibold)
                                        .foregroundColor(AppTheme.blue)
                                }
                            }
                            LazyVGrid(columns: cardGridColumns(layout: display.padLayout, width: geo.size.width, spacing: 12), spacing: 12) {
                                ForEach(chapter.cards) { card in
                                    BeisongCardCell(chapter: chapter, card: card)
                                }
                            }
                        }
                        .padding(16)
                    }
                    .background(AppTheme.pageBackground)
                }
            } else {
                List {
                    if !chapter.overview.isEmpty {
                        Text(chapter.overview)
                            .appFont(13)
                            .foregroundColor(AppTheme.secondaryText)
                            .listRowBackground(AppTheme.noteBackground)
                    }
                    if chapter.tree != nil {
                        NavigationLink(destination: MindmapOutlineView(chapter: chapter)) {
                            Label("导图大纲", systemImage: "list.bullet.indent")
                                .appFont(15, .semibold)
                                .foregroundColor(AppTheme.blue)
                        }
                    }
                    ForEach(chapter.cards) { card in
                        NavigationLink(destination: BeisongCardDetailView(chapter: chapter, card: card)) {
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
                                            .appFont(13)
                                            .foregroundColor(AppTheme.secondaryText)
                                            .lineLimit(2)
                                    }
                                    Text(card.exam)
                                        .appFont(11)
                                        .foregroundColor(AppTheme.secondaryText)
                                }
                            }
                            .padding(.vertical, 2)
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

/// 章内卡片的卡片式单元格（iPad 网格用）。
struct BeisongCardCell: View {
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    let chapter: BeisongChapter
    let card: BeisongCard

    var body: some View {
        NavigationLink(destination: BeisongCardDetailView(chapter: chapter, card: card)) {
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
                        .appFont(13)
                        .foregroundColor(AppTheme.secondaryText)
                        .lineLimit(display.density == .compact ? 1 : 2)
                }
                Text(card.exam)
                    .appFont(11)
                    .foregroundColor(AppTheme.secondaryText)
            }
            .padding(display.density == .compact ? 10 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .studyCard()
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 卡片详情

struct BeisongCardDetailView: View {
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    let chapter: BeisongChapter
    let card: BeisongCard
    @State private var revealed: Bool?
    @State private var expanded: Bool?

    private var hidden: Bool {
        if let revealed { return !revealed }
        return progressStore.selfTest
    }

    /// 卡片默认状态（设置）：收起只看总括 / 展开全文；点一次后以本次操作为准。
    private var isExpanded: Bool { expanded ?? (display.cardDefault == .expanded) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let mm = card.mindmap {
                    if isExpanded {
                        MindmapSectionsView(block: mm, hidden: hidden)
                        Button("收起") { expanded = false }
                            .appFont(14, .semibold)
                            .foregroundColor(AppTheme.blue)
                    } else {
                        CollapsedMindmapView(block: mm, isExpanded: isExpanded) {
                            expanded = !isExpanded
                        }
                    }
                } else {
                    if !card.detail.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(card.detail.indices, id: \.self) { di in
                                HStack(alignment: .top, spacing: 6) {
                                    Text("•").foregroundColor(AppTheme.blue)
                                    Text(card.detail[di]).appFont(14)
                                }
                            }
                        }
                    }
                    if hidden {
                        Text("••••••")
                            .appFont(15)
                            .foregroundColor(AppTheme.secondaryText)
                    } else if isExpanded {
                        Text(card.body)
                            .appFont(15)
                            .lineSpacing(4)
                    } else {
                        Text(card.body)
                            .appFont(15)
                            .lineSpacing(4)
                            .lineLimit(3)
                        Button("展开全文") { expanded = true }
                            .appFont(14, .semibold)
                            .foregroundColor(AppTheme.blue)
                    }
                }
                if let yihun = card.yihun, !yihun.isEmpty {
                    extraBlock(title: "易混", text: yihun)
                }
                if let koujue = card.koujue, !koujue.isEmpty {
                    extraBlock(title: "口诀", text: koujue)
                }
            }
            .padding(16)
        }
        .background(AppTheme.pageBackground)
        .navigationTitle(card.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 16) {
                    Button(hidden ? "显示答案" : "自测") {
                        revealed = hidden
                    }
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.blue)
                    CheckButton(checked: progressStore.isChecked(card.id)) {
                        progressStore.toggle(card.id)
                    }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                StarBadge(stars: card.level)
                Text(card.exam)
                    .appFont(12)
                    .foregroundColor(AppTheme.secondaryText)
                Spacer()
                Text(chapter.title)
                    .appFont(12)
                    .foregroundColor(AppTheme.secondaryText)
            }
            Text(card.title)
                .appFont(20, .bold)
        }
    }

    private func extraBlock(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .appFont(14, .bold)
                .foregroundColor(AppTheme.blue)
            Text(text)
                .appFont(14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppTheme.noteBackground)
        .cornerRadius(10)
    }
}

// MARK: - 导图大纲（可折叠；点 kind=item 的节点跳卡片）

struct MindmapOutlineView: View {
    let chapter: BeisongChapter

    var body: some View {
        List {
            if let tree = chapter.tree {
                OutlineNodeView(node: tree, chapter: chapter)
            } else {
                Text("本章没有导图")
                    .foregroundColor(AppTheme.secondaryText)
            }
        }
        .pageListStyle()
        .navigationTitle("\(chapter.title) · 导图")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct OutlineNodeView: View {
    let node: MindmapNode
    let chapter: BeisongChapter
    @State private var isExpanded = true

    private var children: [MindmapNode] { node.children ?? [] }
    private var card: BeisongCard? {
        guard node.kind == "item" else { return nil }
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
                    NavigationLink(destination: BeisongCardDetailView(chapter: chapter, card: card)) {
                        nodeLabel
                    }
                } else {
                    nodeLabel
                }
            }
            .padding(.vertical, 3)
            if isExpanded {
                ForEach(children) { child in
                    OutlineNodeView(node: child, chapter: chapter)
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
