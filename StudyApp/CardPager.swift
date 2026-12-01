import SwiftUI

// MARK: - v2.2.0 详情页翻页器
///
/// 详情页不再是单张卡，而是一个翻页器：同章内按顺序切卡，
///
/// - 顶部「< 上一张 / 下一张 >」按钮 + 左右滑动都能切卡；
/// - 切卡只在详情页内部换内容，不动导航栈 —— 返回永远回到进入详情页之前的界面；
/// - 切卡后新卡默认收起（按「卡片默认状态」设置，默认收起），自测状态不带过去，背过跟着每张卡走；
/// - 切换动画是原生转场（0.22s），内容已在内存里、切换时不解码图片不重算布局，ProMotion 上按 120Hz 走；
/// - 自测按浏览器重做：只遮这一张卡的正文（整块答案区隐藏，只留标题），点遮住块显示答案，
///   再点自测退出；自测是临时状态不持久化，背过是另外的持久勾选，两者独立。

// MARK: - 上一张 / 下一张栏

struct PrevNextBar: View {
    let index: Int
    let total: Int
    let onPrev: () -> Void
    let onNext: () -> Void

    var body: some View {
        HStack {
            Button("< 上一张", action: onPrev)
                .appFont(14, .semibold)
                .foregroundColor(AppTheme.blue)
                .disabled(index <= 0)
                .opacity(index <= 0 ? 0.35 : 1)
            Spacer()
            Text("\(index + 1) / \(total)")
                .appFont(13)
                .foregroundColor(AppTheme.secondaryText)
            Spacer()
            Button("下一张 >", action: onNext)
                .appFont(14, .semibold)
                .foregroundColor(AppTheme.blue)
                .disabled(index >= total - 1)
                .opacity(index >= total - 1 ? 0.35 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.cardBackground)
    }
}

// MARK: - 教基卡片详情翻页器

struct BeisongCardPagerView: View {
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    let chapter: BeisongChapter
    @Binding var currentCardId: String?

    @State private var index: Int
    /// nil = 跟随全局自测；切卡后重置回 nil（自测不带过去）
    @State private var quizOverride: Bool?
    @State private var revealed = false
    @State private var expandedOverride: Bool?
    @State private var dragOffset: CGFloat = 0
    @State private var slideEdge: Edge = .trailing

    private var cards: [BeisongCard] { chapter.cards }
    private var card: BeisongCard { cards[index] }
    private var isQuizzing: Bool { quizOverride ?? progressStore.selfTest }
    private var isMasked: Bool { isQuizzing && !revealed }
    /// 卡片默认状态（设置）：收起只看总括 / 展开全文；切卡后回到默认。
    private var isExpanded: Bool { expandedOverride ?? (display.cardDefault == .expanded) }

    init(chapter: BeisongChapter, initialCardId: String, currentCardId: Binding<String?>) {
        self.chapter = chapter
        self._currentCardId = currentCardId
        self._index = State(initialValue: chapter.cards.firstIndex(where: { $0.id == initialCardId }) ?? 0)
    }

    var body: some View {
        if cards.isEmpty {
            Text("本章没有卡片")
                .foregroundColor(AppTheme.secondaryText)
                .navigationTitle(chapter.title)
                .navigationBarTitleDisplayMode(.inline)
        } else {
            VStack(spacing: 0) {
                PrevNextBar(index: index, total: cards.count,
                            onPrev: { goTo(index - 1) }, onNext: { goTo(index + 1) })
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        answerBody
                    }
                    .padding(16)
                }
                .id(index)
                .transition(.asymmetric(insertion: .move(edge: slideEdge).combined(with: .opacity),
                                        removal: .opacity))
                .animation(.easeOut(duration: 0.22), value: index)
                .offset(x: dragOffset)
                .simultaneousGesture(drag)
                .background(AppTheme.pageBackground)
            }
            .background(AppTheme.pageBackground)
            .navigationTitle(card.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // 自测和背过是两个独立的 ToolbarItem（v2.1.0 把两个按钮塞进一个 HStack，
                // 点自测会实际切到背过打勾；分开后各自只管自己）。
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(isQuizzing ? "退出自测" : "自测") {
                        quizOverride = isQuizzing ? false : true
                        revealed = false
                    }
                    .buttonStyle(.plain)
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.blue)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    CheckButton(checked: progressStore.isChecked(card.id)) {
                        progressStore.toggle(card.id)
                    }
                }
            }
            .onAppear { currentCardId = card.id }
            .onChange(of: index) { _ in
                resetForNewCard()
                currentCardId = card.id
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

    /// 答案区：收起只显示总括 + 口诀，展开出分节 + 易错点（和浏览器同款）；
    /// 自测时整块答案区遮住（只留标题），点遮住块显示答案。
    @ViewBuilder
    private var answerBody: some View {
        if isMasked {
            MaskedPlaceholder { revealed = true }
        } else if let mm = card.mindmap {
            if isExpanded {
                MindmapSectionsView(block: mm)
                if let koujue = card.koujue, !koujue.isEmpty {
                    NoteBlock(title: "口诀", text: koujue)
                }
                if let yihun = card.yihun, !yihun.isEmpty {
                    NoteBlock(title: "易混", text: yihun)
                }
                Button("收起") { expandedOverride = false }
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.blue)
            } else {
                CollapsedMindmapView(block: mm, koujue: card.koujue) {
                    expandedOverride = true
                }
            }
        } else {
            // 短卡（无导图）：全文直接显示，不设展开按钮（和网页同款）
            if !card.detail.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(card.detail.indices, id: \.self) { di in
                        HStack(alignment: .top, spacing: 6) {
                            Text("•").foregroundColor(AppTheme.blue)
                            Text(card.detail[di]).appFont(14, .medium)
                        }
                    }
                }
            }
            Text(card.body)
                .appFont(15, .medium)
                .lineSpacing(4)
            if let yihun = card.yihun, !yihun.isEmpty {
                NoteBlock(title: "易混", text: yihun)
            }
            if let koujue = card.koujue, !koujue.isEmpty {
                NoteBlock(title: "口诀", text: koujue)
            }
        }
    }

    // MARK: 翻页

    private func resetForNewCard() {
        quizOverride = nil
        revealed = false
        expandedOverride = nil
        dragOffset = 0
    }

    private func goTo(_ newIndex: Int) {
        guard newIndex >= 0, newIndex < cards.count, newIndex != index else { return }
        slideEdge = newIndex > index ? .trailing : .leading
        withAnimation(.easeOut(duration: 0.22)) {
            dragOffset = 0
            index = newIndex
        }
    }

    /// 左右滑动：横向为主才接（竖向留给滚动）；左缘 30pt 内不接，让系统返回手势优先。
    private var drag: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .local)
            .onChanged { value in
                guard value.startLocation.x > 30 else { return }
                let dx = value.translation.width
                guard abs(dx) > abs(value.translation.height) else { return }
                dragOffset = dx
            }
            .onEnded { value in
                guard value.startLocation.x > 30 else {
                    withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                    return
                }
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                if (dx < -60 || predicted < -140) && index < cards.count - 1 {
                    goTo(index + 1)
                } else if (dx > 60 || predicted > 140) && index > 0 {
                    goTo(index - 1)
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                }
            }
    }
}

// MARK: - 体育卡片详情翻页器（与教基翻页器同款：上一张/下一张 + 左右滑动 + 单张自测）

struct TiyuCardPagerView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    let cards: [TiyuCard]
    @Binding var currentCardId: String?

    @State private var index: Int
    @State private var quizOverride: Bool?
    @State private var revealed = false
    @State private var expandedOverride: Bool?
    @State private var dragOffset: CGFloat = 0
    @State private var slideEdge: Edge = .trailing

    private var card: TiyuCard { cards[index] }
    private var isQuizzing: Bool { quizOverride ?? progressStore.selfTest }
    private var isMasked: Bool { isQuizzing && !revealed }
    private var isExpanded: Bool { expandedOverride ?? (display.cardDefault == .expanded) }

    init(cards: [TiyuCard], initialCardId: String, currentCardId: Binding<String?>) {
        self.cards = cards
        self._currentCardId = currentCardId
        self._index = State(initialValue: cards.firstIndex(where: { $0.id == initialCardId }) ?? 0)
    }

    /// 给一张卡建翻页器：翻页范围是该卡所在小节的全部卡（文件顺序）。
    static func pager(for card: TiyuCard, contentStore: ContentStore, currentCardId: Binding<String?>) -> TiyuCardPagerView {
        TiyuCardPagerView(cards: contentStore.tiyuCards(subject: card.subject, subchapter: card.subchapter),
                          initialCardId: card.id, currentCardId: currentCardId)
    }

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
        if cards.isEmpty {
            Text("本小节没有卡片")
                .foregroundColor(AppTheme.secondaryText)
                .navigationTitle("学科体育")
                .navigationBarTitleDisplayMode(.inline)
        } else {
            VStack(spacing: 0) {
                PrevNextBar(index: index, total: cards.count,
                            onPrev: { goTo(index - 1) }, onNext: { goTo(index + 1) })
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        answerBody
                    }
                    .padding(16)
                }
                .id(index)
                .transition(.asymmetric(insertion: .move(edge: slideEdge).combined(with: .opacity),
                                        removal: .opacity))
                .animation(.easeOut(duration: 0.22), value: index)
                .offset(x: dragOffset)
                .simultaneousGesture(drag)
                .background(AppTheme.pageBackground)
            }
            .background(AppTheme.pageBackground)
            .navigationTitle(card.type)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(isQuizzing ? "退出自测" : "自测") {
                        quizOverride = isQuizzing ? false : true
                        revealed = false
                    }
                    .buttonStyle(.plain)
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.blue)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    CheckButton(checked: progressStore.isChecked(card.id)) {
                        progressStore.toggle(card.id)
                    }
                }
            }
            .onAppear { currentCardId = card.id }
            .onChange(of: index) { _ in
                resetForNewCard()
                currentCardId = card.id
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

    /// 答案区：收起只显示总括 + 口诀，展开出分节 + 易错点；自测时整块答案区遮住（只留标题）。
    /// 判断题的题干是题目本身，自测时照常显示，只遮答案。
    @ViewBuilder
    private var answerBody: some View {
        if card.kind == "pd" {
            Text(card.statement ?? "")
                .appFont(15, .medium)
            if isMasked {
                MaskedPlaceholder { revealed = true }
            } else {
                Text((card.correct ?? false) ? "√ 正确" : "× 错误")
                    .appFont(16, .bold)
                    .foregroundColor((card.correct ?? false) ? .green : .red)
                if let exp = card.explanation, !exp.isEmpty {
                    Text(exp)
                        .appFont(14, .medium)
                        .lineSpacing(4)
                }
                if let src = card.source, !src.isEmpty,
                   let srcCard = contentStore.tiyuCard(id: src) {
                    NavigationLink(destination: TiyuCardPagerView.pager(for: srcCard, contentStore: contentStore, currentCardId: .constant(nil))) {
                        Text("改编自：" + srcCard.displayTitle)
                            .appFont(13)
                            .foregroundColor(AppTheme.blue)
                    }
                }
            }
        } else if card.kind == "tk_jdg" {
            if isMasked {
                MaskedPlaceholder { revealed = true }
            } else if let mark = judgeMark {
                Text(mark ? "√ 正确" : "× 错误")
                    .appFont(16, .bold)
                    .foregroundColor(mark ? .green : .red)
            }
        } else if let mm = card.mindmap {
            if isMasked {
                MaskedPlaceholder { revealed = true }
            } else if isExpanded {
                MindmapSectionsView(block: mm)
                if let mnem = card.mnem, !mnem.isEmpty {
                    NoteBlock(title: "口诀", text: mnem)
                }
                Button("收起") { expandedOverride = false }
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.blue)
            } else {
                CollapsedMindmapView(block: mm, koujue: card.mnem) {
                    expandedOverride = true
                }
            }
        } else if let lines = card.lines, !lines.isEmpty {
            if isMasked {
                MaskedPlaceholder { revealed = true }
            } else if isExpanded {
                AnswerLinesView(lines: lines)
                Button("收起") { expandedOverride = false }
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.blue)
            } else {
                AnswerLinesView(lines: Array(lines.prefix(2)))
                Button("展开全文") { expandedOverride = true }
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.blue)
            }
        } else if !card.answer.isEmpty {
            if isMasked {
                MaskedPlaceholder { revealed = true }
            } else if isExpanded {
                Text(card.answer)
                    .appFont(15, .medium)
                    .lineSpacing(4)
                Button("收起") { expandedOverride = false }
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.blue)
            } else {
                Text(card.answer)
                    .appFont(15, .medium)
                    .lineSpacing(4)
                    .lineLimit(3)
                Button("展开全文") { expandedOverride = true }
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.blue)
            }
        } else {
            Text("这道题的答案在原资料里就是空的（和网页上一样），等你用书核对后再补。")
                .appFont(13)
                .foregroundColor(AppTheme.secondaryText)
        }
        // 以下是不进答案区的附加块：自测时不显示（口诀/易错点是答案内容，展开后才出）。
        if !isMasked {
            if let warn = card.warn, !warn.isEmpty {
                Text(warn)
                    .appFont(13)
                    .padding(12)
                    .background(AppTheme.warnBackground)
                    .cornerRadius(10)
            }
            if card.mindmap == nil,
               let mnem = card.mnem, !mnem.isEmpty {
                NoteBlock(title: "口诀", text: mnem)
            }
            if card.kind == "pd" || card.kind == "tk_jdg" || isExpanded,
               let pits = card.pitfalls, !pits.isEmpty {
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
    }

    private func relatedLinks(_ ids: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("相关主观题")
                .appFont(14, .bold)
            ForEach(ids, id: \.self) { rid in
                if let rc = contentStore.tiyuCard(id: "zg-" + rid) {
                    NavigationLink(destination: TiyuCardPagerView.pager(for: rc, contentStore: contentStore, currentCardId: .constant(nil))) {
                        Text(rc.title)
                            .appFont(13)
                            .foregroundColor(AppTheme.blue)
                    }
                }
            }
        }
    }

    // MARK: 翻页

    private func resetForNewCard() {
        quizOverride = nil
        revealed = false
        expandedOverride = nil
        dragOffset = 0
    }

    private func goTo(_ newIndex: Int) {
        guard newIndex >= 0, newIndex < cards.count, newIndex != index else { return }
        slideEdge = newIndex > index ? .trailing : .leading
        withAnimation(.easeOut(duration: 0.22)) {
            dragOffset = 0
            index = newIndex
        }
    }

    /// 左右滑动：横向为主才接（竖向留给滚动）；左缘 30pt 内不接，让系统返回手势优先。
    private var drag: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .local)
            .onChanged { value in
                guard value.startLocation.x > 30 else { return }
                let dx = value.translation.width
                guard abs(dx) > abs(value.translation.height) else { return }
                dragOffset = dx
            }
            .onEnded { value in
                guard value.startLocation.x > 30 else {
                    withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                    return
                }
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                if (dx < -60 || predicted < -140) && index < cards.count - 1 {
                    goTo(index + 1)
                } else if (dx > 60 || predicted > 140) && index > 0 {
                    goTo(index - 1)
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                }
            }
    }
}

// MARK: - 人物详情翻页器（v2.2.1：与教基/体育翻页器同款：上一张/下一张 + 左右滑动）
//
// 人物详情此前是单页（FigureDetailView），无切换；v2.2.1 起按当前视图的列表翻页：
// 时间线按当前筛选后的列表、分类按该子类、流派按该组、iPad 网格按时间线列表。
// 人物没有自测/背过状态，切卡只换内容；返回只弹一层，回列表原位置。

struct FigureDetailPagerView: View {
    let figures: [Figure]
    @Binding var currentFigureId: String?

    @State private var index: Int
    @State private var dragOffset: CGFloat = 0
    @State private var slideEdge: Edge = .trailing

    private var figure: Figure { figures[index] }

    init(figures: [Figure], initialFigureId: String, currentFigureId: Binding<String?>) {
        self.figures = figures
        self._currentFigureId = currentFigureId
        self._index = State(initialValue: figures.firstIndex(where: { $0.id == initialFigureId }) ?? 0)
    }

    var body: some View {
        if figures.isEmpty {
            Text("没有人物")
                .foregroundColor(AppTheme.secondaryText)
                .navigationTitle("人物总表")
                .navigationBarTitleDisplayMode(.inline)
        } else {
            VStack(spacing: 0) {
                PrevNextBar(index: index, total: figures.count,
                            onPrev: { goTo(index - 1) }, onNext: { goTo(index + 1) })
                FigureDetailView(figure: figure)
                    .id(index)
                    .transition(.asymmetric(insertion: .move(edge: slideEdge).combined(with: .opacity),
                                            removal: .opacity))
                    .animation(.easeOut(duration: 0.22), value: index)
                    .offset(x: dragOffset)
                    .simultaneousGesture(drag)
            }
            .background(AppTheme.pageBackground)
            .onAppear { currentFigureId = figure.id }
            .onChange(of: index) { _ in
                dragOffset = 0
                currentFigureId = figure.id
            }
        }
    }

    private func goTo(_ newIndex: Int) {
        guard newIndex >= 0, newIndex < figures.count, newIndex != index else { return }
        slideEdge = newIndex > index ? .trailing : .leading
        withAnimation(.easeOut(duration: 0.22)) {
            dragOffset = 0
            index = newIndex
        }
    }

    /// 左右滑动：横向为主才接（竖向留给滚动）；左缘 30pt 内不接，让系统返回手势优先。
    private var drag: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .local)
            .onChanged { value in
                guard value.startLocation.x > 30 else { return }
                let dx = value.translation.width
                guard abs(dx) > abs(value.translation.height) else { return }
                dragOffset = dx
            }
            .onEnded { value in
                guard value.startLocation.x > 30 else {
                    withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                    return
                }
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                if (dx < -60 || predicted < -140) && index < figures.count - 1 {
                    goTo(index + 1)
                } else if (dx > 60 || predicted > 140) && index > 0 {
                    goTo(index - 1)
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                }
            }
    }
}
