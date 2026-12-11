import Foundation

// MARK: - 卡片对比（用户 2026-12-10 拍板方案）
//
// 对比篮：任意卡片（教基 / 体育 / 人物）点「对比」小图标加入篮子，上限 6 张；
// 底部浮动细栏显示已选缩略名，选够 2 张点「开始对比」进对比页。
// 篮子退出对比页后保留（本机持久化，重启 App 也在）。
// 对比页只用卡片原文与原有分节，不新建内容、不做 AI 生成对比表。

enum CompareItemKind: String, Codable {
    case beisong
    case tiyu
    case figure
}

/// 篮子里的一项：只存引用 + 标题/星级快照（细栏展示用），正文进对比页时按引用现取。
struct CompareItemRef: Codable, Identifiable, Equatable {
    let kind: CompareItemKind
    /// 教基/体育 = 卡片 id；人物 = 姓名（Figure.id 即姓名）。
    let cardId: String
    let title: String
    let stars: Int

    /// 全局唯一键（同名人物与卡片 id 不会撞）。
    var refKey: String { kind.rawValue + ":" + cardId }
    var id: String { refKey }

    static func beisong(_ card: BeisongCard) -> CompareItemRef {
        CompareItemRef(kind: .beisong, cardId: card.id, title: card.title, stars: card.level)
    }
    static func tiyu(_ card: TiyuCard) -> CompareItemRef {
        CompareItemRef(kind: .tiyu, cardId: card.id, title: card.displayTitle, stars: card.stars)
    }
    static func figure(_ figure: Figure) -> CompareItemRef {
        CompareItemRef(kind: .figure, cardId: figure.name, title: figure.name, stars: figure.importanceStars)
    }
}

@MainActor
final class CompareBasketStore: ObservableObject {
    /// 对比上限（用户 2026-12-10 改定：6 张）。
    static let maxCount = 6

    @Published private(set) var refs: [CompareItemRef] = []
    /// 加满被拒的计数：ContentView 监听它弹「最多对比 6 张」提示（每次 +1 弹一次）。
    @Published private(set) var fullNoticeCount = 0
    /// 从「对比」目录恢复打开的请求计数：ContentView 监听它弹对比页。
    @Published private(set) var openRequestCount = 0

    private let defaultsKey = "compare.basket.v1"

    init() {
        // UI 测试隔离：对比篮浮栏会盖住刷题确认按钮，刷题用例启动时清篮
        if ProcessInfo.processInfo.arguments.contains("-uitest-clear-compare-basket") {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
            return
        }
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode([CompareItemRef].self, from: data) {
            refs = Array(saved.prefix(Self.maxCount))
        }
    }

    func contains(_ ref: CompareItemRef) -> Bool {
        refs.contains { $0.refKey == ref.refKey }
    }

    /// 点对比图标：在篮子里就移出，不在就加入；满了拒绝并触发满额提示。
    /// 返回操作后该卡是否在篮子里。
    @discardableResult
    func toggle(_ ref: CompareItemRef) -> Bool {
        if let idx = refs.firstIndex(where: { $0.refKey == ref.refKey }) {
            refs.remove(at: idx)
            persist()
            return false
        }
        guard refs.count < Self.maxCount else {
            fullNoticeCount += 1
            return false
        }
        refs.append(ref)
        persist()
        return true
    }

    func remove(refKey: String) {
        refs.removeAll { $0.refKey == refKey }
        persist()
    }

    func clear() {
        refs.removeAll()
        persist()
    }

    /// 换位（对比页栏头长按拖动）：把 from 处的卡移到 to 处。
    func move(from source: Int, to destination: Int) {
        guard refs.indices.contains(source), refs.indices.contains(destination), source != destination else { return }
        let item = refs.remove(at: source)
        refs.insert(item, at: destination)
        persist()
    }

    /// 换卡（点栏头名字选新卡）：替换 index 处的卡；新卡已在篮子别处时不替换（防重复）。
    func replace(at index: Int, with ref: CompareItemRef) {
        guard refs.indices.contains(index) else { return }
        if let existing = refs.firstIndex(where: { $0.refKey == ref.refKey }), existing != index { return }
        refs[index] = ref
        persist()
    }

    /// 恢复一条已保存对比：篮子换成保存的组合、排列模式写回
    /// （CompareView 的 @AppStorage 同键），并请求 ContentView 打开对比页。
    func restore(refs savedRefs: [CompareItemRef], modeRaw: String) {
        refs = Array(savedRefs.prefix(Self.maxCount))
        persist()
        UserDefaults.standard.set(modeRaw, forKey: "compare.layoutMode")
        openRequestCount += 1
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(refs) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}

// MARK: - 已保存对比（「对比」目录）
//
// 对比页点「保存」把当前组合 + 排列模式存下来，自动名 = 卡名拼接
// （如「杜威 × 赫尔巴特」），可改名；目录入口在教基/体育目录侧栏顶部，
// 点一条直接恢复当时的组合与模式打开对比页。教基与体育的卡共用一个目录。

struct SavedCompare: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var refs: [CompareItemRef]
    /// 排列模式（CompareLayoutMode 的 rawValue：columns / grid）。
    var modeRaw: String
    var createdAt: Date
}

@MainActor
final class SavedCompareStore: ObservableObject {
    @Published private(set) var items: [SavedCompare] = []

    private let defaultsKey = "compare.saved.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode([SavedCompare].self, from: data) {
            items = saved
        }
    }

    /// 自动名：卡名以「 × 」拼接；超过 3 张时用前两张 + 「等 N 张」收尾，防名字过长。
    static func autoName(for refs: [CompareItemRef]) -> String {
        let titles = refs.map { $0.title }
        if titles.count <= 3 {
            return titles.joined(separator: " × ")
        }
        return titles.prefix(2).joined(separator: " × ") + " 等 \(titles.count) 张"
    }

    func save(name: String, refs: [CompareItemRef], modeRaw: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        items.insert(SavedCompare(
            id: UUID(),
            name: trimmed.isEmpty ? Self.autoName(for: refs) : trimmed,
            refs: refs,
            modeRaw: modeRaw,
            createdAt: Date()
        ), at: 0)
        persist()
    }

    func delete(id: UUID) {
        items.removeAll { $0.id == id }
        persist()
    }

    func rename(id: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].name = trimmed
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}

// MARK: - 对比内容（原文分节提取 + 对位）
//
// 每张卡按它原有的分节拆成 (标题, 文本行) 列表；对比页把所有卡的分节标题
// 按首次出现顺序取并集对位排列，某张卡没有的分节显示「无此项」，不硬凑。

struct CompareSection: Identifiable, Equatable {
    let heading: String
    let lines: [String]
    var id: String { heading }
}

struct CompareCardContent: Identifiable, Equatable {
    let ref: CompareItemRef
    let title: String
    let stars: Int
    let sections: [CompareSection]
    var id: String { ref.refKey }

    func lines(for heading: String) -> [String]? {
        sections.first { $0.heading == heading }?.lines
    }
}

/// 分节标题并集：按篮子顺序逐卡扫描，各卡内按原分节顺序，首次出现先排。
func compareAlignedHeadings(_ cards: [CompareCardContent]) -> [String] {
    var seen = Set<String>()
    var out: [String] = []
    for card in cards {
        for section in card.sections where !seen.contains(section.heading) {
            seen.insert(section.heading)
            out.append(section.heading)
        }
    }
    return out
}

/// 导图式卡片（教基/体育共用）的分节提取：总览（branches）+ 各分节分点。
private func mindmapSections(_ block: MindmapBlock) -> [CompareSection] {
    var sections: [CompareSection] = []
    if !block.branches.isEmpty {
        sections.append(CompareSection(heading: "总览", lines: [block.branches.joined(separator: " · ")]))
    }
    for section in block.sections {
        var lines: [String] = []
        for point in section.points {
            lines.append(point.label.isEmpty ? point.text : "\(point.label)：\(point.text)")
            if let examples = point.examples {
                for eg in examples { lines.append("例：\(eg)") }
            }
        }
        if !lines.isEmpty {
            sections.append(CompareSection(heading: section.heading, lines: lines))
        }
    }
    return sections
}

/// 教基卡 → 对比内容（读本机文字覆盖后的生效内容，与详情页同口径）。
@MainActor
func compareContent(beisong card: BeisongCard, overrides: CardOverridesStore?) -> CompareCardContent {
    var sections: [CompareSection] = []
    if let mm = card.mindmap {
        let eff = overrides?.effectiveMindmap(mm, cardId: card.id) ?? mm
        sections += mindmapSections(eff)
    } else {
        var lines = overrides?.effectiveDetail(card) ?? card.detail
        let body = overrides?.effectiveBody(card) ?? card.body
        if !body.isEmpty { lines.append(body) }
        if !lines.isEmpty {
            sections.append(CompareSection(heading: "正文", lines: lines))
        }
    }
    if let koujue = overrides?.effectiveKoujue(card) ?? card.koujue, !koujue.isEmpty {
        sections.append(CompareSection(heading: "口诀", lines: [koujue]))
    }
    if let yihun = overrides?.effectiveYihun(card) ?? card.yihun, !yihun.isEmpty {
        sections.append(CompareSection(heading: "易混", lines: [yihun]))
    }
    return CompareCardContent(ref: .beisong(card), title: card.title, stars: card.level, sections: sections)
}

/// 体育卡 → 对比内容（与详情页 answerBody 同口径拆分）。
@MainActor
func compareContent(tiyu card: TiyuCard, overrides: CardOverridesStore?) -> CompareCardContent {
    var sections: [CompareSection] = []
    if card.kind == "pd" {
        if let statement = card.statement, !statement.isEmpty {
            sections.append(CompareSection(heading: "题干", lines: [statement]))
        }
        sections.append(CompareSection(heading: "答案", lines: [(card.correct ?? false) ? "√ 正确" : "× 错误"]))
        if let exp = overrides?.effectiveExplanation(card) ?? card.explanation, !exp.isEmpty {
            sections.append(CompareSection(heading: "解析", lines: [exp]))
        }
    } else if card.kind == "tk_jdg" {
        var stem = card.title
        var mark: String?
        if stem.hasSuffix("√") { mark = "√ 正确"; stem = String(stem.dropLast()) }
        if stem.hasSuffix("×") { mark = "× 错误"; stem = String(stem.dropLast()) }
        sections.append(CompareSection(heading: "题干", lines: [stem]))
        if let mark {
            sections.append(CompareSection(heading: "答案", lines: [mark]))
        }
    } else if let mm = card.mindmap {
        let eff = overrides?.effectiveMindmap(mm, cardId: card.id) ?? mm
        sections += mindmapSections(eff)
    } else if let lines = card.lines, !lines.isEmpty {
        let eff = overrides?.effectiveLines(lines, cardId: card.id) ?? lines
        var out: [String] = []
        for line in eff {
            out.append(line.text)
            for eg in line.examples { out.append("例：\(eg)") }
        }
        if !out.isEmpty {
            sections.append(CompareSection(heading: "答案", lines: out))
        }
    } else {
        let answer = overrides?.effectiveAnswer(card) ?? card.answer
        if !answer.isEmpty {
            sections.append(CompareSection(heading: "答案", lines: [answer]))
        }
    }
    if let warn = overrides?.effectiveWarn(card) ?? card.warn, !warn.isEmpty {
        sections.append(CompareSection(heading: "提醒", lines: [warn]))
    }
    if card.mindmap == nil || sections.allSatisfy({ $0.heading != "口诀" }) {
        if let mnem = overrides?.effectiveMnem(card) ?? card.mnem, !mnem.isEmpty {
            sections.append(CompareSection(heading: "口诀", lines: [mnem]))
        }
    }
    if let pitfalls = card.pitfalls, !pitfalls.isEmpty {
        sections.append(CompareSection(heading: "易错点", lines: pitfalls))
    }
    if let kp = card.knowledgePoint, !kp.isEmpty {
        sections.append(CompareSection(heading: "知识点", lines: [kp]))
    }
    return CompareCardContent(ref: .tiyu(card), title: card.displayTitle, stars: card.stars, sections: sections)
}

/// 人物卡 → 对比内容（与人物详情页同款分节：简介/主要观点/关键词/常考角度/答题表述/注意点）。
func compareContent(figure: Figure) -> CompareCardContent {
    var sections: [CompareSection] = []
    var meta: [String] = []
    if !figure.years.isEmpty { meta.append(figure.years) }
    if !figure.country.isEmpty { meta.append(figure.country) }
    if !figure.school.isEmpty { meta.append(figure.school) }
    var intro: [String] = []
    if !meta.isEmpty { intro.append(meta.joined(separator: " · ")) }
    if !figure.identity.isEmpty { intro.append(figure.identity) }
    if !intro.isEmpty {
        sections.append(CompareSection(heading: "简介", lines: intro))
    }
    if !figure.points.isEmpty {
        sections.append(CompareSection(heading: "主要观点", lines: figure.points))
    }
    if !figure.keywords.isEmpty {
        sections.append(CompareSection(heading: "关键词", lines: [figure.keywords.joined(separator: " · ")]))
    }
    if !figure.examAngles.isEmpty {
        sections.append(CompareSection(heading: "常考角度", lines: figure.examAngles))
    }
    if !figure.answerPhrases.isEmpty {
        sections.append(CompareSection(heading: "答题可用表述", lines: figure.answerPhrases))
    }
    if !figure.notes.isEmpty {
        sections.append(CompareSection(heading: "注意点", lines: figure.notes))
    }
    if let alsoSchool = figure.alsoSchool, !alsoSchool.isEmpty {
        sections.append(CompareSection(heading: "亦见流派", lines: [alsoSchool.joined(separator: "、")]))
    }
    if !figure.alsoIn.isEmpty {
        sections.append(CompareSection(heading: "亦见", lines: [figure.alsoIn.joined(separator: "、")]))
    }
    return CompareCardContent(ref: .figure(figure), title: figure.name, stars: figure.importanceStars, sections: sections)
}

/// 按引用从当前内容里取卡并生成对比内容；内容已更新导致卡不存在时返回 nil（对比页自动跳过）。
@MainActor
func resolveCompareContent(ref: CompareItemRef, contentStore: ContentStore, overrides: CardOverridesStore?) -> CompareCardContent? {
    switch ref.kind {
    case .beisong:
        guard let card = contentStore.beisongCard(id: ref.cardId) else { return nil }
        return compareContent(beisong: card, overrides: overrides)
    case .tiyu:
        guard let card = contentStore.tiyuCard(id: ref.cardId) else { return nil }
        return compareContent(tiyu: card, overrides: overrides)
    case .figure:
        guard let figure = contentStore.content?.figures.categories
            .flatMap({ $0.figures }).first(where: { $0.name == ref.cardId }) else { return nil }
        return compareContent(figure: figure)
    }
}
