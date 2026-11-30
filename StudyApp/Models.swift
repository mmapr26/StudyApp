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
}

// MARK: 教基

struct BeisongData: Decodable {
    let parts: [BeisongPart]
    let chapters: [BeisongChapter]
}

struct BeisongPart: Decodable, Identifiable {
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

struct MindmapBlock: Decodable {
    let branches: [String]
    let sections: [MindmapSection]
}

struct MindmapSection: Decodable, Identifiable {
    var id: String { heading }
    let heading: String
    let note: String
    let points: [MindmapPoint]
}

struct MindmapPoint: Decodable, Identifiable {
    var id: String { label + "|" + text }
    let label: String
    let text: String
    /// 教基没有这个字段（nil）；体育有（可能为空数组）。
    let examples: [String]?
}

/// 章节导图树（可折叠大纲；kind=item 的节点点按跳卡片）。
struct MindmapNode: Decodable, Identifiable {
    let id: String
    let title: String
    let kind: String
    let level: String?
    let key: String?
    let hl: Bool?
    let children: [MindmapNode]?
}

// MARK: 体育

struct TiyuData: Decodable {
    let subjects: [TiyuSubject]
    let cards: [TiyuCard]
}

struct TiyuSubject: Decodable, Identifiable {
    var id: String { name }
    let name: String
    let subchapters: [TiyuSubchapter]

    /// 全部子章节的卡片总数
    var cardCount: Int { subchapters.reduce(0) { $0 + $1.cardIds.count } }
}

struct TiyuSubchapter: Decodable, Identifiable {
    var id: String { name }
    let name: String
    let cardIds: [String]
}

struct TiyuCard: Decodable, Identifiable {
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

struct AnswerLine: Decodable, Identifiable {
    var id: String { text }
    let text: String
    let examples: [String]
}

// MARK: 人物

struct FiguresData: Decodable {
    let scheme: [FigureScheme]
    let categories: [FigureCategory]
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
    let figures: [Figure]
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
    /// 肖像文件名，如 img/001-老子.jpg；nil=无图（显示首字占位，绝不编图）
    let portrait: String?
}

// MARK: - 搜索结果（标题命中在前，★★★ 优先）

struct SearchHit: Identifiable {
    var id: String { cardId }
    let cardId: String
    let title: String
    let subtitle: String
    let stars: Int
    let titleHit: Bool
    let snippet: String
}
