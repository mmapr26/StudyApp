import Foundation

// MARK: - 体育 Firestore 文档模型（与网页编辑器同一格式）
//
// 集合 tiyu，22 个文档：meta + 21 个科目文档（sub-01-anatomy … sub-21-practice）。
//   科目文档：{subject, part, updatedAt,
//     subchapters: [{name, ids: [cardId]}],   // ids 即小节内卡片顺序
//     cards: {cardId: {...kind 字段...}},      // map，不保序
//     mindmap: {key: {title, sections: [...]}}}
//   meta 文档：{version, updatedAt, source, structureVersion, totalCards, totalMindmap,
//     nextIds: {zg, tk, pd, k18},             // 各类下一张卡的编号（新卡取号用）
//     subjects: [{id, name, cards, mindmap}]}
// 卡片字段（按 kind，见 gen_tiyu_fuxi.py）：
//   zg: {kind, title, stars, type, answer, book_page, file, file_page, note}
//   tk: {kind, question, answer, knowledge_point, frequency, type, section, qno,
//        source_file, page, knowledge_chapter, region_note, related_zhuguan_ids}
//   k18: {kind, title, stars, body, warn, mnem}
//   pd: {kind, statement, explanation, answer, source, wrong_from, subchapter}
// App 侧 kind：zg / tk_obj（填空/选择改填空/选择题）/ tk_qa（简答）/ tk_jdg（TK-1031）/ pd / k18。
//
// 关键设计（顺序存在哪）：
//   小节内卡片顺序 = 该小节 ids 数组的顺序（App 的 TiyuSubchapter.cardIds 与之对应）。
//   拖拽改顺序 = 改 ids 数组里 id 的位置，不动 cards map。
//   新卡：cards map 里加一条（id 从 meta.nextIds 取号），ids 数组末尾追加，
//   meta.nextIds 对应计数 +1（两个文档都要写回）。

// MARK: - 科目 → 文档 id（与 gen_tiyu_fuxi.py 的 SUB_DOC_IDS 一致）

enum TiyuFirestore {
    static let collection = "tiyu"
    static let metaDocId = "meta"

    static let subjectDocIds: [String: String] = [
        "运动解剖学": "sub-01-anatomy", "运动生理学": "sub-02-physiology",
        "体育保健学": "sub-03-health", "田径运动": "sub-04-track",
        "足球运动": "sub-05-football", "篮球运动": "sub-06-basketball",
        "排球运动": "sub-07-volleyball", "乒羽运动": "sub-08-pingpong",
        "体操类运动": "sub-09-gymnastics", "武术运动": "sub-10-wushu",
        "游泳运动": "sub-11-swim", "游泳运动（仅填空）": "sub-11-swim", "体育概论": "sub-12-intro",
        "学校体育学": "sub-13-school", "体育教学论": "sub-14-teaching",
        "体育游戏": "sub-15-games",
        "义务教育阶段课程标准（2022版）": "sub-16-std-2022",
        "普通高中阶段课程标准（2017版2020年修订）": "sub-17-std-hs",
        "体育心理学": "sub-18-psych", "运动训练学": "sub-19-training",
        "奥林匹克与其他运动会": "sub-20-olympic", "教学实践能力": "sub-21-practice",
    ]

    static func docId(forSubject name: String) -> String? { subjectDocIds[name] }
}

// MARK: - 文档结构（Codable）

struct TiyuFirestoreDoc: Codable {
    var subject: String?
    var part: String?
    var updatedAt: String?
    var subchapters: [TiyuFirestoreSubchapter]?
    var cards: [String: TiyuFirestoreCard]?
    var mindmap: [String: TiyuFirestoreMindmap]?

    struct TiyuFirestoreSubchapter: Codable {
        var name: String
        var ids: [String]
    }

    struct TiyuFirestoreMindmap: Codable {
        var title: String?
        var sections: [MindmapSection]?
    }
}

/// Firestore 体育卡（字段按 kind 而异，全 optional；写回时原样保留未知字段）。
struct TiyuFirestoreCard: Codable {
    var kind: String?
    var title: String?
    var question: String?
    var answer: String?
    var stars: Int?
    var type: String?
    var frequency: String?
    var knowledge_point: String?
    var section: String?
    var qno: String?
    var source_file: String?
    var page: Int?
    var knowledge_chapter: String?
    var region_note: String?
    var related_zhuguan_ids: [String]?
    var book_page: Int?
    var file: String?
    var file_page: Int?
    var note: String?
    var body: String?
    var warn: String?
    var mnem: String?
    var statement: String?
    var explanation: String?
    var source: String?
    var wrong_from: String?
    var subchapter: String?
    var updatedAt: String?
    var updatedBy: String?

    private enum CodingKeys: String, CodingKey {
        case kind, title, question, answer, stars, type, frequency
        case knowledge_point, section, qno, source_file, page, knowledge_chapter
        case region_note, related_zhuguan_ids, book_page, file, file_page, note
        case body, warn, mnem, statement, explanation, source, wrong_from
        case subchapter, updatedAt, updatedBy
    }
}

struct TiyuFirestoreMeta: Codable {
    var version: Int?
    var updatedAt: String?
    var source: String?
    var structureVersion: Int?
    var totalCards: Int?
    var totalMindmap: Int?
    var nextIds: NextIds?
    var subjects: [MetaSubject]?
    /// 内容流水线用的“有变动的科目”列表（写回时原样保留，避免整文档写回丢字段）。
    var changedSubjects: [String]?

    struct NextIds: Codable {
        var zg: Int?
        var tk: Int?
        var pd: Int?
        var k18: Int?
    }

    struct MetaSubject: Codable {
        var id: String?
        var name: String?
        var cards: Int?
        var mindmap: Int?
    }
}

// MARK: - Firestore 卡 → App TiyuCard（只用于“新卡”：content.json 里没有的卡）

enum TiyuFirestoreConversion {
    /// Firestore 卡 + 位置信息 → App TiyuCard。kind 按 build_content.py 的规则映射：
    /// tk 且 id==TK-1031 → tk_jdg；tk 且 type 为填空/选择改填空/选择题 → tk_obj；其余 tk → tk_qa。
    static func toAppCard(id: String, firestore: TiyuFirestoreCard, subject: String, subchapter: String) -> TiyuCard {
        let rawKind = firestore.kind ?? ""
        let appKind: String
        switch rawKind {
        case "zg": appKind = "zg"
        case "k18": appKind = "k18"
        case "pd": appKind = "pd"
        case "tk":
            if id == "TK-1031" { appKind = "tk_jdg" }
            else if ["填空", "选择改填空", "选择题"].contains(firestore.type ?? "") { appKind = "tk_obj" }
            else { appKind = "tk_qa" }
        default: appKind = rawKind
        }
        let stars = firestore.stars ?? 0
        let freq: String
        switch appKind {
        case "zg":
            freq = stars >= 3 ? "高频" : (stars == 2 ? "中频" : "低频")
        case "k18":
            freq = stars == 3 ? "高频" : (stars == 2 ? "中频" : "低频")
        default:
            freq = firestore.frequency ?? ""
        }
        let answerText: String
        switch appKind {
        case "k18": answerText = firestore.body ?? ""
        case "pd": answerText = (firestore.answer == "true" || firestore.answer == "正确") ? "正确" : "错误"
        default: answerText = firestore.answer ?? ""
        }
        // lines：把 answer 按换行拆行（单段则整段一行）；detail 页有 answer 兜底。
        let lines: [AnswerLine]? = {
            guard appKind != "pd" else { return [] }
            let parts = answerText.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if parts.isEmpty { return nil }
            return parts.map { AnswerLine(text: $0, examples: []) }
        }()
        return TiyuCard(
            id: id, subject: subject, subchapter: subchapter, kind: appKind,
            type: appKind == "pd" ? "判断" : (firestore.type ?? ""),
            title: firestore.title ?? firestore.question ?? firestore.statement ?? "",
            answer: answerText, stars: stars, freq: freq,
            question: firestore.question,
            part: nil, bookPage: firestore.book_page,
            knowledgePoint: firestore.knowledge_point,
            relatedIds: firestore.related_zhuguan_ids,
            section: firestore.section, qno: firestore.qno,
            statement: firestore.statement,
            correct: appKind == "pd" ? (firestore.answer == "true" || firestore.answer == "正确") : nil,
            explanation: firestore.explanation,
            source: firestore.source,
            warn: firestore.warn, mnem: firestore.mnem,
            mindmap: nil, lines: lines, pitfalls: nil
        )
    }

    /// App 里新加一张主观题（zg）时，生成写进 Firestore cards map 的条目。
    /// id 由调用方从 meta.nextIds 取号后传入（如 zg-411）。
    static func newZgFirestoreCard(id: String, title: String, answer: String, stars: Int, type: String) -> TiyuFirestoreCard {
        TiyuFirestoreCard(
            kind: "zg", title: title, question: nil, answer: answer, stars: stars,
            type: type.isEmpty ? "问答" : type, frequency: nil, knowledge_point: nil,
            section: nil, qno: nil, source_file: nil, page: nil, knowledge_chapter: nil,
            region_note: nil, related_zhuguan_ids: nil, book_page: nil, file: nil,
            file_page: nil, note: nil, body: nil, warn: nil, mnem: nil,
            statement: nil, explanation: nil, source: nil, wrong_from: nil,
            subchapter: nil, updatedAt: ISO8601DateFormatter().string(from: Date()), updatedBy: "app"
        )
    }
}
