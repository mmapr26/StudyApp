import Foundation

// MARK: - content.json（v2.0 原生版数据）

/// 顶层：revision 只增；App 拉远端比对，大了才下载。
struct StudyContent: Decodable {
    let revision: Int
    let schemaVersion: Int
    let updatedAt: String
    let beisong: BeisongData
    let tiyu: TiyuData
    let figures: FiguresData
    /// v2.6.0：体育思维导图 55 单元（独立入口）。旧内容文件没有此键，optional 兼容。
    let mindmapUnits: [MindmapUnit]?
}

// MARK: 教基

struct BeisongData: Decodable {
    let parts: [BeisongPart]
    let chapters: [BeisongChapter]
}

struct BeisongPart: Codable, Identifiable {
    let id: String
    let name: String
    let subtitle: String
}

struct BeisongChapter: Decodable, Identifiable {
    let id: String
    let part: String
    let title: String
    let focus: String
    let exam: String
    let overview: String
    let tree: MindmapNode?
    let cards: [BeisongCard]

    var partName: String {
        switch part {
        case "edu": return "教育学"
        case "psy": return "心理学"
        case "edpsy": return "教育心理学"
        default: return "小四门"
        }
    }

    /// 章内 ★★★ 数量（目录重点标记用）
    var star3Count: Int { cards.filter { $0.level >= 3 }.count }
}

/// 章内一节（v2.2.2 分组用）：标题 + 该节的卡片。
struct BeisongSection: Identifiable {
    var id: String { title }
    let title: String
    let cards: [BeisongCard]
}

extension BeisongChapter {
    /// 章内按节分组（v2.2.2）：按导图树顶层节分组，完全由 content.json 的树驱动，不写死节名；
    /// 顶层子节点中有卡片后代的即为一节（“怎么用这张图”指引和“本章重点速览”没有卡片后代，
    /// 自动不进分组）；节内卡片按树中出现顺序；卡中卡（item 套 item）归到所属顶层节；
    /// 同一张卡在树里出现两次时只保留第一次出现；树里没有的卡（正常不应出现）收到末尾“其他”组。
    /// 没有树时返回空，调用方退回平铺显示。
    var sections: [BeisongSection] {
        guard let tree = tree else { return [] }
        var byKey: [String: BeisongCard] = [:]
        var byTitle: [String: BeisongCard] = [:]
        for c in cards {
            if byKey[c.webKey] == nil { byKey[c.webKey] = c }
            if byTitle[c.title] == nil { byTitle[c.title] = c }
        }
        var seen = Set<String>()
        func card(for node: MindmapNode) -> BeisongCard? {
            if let key = node.key, !key.isEmpty, let c = byKey[key] { return c }
            return byTitle[node.title]
        }
        func itemsUnder(_ node: MindmapNode) -> [BeisongCard] {
            var out: [BeisongCard] = []
            for child in node.children ?? [] {
                if child.kind == "item" {
                    if let c = card(for: child), !seen.contains(c.id) {
                        seen.insert(c.id)
                        out.append(c)
                    }
                    out += itemsUnder(child)
                } else {
                    out += itemsUnder(child)
                }
            }
            return out
        }
        var result: [BeisongSection] = []
        for child in tree.children ?? [] {
            // 指引节点和重点速览组不是内容节，跳过（它们也没有卡片后代，双重保险）
            if child.kind == "guide" || child.title.contains("重点速览") { continue }
            let groupCards = itemsUnder(child)
            if !groupCards.isEmpty {
                result.append(BeisongSection(title: child.title, cards: groupCards))
            }
        }
        let rest = cards.filter { !seen.contains($0.id) }
        if !rest.isEmpty {
            result.append(BeisongSection(title: "其他", cards: rest))
        }
        return result
    }

    /// 树展平顺序的卡片（分组显示顺序与翻页顺序一致；没有树时退回原顺序）。
    var displayCards: [BeisongCard] {
        let secs = sections
        guard !secs.isEmpty else { return cards }
        return secs.flatMap { $0.cards }
    }
}

struct BeisongCard: Decodable, Identifiable {
    let id: String
    let title: String
    /// 1=★，2=★★，3=★★★
    let level: Int
    let exam: String
    let body: String
    let detail: [String]
    let webKey: String
    let yihun: String?
    let koujue: String?
    let mindmap: MindmapBlock?
}

// MARK: 思维导图式答案（总括 + 分层分点）

struct MindmapBlock: Codable {
    let branches: [String]
    let sections: [MindmapSection]
}

struct MindmapSection: Codable, Identifiable {
    var id: String { heading }
    let heading: String
    let note: String
    let points: [MindmapPoint]
}

struct MindmapPoint: Codable, Identifiable {
    var id: String { label + "|" + text }
    let label: String
    let text: String
    /// 教基没有这个字段（nil）；体育有（可能为空数组）。
    let examples: [String]?
}

/// 章节导图树（可折叠大纲；kind=item 的节点点按跳卡片）。
struct MindmapNode: Codable, Identifiable {
    let id: String
    let title: String
    let kind: String
    let level: String?
    let key: String?
    let hl: Bool?
    var children: [MindmapNode]?
}

// MARK: 体育

struct TiyuData: Decodable {
    let subjects: [TiyuSubject]
    let cards: [TiyuCard]
}

struct TiyuSubject: Decodable, Identifiable {
    var id: String { name }
    let name: String
    var subchapters: [TiyuSubchapter]

    /// 全部子章节的卡片总数
    var cardCount: Int { subchapters.reduce(0) { $0 + $1.cardIds.count } }
}

struct TiyuSubchapter: Decodable, Identifiable {
    var id: String { name }
    let name: String
    var cardIds: [String]
}

struct TiyuCard: Codable, Identifiable {
    let id: String
    let subject: String
    let subchapter: String
    /// zg=主观题，tk_obj=客观题，tk_qa=问答填空，tk_jdg=判断（TK-1031），pd=改编判断，k18=18考点
    let kind: String
    let type: String
    let title: String
    let answer: String
    /// 主观题 0–5 星（网页按 ★ 数显示，>=4 为高频）；填空题为 0
    let stars: Int
    let freq: String
    let question: String?
    let part: String?
    let bookPage: Int?
    let knowledgePoint: String?
    let relatedIds: [String]?
    let section: String?
    let qno: String?
    let statement: String?
    let correct: Bool?
    let explanation: String?
    let source: String?
    let warn: String?
    let mnem: String?
    let mindmap: MindmapBlock?
    let lines: [AnswerLine]?
    let pitfalls: [String]?

    /// 换个学科/子章节位置的副本（目录改名/结构覆盖合并用，其余字段原样）。
    func withPlacement(subject: String, subchapter: String) -> TiyuCard {
        TiyuCard(
            id: id, subject: subject, subchapter: subchapter, kind: kind, type: type,
            title: title, answer: answer, stars: stars, freq: freq,
            question: question, part: part, bookPage: bookPage,
            knowledgePoint: knowledgePoint, relatedIds: relatedIds,
            section: section, qno: qno, statement: statement, correct: correct,
            explanation: explanation, source: source, warn: warn, mnem: mnem,
            mindmap: mindmap, lines: lines, pitfalls: pitfalls
        )
    }

    /// 卡片主标题（填空题用题干，判断题用陈述句）
    var displayTitle: String {
        if kind == "pd" { return statement ?? title }
        return title
    }

    /// 列表里显示的正文预览
    var previewText: String {
        if kind == "pd" { return explanation ?? "" }
        if let mm = mindmap, let first = mm.sections.first?.points.first {
            return first.text
        }
        if let line = lines?.first { return line.text }
        return answer
    }
}

struct AnswerLine: Codable, Identifiable {
    var id: String { text }
    let text: String
    let examples: [String]
}

// MARK: 人物

struct FiguresData: Decodable {
    let scheme: [FigureScheme]
    let categories: [FigureCategory]
    /// 流派视图（v18.8 新增；旧缓存没有该字段时为 nil，流派视图显示空态提示）。
    let schools: [FigureSchool]?
}

/// 流派组（v18.8）：只含来源有 school 字段的 86 人；members 是人物姓名，按来源顺序排。
struct FigureSchool: Decodable, Identifiable {
    let id: String
    let name: String
    /// 该流派的核心主张（组顶部显示）。
    let statement: String
    let members: [String]
}

struct FigureScheme: Decodable {
    let id: String
    let name: String
    let basis: String
    let questionTypes: [String: String]?
    let confusables: [FigureConfusable]?
}

struct FigureConfusable: Decodable {
    let pair: String
    let difference: String
}

struct FigureCategory: Decodable, Identifiable {
    var id: String { categoryId }
    let categoryId: String
    let name: String
    let basis: String
    let questionTypes: [String: String]?
    let confusables: [FigureConfusable]?
    /// 子类（v18.8 起数据自带：34 个子类名；旧缓存没有该字段时为 nil，UI 用 code 兜底）。
    let subcategories: [FigureSubcategory]?
    let figures: [Figure]
}

/// 分类下的子类（v18.8）：code 只作内部 ID，标题只显示 name。
struct FigureSubcategory: Decodable, Identifiable {
    var id: String { code }
    let code: String
    let name: String
    let count: Int
}

struct Figure: Decodable, Identifiable {
    var id: String { name }
    let name: String
    let years: String
    /// 生卒年解析出的排序年份（前=负数；解析不出为 nil，时间线排最后）
    let sortYear: Int?
    let country: String
    let school: String
    let subcategory: String
    let identity: String
    let points: [String]
    let keywords: [String]
    let examAngles: [String]
    let answerPhrases: [String]
    let notes: [String]
    let alsoIn: [String]
    /// 除主归属外的其他流派（v18.8 新增；如 ["内发论"]；没有时为空/缺失）。
    let alsoSchool: [String]?
    /// 重要度（v18.8 新增；"★★★" / "★★" / "★"；旧缓存缺失时为 nil）。
    let importance: String?
    /// 肖像文件名，如 img/001.jpg（v2.13.1 起纯数字 ASCII 名，防侧载解压乱码；
    /// 旧内容值 img/001-老子.jpg 由 PortraitLoader 按编号派生兼容）；nil=无图（显示首字占位，绝不编图）
    let portrait: String?
    /// 重要度换算成星数（0=未知，1–3）；星级过滤与行内星标共用。
    var importanceStars: Int { importance?.filter { $0 == "★" }.count ?? 0 }
}

// MARK: - 搜索结果（标题命中在前，★★★ 优先）

/// 一次出现：一张卡在某一个章节/小节里的一次出现。
struct SearchHit: Identifiable {
    /// 同一题在不同章节各算一条出现，id 必须带位置才唯一。
    var id: String { cardId + "@" + locationId }
    let cardId: String
    /// 教基：章节 id；体育：小节名。
    let locationId: String
    let title: String
    let subtitle: String
    let stars: Int
    let titleHit: Bool
    let snippet: String
    /// autoFreq 知识点键：教基为卡 webKey，体育为卡 id；空 = 不挂自动高频徽标。
    var autoFreqKey: String = ""
}

/// 按标题合并后的搜索结果组（浏览器 navSearchCards 同款：
/// 同一题跨章节出现合并成一条，挂多个章节标签，点哪个跳哪个）。
struct SearchHitGroup: Identifiable {
    var id: String { normalizedTitle }
    /// 归一化标题（去首尾空白、连续空白折成一个空格），合并键。
    let normalizedTitle: String
    /// 组内各次出现，已按（标题命中、星级）排好、最佳在前；并列保持章节扫描顺序。
    var occurrences: [SearchHit]

    var title: String { best.title }
    var best: SearchHit { occurrences[0] }
}

/// 按归一化标题合并搜索命中（浏览器同款），组按最佳出现排序，最多 30 组。
func groupSearchHits(_ hits: [SearchHit]) -> [SearchHitGroup] {
    var groups: [SearchHitGroup] = []
    var indexByTitle: [String: Int] = [:]
    for hit in hits {
        let key = hit.title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if let i = indexByTitle[key] {
            groups[i].occurrences.append(hit)
        } else {
            indexByTitle[key] = groups.count
            groups.append(SearchHitGroup(normalizedTitle: key, occurrences: [hit]))
        }
    }
    for i in groups.indices {
        groups[i].occurrences.sort {
            if $0.titleHit != $1.titleHit { return $0.titleHit }
            return $0.stars > $1.stars
        }
    }
    groups.sort {
        let a = $0.best, b = $1.best
        if a.titleHit != b.titleHit { return a.titleHit }
        if a.stars != b.stars { return a.stars > b.stars }
        return a.title < b.title
    }
    return Array(groups.prefix(30))
}

// MARK: - 体育思维导图 55 单元（v2.6.0，中匠未来《天津版体育学科思维导图》）
// 全部字段防御性解码：单个单元数据缺字段不能拖垮整份 content.json。

struct MindmapUnit: Decodable, Identifiable {
    let unit: Int
    let part: String
    let title: String
    let stars: Int
    let starLabel: String
    let headCard: MindmapHeadCard
    let examStats: MindmapExamStats
    let pages: String
    let tree: [MindmapTreeNode]
    var id: Int { unit }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        unit = try c.decodeIfPresent(Int.self, forKey: .unit) ?? 0
        part = try c.decodeIfPresent(String.self, forKey: .part) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        stars = try c.decodeIfPresent(Int.self, forKey: .stars) ?? 0
        starLabel = try c.decodeIfPresent(String.self, forKey: .starLabel) ?? ""
        headCard = try c.decodeIfPresent(MindmapHeadCard.self, forKey: .headCard) ?? MindmapHeadCard(core: [], tips: [], confusables: [], flow: [])
        examStats = try c.decodeIfPresent(MindmapExamStats.self, forKey: .examStats) ?? MindmapExamStats(questions: 0, papers: 0, years: "")
        pages = try c.decodeIfPresent(String.self, forKey: .pages) ?? ""
        tree = try c.decodeIfPresent([MindmapTreeNode].self, forKey: .tree) ?? []
    }
    enum CodingKeys: String, CodingKey { case unit, part, title, stars, starLabel, headCard, examStats, pages, tree }
}

struct MindmapHeadCard: Decodable {
    let core: [String]
    let tips: [String]
    let confusables: [String]
    let flow: [String]

    init(core: [String], tips: [String], confusables: [String], flow: [String]) {
        self.core = core; self.tips = tips; self.confusables = confusables; self.flow = flow
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        core = try c.decodeIfPresent([String].self, forKey: .core) ?? []
        tips = try c.decodeIfPresent([String].self, forKey: .tips) ?? []
        confusables = try c.decodeIfPresent([String].self, forKey: .confusables) ?? []
        flow = try c.decodeIfPresent([String].self, forKey: .flow) ?? []
    }
    enum CodingKeys: String, CodingKey { case core, tips, confusables, flow }
}

struct MindmapExamStats: Decodable {
    let questions: Int
    let papers: Int
    let years: String

    init(questions: Int, papers: Int, years: String) {
        self.questions = questions; self.papers = papers; self.years = years
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        questions = try c.decodeIfPresent(Int.self, forKey: .questions) ?? 0
        papers = try c.decodeIfPresent(Int.self, forKey: .papers) ?? 0
        years = try c.decodeIfPresent(String.self, forKey: .years) ?? ""
    }
    enum CodingKeys: String, CodingKey { case questions, papers, years }
}

struct MindmapTreeNode: Decodable {
    let label: String
    let note: String?
    let examNote: String?
    let examRefs: [String]?
    let children: [MindmapTreeNode]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note)
        examNote = try c.decodeIfPresent(String.self, forKey: .examNote)
        examRefs = try c.decodeIfPresent([String].self, forKey: .examRefs)
        children = try c.decodeIfPresent([MindmapTreeNode].self, forKey: .children) ?? []
    }
    enum CodingKeys: String, CodingKey { case label, note, examNote, examRefs, children }
}
