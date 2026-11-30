import SwiftUI

// MARK: - 教基页（原生）：4 部分 / 32 章 / 628 卡 + 人物总表

struct BeisongView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var searchText = ""
    @State private var selectedChapterId: String?
    @State private var selectedPart = "全部"
    /// 人物分类目录共享状态：iPad 上目录放左栏人物条目之下，点目录行让右侧人物页跳转
    @StateObject private var figuresDirState = FiguresDirectoryState()

    private var isPad: Bool { sizeClass == .regular }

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
                        Text("请在左侧选择章节")
                            .foregroundColor(AppTheme.secondaryText)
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
                        .font(.system(size: 16, weight: .semibold))
                    if chapter.star3Count >= 10 {
                        Text("★")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.red)
                    }
                }
                Text("\(chapter.cards.count) 条 · ★★★ \(chapter.star3Count) 条")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.secondaryText)
            }
            Spacer()
            Text("\(progressStore.checkedCount(in: chapter.cards.map { $0.id })) / \(chapter.cards.count)")
                .font(.system(size: 13, weight: .semibold))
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
                                        .font(.system(size: 15, weight: .semibold))
                                }
                                Text(hit.subtitle)
                                    .font(.system(size: 12))
                                    .foregroundColor(AppTheme.secondaryText)
                                if !hit.snippet.isEmpty {
                                    Text(hit.snippet)
                                        .font(.system(size: 13))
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

struct BeisongChapterCardsView: View {
    @EnvironmentObject var progressStore: ProgressStore
    let chapter: BeisongChapter

    var body: some View {
        List {
            if !chapter.overview.isEmpty {
                Text(chapter.overview)
                    .font(.system(size: 13))
                    .foregroundColor(AppTheme.secondaryText)
                    .listRowBackground(AppTheme.noteBackground)
            }
            if chapter.tree != nil {
                NavigationLink(destination: MindmapOutlineView(chapter: chapter)) {
                    Label("导图大纲", systemImage: "list.bullet.indent")
                        .font(.system(size: 15, weight: .semibold))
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
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            if !progressStore.selfTest {
                                Text(card.body)
                                    .font(.system(size: 13))
                                    .foregroundColor(AppTheme.secondaryText)
                                    .lineLimit(2)
                            }
                            Text(card.exam)
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.secondaryText)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle(chapter.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(progressStore.selfTest ? "退出自测" : "自测") {
                    progressStore.selfTest.toggle()
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(AppTheme.blue)
            }
        }
    }
}

// MARK: - 卡片详情

struct BeisongCardDetailView: View {
    @EnvironmentObject var progressStore: ProgressStore
    let chapter: BeisongChapter
    let card: BeisongCard
    @State private var revealed: Bool?

    private var hidden: Bool {
        if let revealed { return !revealed }
        return progressStore.selfTest
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let mm = card.mindmap {
                    MindmapSectionsView(block: mm, hidden: hidden)
                } else {
                    if !card.detail.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(card.detail.indices, id: \.self) { di in
                                HStack(alignment: .top, spacing: 6) {
                                    Text("•").foregroundColor(AppTheme.blue)
                                    Text(card.detail[di]).font(.system(size: 14))
                                }
                            }
                        }
                    }
                    if hidden {
                        Text("••••••")
                            .font(.system(size: 15))
                            .foregroundColor(AppTheme.secondaryText)
                    } else {
                        Text(card.body)
                            .font(.system(size: 15))
                            .lineSpacing(4)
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
                    .font(.system(size: 14, weight: .semibold))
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
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.secondaryText)
                Spacer()
                Text(chapter.title)
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.secondaryText)
            }
            Text(card.title)
                .font(.system(size: 20, weight: .bold))
        }
    }

    private func extraBlock(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(AppTheme.blue)
            Text(text)
                .font(.system(size: 14))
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
                            .font(.system(size: 12, weight: .semibold))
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
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.red)
            }
            Text(node.title)
                .font(.system(size: node.kind == "item" ? 15 : 14,
                              weight: node.kind == "item" ? .semibold : (node.kind == "group" ? .bold : .regular)))
                .foregroundColor(node.kind == "item" ? .primary : AppTheme.secondaryText)
        }
    }
}
