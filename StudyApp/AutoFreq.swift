import Combine
import Foundation
import SwiftUI

// MARK: - autoFreq 自动高频标识层
//
// 与人工 star 层分层共存：人工星级（教基 level / 体育 stars / freq）原样保留、
// 不重排、不覆盖；autoFreq 只在旁边多挂一个橙色描边徽标，关掉开关后
// 人工层完整不变（排序、筛选、星级徽标都不读 autoFreq 数据）。
//
// 数据流（隐私口径）：频次不在公开仓库 / 公开包 / content.json 里预置，
// 而是在本机由已注入的私有题库（私人包内置 quiz-bank.json、本地导入 JSON）
// 所带的 mappings 现算。聚合结果只含知识点 ID + 题次，不含题目原文；
// 即便如此也不把聚合文件提交进公开仓库，避免把商业题库的分布数据外发。
// Firestore 私有同步经 meta.mappingChunkIds 下发映射分片（旧清单没有
// 映射分片时同步后 autoFreq 为空，不沿用旧题库的映射，避免张冠李戴）；
// 导入含 mappings 的题库 JSON 或使用私人包内置题库时同样生效。
// 徽标可点：跳转到该知识点 / 章节映射题（见 QuizJump.swift），
// 主考点 + 关联考点都挂，uncertain 不挂。
//
// 一题多处标记（第 7 项）：同一题在每个映射知识点处都标记——
// primary 处显示完整考频标识（橙色实线「高频 N」，N 只计 primary
// 题次、达阈值才挂，与第 4 项口径一致）；secondary 处显示蓝色虚线
// 「关联 N」（N = 该知识点作为关联考点的题次，不计入考频、不进
// 高频判定）。一个知识点可同时挂两种徽标（既是某些题的主考点、
// 又是另一些题的关联考点）。题目详情反向列主考点 + 次考点，
// 可点跳回对应卡片（见 QuizJump.swift 的 QuestionKnowledgeRefsView）。
//
// 统计口径（与数据侧 mapping-full/aggregates.json、autofreq.json 一致，
// 本地已用 tools/quiz/autofreq_check.py 对全量数据复算核对）：
// - 只算 role == primary 且 uncertain == false 的映射，secondary 不计；
// - 考频按题次：同一题只计一次（多条 primary 时只认第一条）；
// - 知识点频次 = 该知识点 primary 题次；
// - 章节频次 = 该章（教基章节 id / 体育学科名）下全部知识点 primary 题次之和，
//   知识点归属按当前 content 卡片判定（教基 webKey、体育卡 id），
//   不按题目 chapterId（两者有少量不一致，数据侧聚合按知识点归属）；
// - 阈值写死：高频章节取频次 Top 5，高频知识点 primary 题次 >= 3。
// 注意频次是现有题库的映射题次，不是真题考频，文案不冒充真题数据。

enum AutoFreqConfig {
    /// 高频章节取频次前 N 章（写死，2026-12-05 定版）。
    static let chapterTopN = 5
    /// 高频知识点门槛：primary 题次 >= 3（写死，2026-12-05 定版）。
    static let knowledgeMinFrequency = 3
    static let enabledDefaultsKey = "autoFreq.enabled"
}

/// 一次聚合的结果：全量频次 + 过阈值的高频子集（徽标只读高频子集）。
struct AutoFreqIndex: Equatable {
    var knowledgeFrequency: [String: Int] = [:]
    var chapterFrequency: [String: Int] = [:]
    var highFreqKnowledge: [String: Int] = [:]
    var highFreqChapters: [String: Int] = [:]
    /// 关联题次：知识点作为 secondary 的 distinct 题数（uncertain 不算；
    /// 同一知识点对同一题已有 primary 时不重复算关联）。只作关联标记，
    /// 不计入考频、不进高频判定（第 7 项）。
    var secondaryFrequency: [String: Int] = [:]

    static let empty = AutoFreqIndex()

    /// 纯函数聚合：mappings + 知识点→章节归属 → 频次索引。
    /// knowledgeChapter 的键：教基卡 webKey、体育卡 id；值：章节 id / 学科名。
    static func build(mappings: [QuizMapping],
                      knowledgeChapter: [String: String]) -> AutoFreqIndex {
        var index = AutoFreqIndex()
        var countedQuestions = Set<String>()
        for mapping in mappings {
            guard mapping.role == "primary", !mapping.uncertain else { continue }
            // 按题次计：同一题重复 primary 只算一次。
            guard countedQuestions.insert(mapping.questionId).inserted else { continue }
            index.knowledgeFrequency[mapping.knowledgeId, default: 0] += 1
            if let chapterId = knowledgeChapter[mapping.knowledgeId] {
                index.chapterFrequency[chapterId, default: 0] += 1
            }
        }
        // 关联题次（第 7 项）：secondary 按（知识点，题）去重计数；
        // 同一知识点对同一题已有 primary 映射时以 primary 为准，
        // 不再算关联，避免一处双标同一道题。考频仍只认上面的 primary。
        let primaryPairs = Set(mappings.compactMap { mapping -> String? in
            guard mapping.role == "primary", !mapping.uncertain else { return nil }
            return mapping.knowledgeId + "\u{1}" + mapping.questionId
        })
        var countedSecondary = Set<String>()
        for mapping in mappings {
            guard mapping.role == "secondary", !mapping.uncertain else { continue }
            let pair = mapping.knowledgeId + "\u{1}" + mapping.questionId
            guard !primaryPairs.contains(pair),
                  countedSecondary.insert(pair).inserted else { continue }
            index.secondaryFrequency[mapping.knowledgeId, default: 0] += 1
        }
        index.highFreqKnowledge = index.knowledgeFrequency.filter {
            $0.value >= AutoFreqConfig.knowledgeMinFrequency
        }
        // Top N：频次降序；并列时按章节 id 升序，保证结果确定、不随字典序漂移。
        let rankedChapters = index.chapterFrequency.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return $0.key < $1.key
        }
        index.highFreqChapters = Dictionary(
            uniqueKeysWithValues: rankedChapters.prefix(AutoFreqConfig.chapterTopN)
                .map { ($0.key, $0.value) }
        )
        return index
    }
}

/// 知识点对应的卡片定位（题目详情反向跳回卡片用，第 7 项）。
/// 教基：chapterId 为章节 id、cardId 为卡 id；体育：chapterId 为学科名、
/// cardId 为卡 id。目录由生效 content 现建，不进 content.json。
struct KnowledgeCardRef: Identifiable, Hashable {
    enum Kind: String, Hashable {
        case beisong
        case tiyu
    }

    let knowledgeId: String
    let kind: Kind
    let chapterId: String
    let cardId: String
    let title: String
    /// 所在位置文案：教基章节名 / 体育「学科 · 子章节」。
    let location: String

    var id: String { knowledgeId }
}

/// 一道题的一个考点引用：主考点（primary）或次考点（secondary）。
/// card 为 nil 表示映射的知识点在当前内容里找不到卡片（内容已变），
/// 仍如实列出但不可点，不静默丢弃。
struct QuestionKnowledgeRef: Identifiable, Hashable {
    let knowledgeId: String
    let role: String
    let card: KnowledgeCardRef?

    var id: String { role + "\u{1}" + knowledgeId }
    var isPrimary: Bool { role == "primary" }
    var roleTitle: String { isPrimary ? "主考点" : "关联考点" }
    var title: String { card?.title ?? knowledgeId }
    var location: String { card?.location ?? "当前内容里未找到对应卡片" }
}

/// 题目 → 主/次考点的纯函数解析（口径与数据侧双向索引一致）：
/// 只挂 primary / secondary 且 uncertain == false；同一知识点多条
/// 映射只留一条（primary 优先）；主考点在前，次考点按卡片标题排序
/// （无卡片的排后、按 knowledgeId），保证结果确定。
enum QuestionKnowledgeResolver {
    static func refs(mappings: [QuizMapping],
                     questionId: String,
                     directory: [String: KnowledgeCardRef]) -> [QuestionKnowledgeRef] {
        var roleByKnowledge: [String: String] = [:]
        for mapping in mappings {
            guard mapping.questionId == questionId,
                  !mapping.uncertain,
                  mapping.role == "primary" || mapping.role == "secondary"
            else { continue }
            if roleByKnowledge[mapping.knowledgeId] == "primary" { continue }
            roleByKnowledge[mapping.knowledgeId] = mapping.role
        }
        return roleByKnowledge
            .map { knowledgeId, role in
                QuestionKnowledgeRef(knowledgeId: knowledgeId, role: role,
                                     card: directory[knowledgeId])
            }
            .sorted {
                if $0.isPrimary != $1.isPrimary { return $0.isPrimary }
                if ($0.card == nil) != ($1.card == nil) { return $0.card != nil }
                if $0.title != $1.title { return $0.title < $1.title }
                return $0.knowledgeId < $1.knowledgeId
            }
    }
}

@MainActor
final class AutoFreqStore: ObservableObject {
    static let shared = AutoFreqStore()

    /// 开关：默认开，本机保存（UserDefaults），改完即时生效。
    /// 关掉只隐藏 autoFreq 徽标，不动人工 star 层的任何数据与排序。
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: AutoFreqConfig.enabledDefaultsKey) }
    }
    @Published private(set) var index: AutoFreqIndex = .empty
    /// 当前题库是否带 mappings（没带时徽标全不显示，设置页据此提示）。
    @Published private(set) var hasMappings = false

    private var mappings: [QuizMapping] = []
    /// 当前生效 mappings（种子模式为合成映射），跳转解析与频次同源。
    private var currentMappings: [QuizMapping] = []
    /// 知识点→章节归属（recompute 时按生效内容重建），章节跳转用。
    private var knowledgeChapter: [String: String] = [:]
    /// 知识点→卡片定位（recompute 时按生效内容重建），题目详情反向跳回用。
    private var knowledgeDirectory: [String: KnowledgeCardRef] = [:]
    private var content: StudyContent?
    private var cancellables = Set<AnyCancellable>()
    /// UI 测试种子模式：-uitest-autofreq-seed 时用合成映射验阈值边界，
    /// -uitest-quizjump-* 时用合成映射验徽标跳转（见 QuizJumpSeedArgs）；
    /// 种子模式强制开关为开（不读上次测试留下的关闭状态）。
    private let seedMode: Bool

    private init() {
        let args = ProcessInfo.processInfo.arguments
        seedMode = args.contains("-uitest-autofreq-seed") || QuizJumpSeedArgs.isActive
        if seedMode {
            enabled = true
        } else if UserDefaults.standard.object(forKey: AutoFreqConfig.enabledDefaultsKey) == nil {
            enabled = true
        } else {
            enabled = UserDefaults.standard.bool(forKey: AutoFreqConfig.enabledDefaultsKey)
        }
        // 题库变化（导入 / 私有同步 / 切回样例 / 私人包内置）→ 重算聚合。
        QuizStore.shared.$bank
            .sink { [weak self] bank in
                guard let self else { return }
                self.mappings = bank.mappings
                self.recompute()
            }
            .store(in: &cancellables)
    }

    /// 内容变化（加载 / 更新 / 云端 overlay 合并）→ 知识点归属可能变，重算。
    /// 由 ContentStore.recomputeContent 调用，保证与生效内容一致。
    func update(content: StudyContent?) {
        self.content = content
        recompute()
    }

    /// 知识点高频题次；未达阈值 / 开关关闭时为 nil（徽标不显示）。
    func knowledgeFrequency(for knowledgeId: String) -> Int? {
        guard enabled, !knowledgeId.isEmpty else { return nil }
        return index.highFreqKnowledge[knowledgeId]
    }

    /// 章节高频题次（Top 5）；不在 Top 5 / 开关关闭时为 nil。
    func chapterFrequency(for chapterId: String) -> Int? {
        guard enabled, !chapterId.isEmpty else { return nil }
        return index.highFreqChapters[chapterId]
    }

    /// 知识点关联题次（作为 secondary 的题数）；为 0 / 开关关闭时为 nil
    /// （关联徽标不显示）。不计入考频（第 7 项）。
    func secondaryFrequency(for knowledgeId: String) -> Int? {
        guard enabled, !knowledgeId.isEmpty else { return nil }
        let count = index.secondaryFrequency[knowledgeId] ?? 0
        return count > 0 ? count : nil
    }

    /// 一道题的主考点 + 次考点（反向显示 / 跳回卡片用，第 7 项）。
    /// 与频次、跳转同一份 mappings；uncertain 不挂。
    func questionKnowledgeRefs(questionId: String) -> [QuestionKnowledgeRef] {
        QuestionKnowledgeResolver.refs(mappings: currentMappings,
                                       questionId: questionId,
                                       directory: knowledgeDirectory)
    }

    /// 知识点跳转目标题组：primary + secondary、uncertain 不挂，
    /// 主考点在前（见 QuizJumpResolver）。徽标可见即有 primary 映射，
    /// 这里仍按同一口径现算，保证与频次同源。
    func jumpTargets(knowledgeId: String) -> [QuizJumpTarget] {
        QuizJumpResolver.targets(mappings: currentMappings,
                                 knowledgeIds: [knowledgeId],
                                 questionOrder: questionOrder())
    }

    /// 知识点关联题组：只取该知识点作为 secondary 的题
    /// （点蓝色「关联 N」徽标时用，题数与徽标 N 一致）。
    func secondaryJumpTargets(knowledgeId: String) -> [QuizJumpTarget] {
        QuizJumpResolver.targets(mappings: currentMappings,
                                 knowledgeIds: [knowledgeId],
                                 questionOrder: questionOrder(),
                                 onlyRole: "secondary")
    }

    /// 章节跳转目标题组：该章全部知识点的映射题（归属按生效内容，
    /// 与章节频次同一口径），不是跳章节开头。
    func jumpTargets(chapterId: String) -> [QuizJumpTarget] {
        let knowledgeIds = Set(knowledgeChapter.filter { $0.value == chapterId }.keys)
        return QuizJumpResolver.targets(mappings: currentMappings,
                                        knowledgeIds: knowledgeIds,
                                        questionOrder: questionOrder())
    }

    private func questionOrder() -> [String: Int] {
        Dictionary(uniqueKeysWithValues:
            QuizStore.shared.questions.enumerated().map { ($0.element.id, $0.offset) })
    }

    private func recompute() {
        let effectiveMappings = seedMode ? seedMappings() : mappings
        currentMappings = effectiveMappings
        hasMappings = !effectiveMappings.isEmpty
        var knowledgeChapter: [String: String] = [:]
        var knowledgeDirectory: [String: KnowledgeCardRef] = [:]
        if let content {
            for chapter in content.beisong.chapters {
                for card in chapter.cards {
                    knowledgeChapter[card.webKey] = chapter.id
                    if knowledgeDirectory[card.webKey] == nil {
                        knowledgeDirectory[card.webKey] = KnowledgeCardRef(
                            knowledgeId: card.webKey, kind: .beisong,
                            chapterId: chapter.id, cardId: card.id,
                            title: card.title, location: chapter.title)
                    }
                }
            }
            for card in content.tiyu.cards {
                knowledgeChapter[card.id] = card.subject
                if knowledgeDirectory[card.id] == nil {
                    let location = card.subchapter.isEmpty
                        ? card.subject
                        : "\(card.subject) · \(card.subchapter)"
                    knowledgeDirectory[card.id] = KnowledgeCardRef(
                        knowledgeId: card.id, kind: .tiyu,
                        chapterId: card.subject, cardId: card.id,
                        title: card.displayTitle, location: location)
                }
            }
        }
        self.knowledgeChapter = knowledgeChapter
        self.knowledgeDirectory = knowledgeDirectory
        index = AutoFreqIndex.build(mappings: effectiveMappings,
                                    knowledgeChapter: knowledgeChapter)
    }

    /// UI 测试合成映射（只在 -uitest-autofreq-seed 时用，不进正式数据）：
    /// - 知识点边界：bs-ch-edu-1-001 题次 3（达阈值，出徽标），
    ///   bs-ch-edu-1-002 题次 2（未达阈值，不出徽标）；
    /// - 章节边界：第 2–6 章首卡题次 50/40/30/20/10，第 1 章合计 5，
    ///   Top 5 为第 2–6 章（第 6 章压线进、第 1 章第 6 名出）。
    private func seedMappings() -> [QuizMapping] {
        guard let content else { return [] }
        // 跳转种子：映射挂到教基第 1 章首卡（bs-ch-edu-1-001），
        // 题目为 QuizJumpSeed 合成题。cached：q1/q2/q3 primary（题次 3
        // 出徽标）+ q4 secondary + q5 primary uncertain（不挂跳转），
        // 另 q1/q2 对第 2 卡（bs-ch-edu-1-002）为 secondary，验一题
        // 多处标记（第 1 卡高频 + 关联双徽标、第 2 卡只有蓝色关联徽标、
        // 题目详情主/次考点反向跳回）；download：q1/q2 已缓存 + q3
        // 未缓存（验下载失败重试）。
        if QuizJumpSeedArgs.isActive {
            guard let chapter = content.beisong.chapters.first(where: { $0.id == "ch-edu-1" }),
                  let card = chapter.cards.first(where: { $0.id == "bs-ch-edu-1-001" })
            else { return [] }
            func mapping(_ questionId: String, _ role: String,
                         uncertain: Bool = false) -> QuizMapping {
                QuizMapping(questionId: questionId, knowledgeId: card.webKey,
                            role: role, uncertain: uncertain, reason: "uitest jump seed")
            }
            var result = [
                mapping("uitest-jump-q1", "primary"),
                mapping("uitest-jump-q2", "primary"),
                mapping("uitest-jump-q3", "primary"),
            ]
            if ProcessInfo.processInfo.arguments.contains(QuizJumpSeedArgs.cached) {
                result.append(mapping("uitest-jump-q4", "secondary"))
                result.append(mapping("uitest-jump-q5", "primary", uncertain: true))
                if let related = chapter.cards.first(where: { $0.id == "bs-ch-edu-1-002" }) {
                    for questionId in ["uitest-jump-q1", "uitest-jump-q2"] {
                        result.append(QuizMapping(
                            questionId: questionId, knowledgeId: related.webKey,
                            role: "secondary", uncertain: false,
                            reason: "uitest jump seed"))
                    }
                }
            }
            return result
        }
        func webKey(chapterId: String, cardId: String? = nil) -> String? {
            guard let chapter = content.beisong.chapters.first(where: { $0.id == chapterId })
            else { return nil }
            if let cardId {
                return chapter.cards.first(where: { $0.id == cardId })?.webKey
            }
            return chapter.cards.first?.webKey
        }
        var result: [QuizMapping] = []
        var serial = 0
        func add(_ knowledgeId: String?, count: Int) {
            guard let knowledgeId else { return }
            for _ in 0..<count {
                serial += 1
                result.append(QuizMapping(questionId: "uitest-autofreq-\(serial)",
                                          knowledgeId: knowledgeId,
                                          role: "primary",
                                          uncertain: false,
                                          reason: "uitest seed"))
            }
        }
        add(webKey(chapterId: "ch-edu-1", cardId: "bs-ch-edu-1-001"), count: 3)
        add(webKey(chapterId: "ch-edu-1", cardId: "bs-ch-edu-1-002"), count: 2)
        add(webKey(chapterId: "ch-edu-2"), count: 50)
        add(webKey(chapterId: "ch-edu-3"), count: 40)
        add(webKey(chapterId: "ch-edu-4"), count: 30)
        add(webKey(chapterId: "ch-edu-5"), count: 20)
        add(webKey(chapterId: "ch-edu-6"), count: 10)
        return result
    }
}

// MARK: - 徽标（与人工星级的红/蓝实底明确区分）
//
// 一题多处标记（第 7 项）：primary 处橙色实线描边「高频 N」
// （完整考频标识，N 只计 primary 题次、达阈值才挂）；secondary 处
// 蓝色虚线描边「关联 N」（N 为关联题次，不计考频）。两种徽标可
// 同时挂在同一知识点上，颜色 + 线型双重区分，不只靠颜色。

/// 知识点标识徽标组：高频徽标（达阈值才显示）+ 关联徽标
/// （有关联题才显示）。点高频跳该知识点映射题（主考点 + 关联考点），
/// 点关联只跳关联题组（题数与徽标 N 一致），uncertain 都不挂
/// （见 QuizJump.swift）。徽标多嵌在行按钮标签里，用 plain 样式的
/// 内层按钮承接点按，不触发外层行跳转。注意：外层行不能用
/// NavigationLink 或 Button 包整行——嵌套按钮（叠加 .onDrag）会把
/// 子元素合并成一个无障碍元素，徽标 identifier 不暴露、辅助技术
/// 点不到（v2.8.3 CI 两轮实测）；行容器改 onTapGesture +
/// accessibilityElement(children: .contain)，内层按钮各自暴露。
struct AutoFreqKnowledgeBadge: View {
    /// 教基传卡 webKey，体育传卡 id。
    let knowledgeId: String
    var accessibilityId: String = "autofreq.knowledge"
    /// 跳转 sheet 标题（卡片名）；空则用通用标题。
    var jumpTitle: String = ""
    @ObservedObject private var store = AutoFreqStore.shared

    var body: some View {
        let frequency = store.knowledgeFrequency(for: knowledgeId)
        let secondary = store.secondaryFrequency(for: knowledgeId)
        if frequency != nil || secondary != nil {
            HStack(spacing: 4) {
                if let frequency {
                    Button {
                        QuizJumpStore.shared.present(
                            title: jumpTitle,
                            targets: store.jumpTargets(knowledgeId: knowledgeId)
                        )
                    } label: {
                        AutoFreqBadgeLabel(text: "高频 \(frequency)", style: .primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("自动高频，题库映射 \(frequency) 题次，点按看相关题目")
                    .accessibilityIdentifier(accessibilityId)
                }
                if let secondary {
                    Button {
                        QuizJumpStore.shared.present(
                            title: jumpTitle,
                            targets: store.secondaryJumpTargets(knowledgeId: knowledgeId)
                        )
                    } label: {
                        AutoFreqBadgeLabel(text: "关联 \(secondary)", style: .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关联考点，题库映射 \(secondary) 题次，点按看关联题目")
                    .accessibilityIdentifier(accessibilityId + ".secondary")
                }
            }
        }
    }
}

/// 章节自动高频徽标：Top 5 章才显示「高频章 N」。
/// 点按跳转到该章全部知识点的映射题（不是跳章节开头）。
struct AutoFreqChapterBadge: View {
    /// 教基传章节 id，体育传学科名。
    let chapterId: String
    var accessibilityId: String = "autofreq.chapter"
    /// 跳转 sheet 标题（章节名 / 学科名）；空则用通用标题。
    var jumpTitle: String = ""
    @ObservedObject private var store = AutoFreqStore.shared

    var body: some View {
        if let frequency = store.chapterFrequency(for: chapterId) {
            Button {
                QuizJumpStore.shared.present(
                    title: jumpTitle,
                    targets: store.jumpTargets(chapterId: chapterId)
                )
            } label: {
                AutoFreqBadgeLabel(text: "高频章 \(frequency)")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("自动高频章，题库映射 \(frequency) 题次，点按看相关题目")
            .accessibilityIdentifier(accessibilityId)
        }
    }
}

/// 徽标外观：primary 橙色实线描边 + 浅橙底（完整考频标识）；
/// secondary 蓝色虚线描边 + 极浅蓝底（关联样式，视觉明显弱于 primary，
/// 且不只靠颜色区分）。章节徽标沿用 primary 样式。
private struct AutoFreqBadgeLabel: View {
    enum Style {
        case primary
        case secondary
    }

    let text: String
    var style: Style = .primary

    var body: some View {
        Text(text)
            .appFont(12, .bold)
            .foregroundColor(style == .primary ? .orange : AppTheme.blue)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(style == .primary
                        ? Color.orange.opacity(0.14)
                        : AppTheme.blue.opacity(0.06))
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(style == .primary
                            ? Color.orange.opacity(0.55)
                            : AppTheme.blue.opacity(0.65),
                            style: StrokeStyle(
                                lineWidth: 1,
                                dash: style == .primary ? [] : [3, 2]))
            )
            .contentShape(Rectangle())
            .fixedSize()
    }
}
