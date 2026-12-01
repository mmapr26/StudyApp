import SwiftUI

// MARK: - 学科体育页（原生）：21 科 / 116 子章节 / 1830 卡

struct TiyuView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore

    @State private var searchText = ""
    @State private var selectedSubjectName: String?

    /// 只按设备分栏（v2.1.0）：iPhone Pro Max 横屏误进分栏会露黑空 pane，见教基页同款修复。
    private var isPad: Bool { DeviceInfo.isPad }
    private var searching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    private var subjects: [TiyuSubject] {
        contentStore.content?.tiyu.subjects ?? []
    }

    private func cards(of subjectName: String) -> [TiyuCard] {
        contentStore.content?.tiyu.cards.filter { $0.subject == subjectName } ?? []
    }

    /// 重点科目红 ★：主观题 ★★★（stars>=3）满 15 条的科目，和网页一致（7 科）
    private func isHot(_ subjectName: String) -> Bool {
        cards(of: subjectName).filter { $0.kind == "zg" && $0.stars >= 3 }.count >= 15
    }

    var body: some View {
        Group {
            if isPad {
                NavigationSplitView {
                    sidebar
                } detail: {
                    if let name = selectedSubjectName,
                       let subject = subjects.first(where: { $0.name == name }) {
                        NavigationStack {
                            TiyuSubjectView(subject: subject)
                        }
                    } else {
                        // v2.1.0：空详情整块铺满底色 + 居中占位，不再露黑底
                        VStack(spacing: 12) {
                            Image(systemName: "sportscourt.fill")
                                .appFont(40)
                                .foregroundColor(AppTheme.secondaryText)
                            Text("请在左侧选择科目")
                                .appFont(15)
                                .foregroundColor(AppTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(AppTheme.pageBackground)
                    }
                }
            } else {
                NavigationStack {
                    subjectList
                        .navigationTitle("学科体育")
                        .searchable(text: $searchText, prompt: "搜卡片标题或正文")
                }
            }
        }
    }

    private var sidebar: some View {
        List(selection: $selectedSubjectName) {
            if searching {
                searchResults
            } else {
                ForEach(subjects) { subject in
                    subjectRow(subject)
                        .tag(subject.name)
                }
            }
        }
        .pageListStyle()
        .navigationTitle("学科体育")
        .searchable(text: $searchText, prompt: "搜卡片标题或正文")
    }

    private var subjectList: some View {
        List {
            if searching {
                searchResults
            } else {
                ForEach(subjects) { subject in
                    NavigationLink(destination: TiyuSubjectView(subject: subject)) {
                        subjectRow(subject)
                    }
                }
            }
        }
        .pageListStyle()
    }

    private func subjectRow(_ subject: TiyuSubject) -> some View {
        let cards = cards(of: subject.name)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(subject.name)
                        .appFont(16, .semibold)
                    if isHot(subject.name) {
                        Text("★")
                            .appFont(12, .bold)
                            .foregroundColor(.red)
                    }
                }
                Text("\(subject.subchapters.count) 节 · \(cards.count) 卡")
                    .appFont(12)
                    .foregroundColor(AppTheme.secondaryText)
            }
            Spacer()
            Text("\(progressStore.checkedCount(in: cards.map { $0.id })) / \(cards.count)")
                .appFont(13, .semibold)
                .foregroundColor(AppTheme.blue)
        }
        .padding(.vertical, 2)
    }

    // MARK: 搜索（标题命中在前，星级 / 高频优先，最多 50 条）

    private var searchResults: some View {
        let hits = searchTiyu(searchText)
        return Group {
            if hits.isEmpty {
                Text("没有找到相关卡片")
                    .foregroundColor(AppTheme.secondaryText)
            } else {
                ForEach(hits) { hit in
                    if let card = contentStore.tiyuCard(id: hit.cardId) {
                        NavigationLink(destination: TiyuCardDetailView(card: card)) {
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

    private func searchTiyu(_ query: String) -> [SearchHit] {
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
            hits.append(SearchHit(cardId: card.id, title: titleText,
                                  subtitle: "\(card.subject) · \(card.subchapter)",
                                  stars: card.stars, titleHit: titleHit, snippet: snippet))
        }
        hits.sort {
            if $0.titleHit != $1.titleHit { return $0.titleHit }
            if $0.stars != $1.stars { return $0.stars > $1.stars }
            return $0.title < $1.title
        }
        return Array(hits.prefix(50))
    }
}

// MARK: - 科目内子章节列表
///
/// v2.1.0：iPad 子章节也走卡片网格（设置里选了列表才回单列）；iPhone 永远单列列表。

struct TiyuSubjectView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    let subject: TiyuSubject

    private func cards(of subchapter: String) -> [TiyuCard] {
        contentStore.content?.tiyu.cards.filter { $0.subject == subject.name && $0.subchapter == subchapter } ?? []
    }

    /// iPad 卡片网格（设置里选了列表才回单列）；iPhone 永远单列列表。
    private var useGrid: Bool { DeviceInfo.isPad && display.padLayout != .list }

    var body: some View {
        Group {
            if useGrid {
                GeometryReader { geo in
                    ScrollView {
                        LazyVGrid(columns: cardGridColumns(layout: display.padLayout, width: geo.size.width, spacing: 12), spacing: 12) {
                            ForEach(subject.subchapters) { sub in
                                let cards = cards(of: sub.name)
                                NavigationLink(destination: TiyuSubchapterCardsView(subject: subject, subchapterName: sub.name)) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(sub.name)
                                            .appFont(15, .semibold)
                                            .lineLimit(2)
                                        Text("\(cards.count) 卡")
                                            .appFont(12)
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
                        .padding(16)
                    }
                    .background(AppTheme.pageBackground)
                }
            } else {
                List {
                    ForEach(subject.subchapters) { sub in
                        let cards = cards(of: sub.name)
                        NavigationLink(destination: TiyuSubchapterCardsView(subject: subject, subchapterName: sub.name)) {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(sub.name)
                                        .appFont(15, .semibold)
                                    Text("\(cards.count) 卡")
                                        .appFont(12)
                                        .foregroundColor(AppTheme.secondaryText)
                                }
                                Spacer()
                                Text("\(progressStore.checkedCount(in: cards.map { $0.id })) / \(cards.count)")
                                    .appFont(13, .semibold)
                                    .foregroundColor(AppTheme.blue)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .pageListStyle()
            }
        }
        .navigationTitle(subject.name)
        .navigationBarTitleDisplayMode(.inline)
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

    private var cards: [TiyuCard] {
        contentStore.content?.tiyu.cards.filter { $0.subject == subject.name && $0.subchapter == subchapterName } ?? []
    }

    /// iPad 卡片网格（设置里选了列表才回单列）；iPhone 永远单列列表。
    private var useGrid: Bool { DeviceInfo.isPad && display.padLayout != .list }

    private func section(_ title: String, cards: [TiyuCard]) -> some View {
        Section(title) {
            ForEach(cards) { card in
                NavigationLink(destination: TiyuCardDetailView(card: card)) {
                    TiyuCardRow(card: card)
                }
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
                    NavigationLink(destination: TiyuCardDetailView(card: card)) {
                        TiyuCardRow(card: card)
                            .padding(display.density == .compact ? 10 : 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .studyCard()
                    }
                    .buttonStyle(.plain)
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
                }
            } else {
                List {
                    if !k18.isEmpty { section("18考点速记 · 华图《考前30分》", cards: k18) }
                    if !obj.isEmpty { section("客观题", cards: obj) }
                    if !jdg.isEmpty { section("判断", cards: jdg) }
                    if !qa.isEmpty { section("问答", cards: qa) }
                }
                .pageListStyle()
            }
        }
        .navigationTitle(subchapterName)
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

struct TiyuCardRow: View {
    @EnvironmentObject var progressStore: ProgressStore
    let card: TiyuCard

    var body: some View {
        HStack(spacing: 10) {
            CheckButton(checked: progressStore.isChecked(card.id)) {
                progressStore.toggle(card.id)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    StarBadge(stars: card.stars)
                    if card.kind == "k18" {
                        Text("18考点")
                            .appFont(11, .bold)
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AppTheme.blue)
                            .cornerRadius(6)
                    }
                    Text(card.displayTitle)
                        .appFont(15, .semibold)
                }
                if !progressStore.selfTest {
                    Text(card.previewText)
                        .appFont(13)
                        .foregroundColor(AppTheme.secondaryText)
                        .lineLimit(2)
                }
                HStack(spacing: 8) {
                    Text(card.type)
                        .appFont(11)
                    if !card.freq.isEmpty {
                        Text(card.freq)
                            .appFont(11)
                            .foregroundColor(card.freq == "高频" ? .red : AppTheme.secondaryText)
                    }
                }
                .foregroundColor(AppTheme.secondaryText)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 体育卡片详情

struct TiyuCardDetailView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    let card: TiyuCard
    @State private var revealed: Bool?
    @State private var expanded: Bool?

    private var hidden: Bool {
        if let revealed { return !revealed }
        return progressStore.selfTest
    }

    /// 卡片默认状态（设置）：收起只看总括 / 展开全文；点一次后以本次操作为准。
    private var isExpanded: Bool { expanded ?? (display.cardDefault == .expanded) }

    /// TK-1031 这类判断题：答案在题干末尾的 √ / ×
    private var judgeMark: Bool? {
        guard card.kind == "tk_jdg" else { return nil }
        if card.title.hasSuffix("√") { return true }
        if card.title.hasSuffix("×") { return false }
        return nil
    }

    private var judgeStatement: String {
        var t = card.title
        if t.hasSuffix("√") || t.hasSuffix("×") { t = String(t.dropLast()) }
        return t
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if card.kind == "pd" {
                    pdBody
                } else if card.kind == "tk_jdg" {
                    if hidden {
                        Text("••••••")
                            .appFont(15)
                            .foregroundColor(AppTheme.secondaryText)
                    } else if let mark = judgeMark {
                        Text(mark ? "√ 正确" : "× 错误")
                            .appFont(16, .bold)
                            .foregroundColor(mark ? .green : .red)
                    }
                } else if let mm = card.mindmap {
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
                } else if let lines = card.lines, !lines.isEmpty {
                    if isExpanded {
                        AnswerLinesView(lines: lines, hidden: hidden)
                        Button("收起") { expanded = false }
                            .appFont(14, .semibold)
                            .foregroundColor(AppTheme.blue)
                    } else {
                        AnswerLinesView(lines: Array(lines.prefix(2)), hidden: hidden)
                        Button("展开全文") { expanded = true }
                            .appFont(14, .semibold)
                            .foregroundColor(AppTheme.blue)
                    }
                } else if !card.answer.isEmpty {
                    if hidden {
                        Text("••••••")
                            .appFont(15)
                            .foregroundColor(AppTheme.secondaryText)
                    } else if isExpanded {
                        Text(card.answer)
                            .appFont(15)
                            .lineSpacing(4)
                    } else {
                        Text(card.answer)
                            .appFont(15)
                            .lineSpacing(4)
                            .lineLimit(3)
                        Button("展开全文") { expanded = true }
                            .appFont(14, .semibold)
                            .foregroundColor(AppTheme.blue)
                    }
                } else {
                    Text("这道题的答案在原资料里就是空的（和网页上一样），等你用书核对后再补。")
                        .appFont(13)
                        .foregroundColor(AppTheme.secondaryText)
                }
                if let warn = card.warn, !warn.isEmpty {
                    Text(warn)
                        .appFont(13)
                        .padding(12)
                        .background(AppTheme.warnBackground)
                        .cornerRadius(10)
                }
                if let mnem = card.mnem, !mnem.isEmpty {
                    Text(mnem)
                        .appFont(13)
                        .padding(12)
                        .background(AppTheme.noteBackground)
                        .cornerRadius(10)
                }
                if let pits = card.pitfalls, !pits.isEmpty {
                    PitfallsView(pitfalls: pits)
                }
                if let kp = card.knowledgePoint, !kp.isEmpty {
                    Text("知识点：" + kp)
                        .appFont(12)
                        .foregroundColor(AppTheme.secondaryText)
                }
                if let related = card.relatedIds, !related.isEmpty {
                    relatedLinks(related)
                }
            }
            .padding(16)
        }
        .background(AppTheme.pageBackground)
        .navigationTitle(card.type)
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
                StarBadge(stars: card.stars)
                Text(card.type)
                    .appFont(12)
                    .foregroundColor(AppTheme.secondaryText)
                if !card.freq.isEmpty {
                    Text(card.freq)
                        .appFont(12, .semibold)
                        .foregroundColor(card.freq == "高频" ? .red : AppTheme.secondaryText)
                }
                Spacer()
                Text("\(card.subject) · \(card.subchapter)")
                    .appFont(12)
                    .foregroundColor(AppTheme.secondaryText)
            }
            Text(card.kind == "tk_jdg" ? judgeStatement : card.displayTitle)
                .appFont(18, .bold)
        }
    }

    private var pdBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(card.statement ?? "")
                .appFont(15)
            if hidden {
                Text("••••••")
                    .appFont(15)
                    .foregroundColor(AppTheme.secondaryText)
            } else {
                Text((card.correct ?? false) ? "√ 正确" : "× 错误")
                    .appFont(16, .bold)
                    .foregroundColor((card.correct ?? false) ? .green : .red)
                if let exp = card.explanation, !exp.isEmpty {
                    Text(exp)
                        .appFont(14)
                        .lineSpacing(4)
                }
                if let src = card.source, !src.isEmpty,
                   let srcCard = contentStore.tiyuCard(id: src) {
                    NavigationLink(destination: TiyuCardDetailView(card: srcCard)) {
                        Text("改编自：" + srcCard.displayTitle)
                            .appFont(13)
                            .foregroundColor(AppTheme.blue)
                    }
                }
            }
        }
    }

    private func relatedLinks(_ ids: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("相关主观题")
                .appFont(14, .bold)
            ForEach(ids, id: \.self) { rid in
                if let rc = contentStore.tiyuCard(id: "zg-" + rid) {
                    NavigationLink(destination: TiyuCardDetailView(card: rc)) {
                        Text(rc.title)
                            .appFont(13)
                            .foregroundColor(AppTheme.blue)
                    }
                }
            }
        }
    }
}
