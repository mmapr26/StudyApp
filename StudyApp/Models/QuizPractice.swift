import Foundation

// MARK: - 刷题模式纯逻辑（顺序 / 随机 / 专项 / 模考 / 统计）
//
// 全部只读本机题库与作答记录，不联网、不新造知识点体系：
// - 真题识别：题库导出的 source 是结构化来源键
// 「年份-省份-城市-阶段」（如 2024-河南-郑州-教基），年份/省份未知时
// 写 unknown（如 unknown-unknown--教基）仍是真题；山香/题海来源
// （sx-* / sports-q *）不是来源键，不算真题。rev6 实测真题 4,365 道。
// - 星级：题目本身不带星级，经 primary 映射回卡片星级
// （教基 level / 体育 stars，体育 4/5 星按 ★★★ 档处理）；
// 无映射时用 cardKey 里的 ★ 串兜底；都没有则无星级（0）。

extension QuizQuestion {
/// 是否真题（结构化来源键口径，见文件头）。
var isRealExam: Bool {
guard let source, !source.isEmpty else { return false}
let parts = source.split(separator: "-", omittingEmptySubsequences: false)
guard parts.count >= 4 else { return false}
let yearPart = String(parts[0])
let yearOK = yearPart == "unknown"
|| (yearPart.count == 4 && yearPart.allSatisfy(\.isNumber))
guard yearOK else { return false}
let stage = String(parts[parts.count - 1])
return stage == "教基" || stage == "体育" || stage == "unknown"
}

/// 章节维度键（统计/模考分布共用）：教基按章，体育按学科·子章节。
var chapterGroupKey: String {
switch subject {
case.beisong:
return "beisong|\(chapterId)"
case.tiyu:
return "tiyu|\(chapterId)|\(subchapterId ?? "")"
}
}

/// 章节维度默认名（有内容目录标签时由调用方覆盖教基章名）。
var chapterGroupTitle: String {
switch subject {
case.beisong:
return chapterTitle ?? chapterId
case.tiyu:
if let sub = subchapterTitle ?? subchapterId, !sub.isEmpty {
return "\(chapterTitle ?? chapterId) · \(sub)"
}
return chapterTitle ?? chapterId
}
}
}

/// 题目星级解析：primary 映射 → 卡片星级；cardKey 的 ★ 串兜底。
enum QuizStarResolver {
/// primaryKnowledgeByQuestion：题 id → 主考点 knowledgeId；
/// starByKnowledge：knowledgeId → 卡片星级（教基 level / 体育 stars）。
static func starLevel(question: QuizQuestion,
primaryKnowledgeByQuestion: [String: String],
starByKnowledge: [String: Int]) -> Int {
if let knowledgeId = primaryKnowledgeByQuestion[question.id],
let star = starByKnowledge[knowledgeId] {
return min(max(star, 0), 3)
}
if let cardKey = question.cardKey {
let count = cardKey.filter { $0 == "★"}.count
if count > 0 { return min(count, 3)}
}
return 0
}

static func primaryKnowledgeByQuestion(mappings: [QuizMapping]) -> [String: String] {
var result: [String: String] = [:]
for mapping in mappings where mapping.role == "primary" && !mapping.uncertain {
if result[mapping.questionId] == nil {
result[mapping.questionId] = mapping.knowledgeId
}
}
return result
}
}

// MARK: 专项筛选

enum QuizSubjectScope: String, Codable, CaseIterable, Identifiable {
case all
case beisong
case tiyu

var id: String { rawValue}
var title: String {
switch self {
case.all: return "全部"
case.beisong: return "教基"
case.tiyu: return "学科体育"
}
}

func contains(_ question: QuizQuestion) -> Bool {
switch self {
case.all: return true
case.beisong: return question.subject == .beisong
case.tiyu: return question.subject == .tiyu
}
}
}

enum QuizStarFilter: String, Codable, CaseIterable, Identifiable {
case any
case star3First
case star3Only

var id: String { rawValue}
var title: String {
switch self {
case.any: return "不限星级"
case.star3First: return "★★★优先"
case.star3Only: return "只练★★★"
}
}
}

enum QuizAttemptStateFilter: String, Codable, CaseIterable, Identifiable {
case any
case unanswered
case wrong

var id: String { rawValue}
var title: String {
switch self {
case.any: return "不限状态"
case.unanswered: return "只练未做过"
case.wrong: return "只练做错过"
}
}
}

struct QuizSpecialFilter: Equatable {
var scope: QuizSubjectScope = .all
var type: QuizQuestionType? = nil
var star: QuizStarFilter = .any
var realOnly: Bool = false
var attemptState: QuizAttemptStateFilter = .any

var summary: String {
var parts = [scope.title, type?.title ?? "全部题型", star.title]
if realOnly { parts.append("只练真题")}
if attemptState != .any { parts.append(attemptState.title)}
return parts.joined(separator: " · ")
}
}

enum QuizPracticeEngine {
/// 专项筛选：保持题库顺序；★★★优先时按星级降序稳定排序
/// （同星级保持原顺序），只练★★★时先过滤再保持原顺序。
static func specialQuestions(
from questions: [QuizQuestion],
filter: QuizSpecialFilter,
records: [String: QuizAttemptRecord],
starLevel: (QuizQuestion) -> Int
) -> [QuizQuestion] {
var result = questions.filter { q in
guard filter.scope.contains(q) else { return false}
if let type = filter.type, q.type != type { return false}
if filter.realOnly, !q.isRealExam { return false}
switch filter.attemptState {
case.any:
break
case.unanswered:
if (records[q.id]?.attempts ?? 0) > 0 { return false}
case.wrong:
guard let record = records[q.id], record.wrongCount > 0 else { return false}
}
if filter.star == .star3Only, starLevel(q) < 3 { return false}
return true
}
if filter.star == .star3First {
result = result.enumerated().sorted { a, b in
let sa = starLevel(a.element)
let sb = starLevel(b.element)
if sa != sb { return sa > sb}
return a.offset < b.offset
}.map { $0.element }
}
return result
}

/// 无放回随机抽题（题量超过池子时取全部）。
static func randomSample(from pool: [QuizQuestion], count: Int) -> [QuizQuestion] {
guard count > 0, !pool.isEmpty else { return []}
return Array(pool.shuffled().prefix(min(count, pool.count)))
}

/// 模考组卷：单科从该科随机抽；混合按教基/体育各半抽
/// （一科不够时用另一科补齐），最后整体打乱顺序。
static func mockPaper(from questions: [QuizQuestion],
scope: QuizSubjectScope,
count: Int) -> [QuizQuestion] {
guard count > 0 else { return []}
switch scope {
case.beisong,.tiyu:
return randomSample(from: questions.filter { scope.contains($0)}, count: count)
case.all:
let beisong = questions.filter { $0.subject == .beisong}.shuffled()
let tiyu = questions.filter { $0.subject == .tiyu}.shuffled()
var picked: [QuizQuestion] = []
var bi = 0
var ti = 0
// 交替取题实现各半；一科取完后继续取另一科补齐。
while picked.count < count, bi < beisong.count || ti < tiyu.count {
if bi < beisong.count, picked.count < count {
picked.append(beisong[bi]); bi += 1
}
if ti < tiyu.count, picked.count < count {
picked.append(tiyu[ti]); ti += 1
}
}
return picked.shuffled()
}
}

/// 模考默认时长：每题 1.2 分钟（50 题 = 60 分钟），至少 5 分钟。
static func defaultMockMinutes(questionCount: Int) -> Int {
max(5, Int((Double(questionCount) * 1.2).rounded()))
}
}

// MARK: 模考记录与成绩单

struct QuizChapterBreakdown: Codable, Identifiable, Hashable {
var key: String
var title: String
var total: Int
var correct: Int

var id: String { key}
var accuracy: Double? { total > 0 ? Double(correct) / Double(total) : nil}
}

struct QuizMockRecord: Codable, Identifiable {
var id: String
var title: String
var scope: QuizSubjectScope
var questionIds: [String]
var selections: [String: [String]]
var markedIds: [String]
var startedAt: Date
var submittedAt: Date
var timeLimitSeconds: Int
var elapsedSeconds: Int
var correctCount: Int
var breakdown: [QuizChapterBreakdown]
// v2.13.10 章节随机刷题复用同一份记录与落盘（mock-records.json）：
// recordKind 为 "chapterRandom" 时是章节随机成绩，nil/"mock" 为旧模考
// 记录（全部可选字段，旧 JSON 缺键按 nil 解码，不迁移、不丢记录）。
// chapterId 存分类 id（教基章 id / 体育子章节合成 id），设置页按章回看；
// requestedCount 是用户选的 20/30，实际题数看 questionIds.count；
// typeBreakdown / knowledgeBreakdown 是错题分析的题型与知识点归类。
var recordKind: String? = nil
var chapterId: String? = nil
var requestedCount: Int? = nil
var typeBreakdown: [QuizChapterBreakdown]? = nil
var knowledgeBreakdown: [QuizChapterBreakdown]? = nil

var isChapterRandom: Bool { recordKind == "chapterRandom" }

var total: Int { questionIds.count}
var accuracy: Double? { total > 0 ? Double(correctCount) / Double(total) : nil}
/// 百分制得分（答对比例 × 100，四舍五入到整数）。
var score: Int {
guard total > 0 else { return 0}
return Int((Double(correctCount) / Double(total) * 100).rounded())
}
}

enum QuizMockScorer {
static func breakdown(questions: [QuizQuestion],
selections: [String: [String]],
chapterLabels: [String: String]) -> [QuizChapterBreakdown] {
var order: [String] = []
var byKey: [String: QuizChapterBreakdown] = [:]
for q in questions {
let key = q.chapterGroupKey
if byKey[key] == nil {
order.append(key)
byKey[key] = QuizChapterBreakdown(
key: key,
title: chapterLabels[key] ?? q.chapterGroupTitle,
total: 0, correct: 0)
}
byKey[key]?.total += 1
if q.isCorrect(selected: selections[q.id] ?? []) {
byKey[key]?.correct += 1
}
}
return order.compactMap { byKey[$0]}
}

static func correctCount(questions: [QuizQuestion],
selections: [String: [String]]) -> Int {
questions.filter { $0.isCorrect(selected: selections[$0.id] ?? [])}.count
}

/// 通用归类对错分布（章节 / 题型 / 知识点共用同一套计数口径，
/// 保持题目出现顺序，未答按答错计，与交卷判分一致）。
static func groupedBreakdown(questions: [QuizQuestion],
selections: [String: [String]],
key: (QuizQuestion) -> String,
title: (QuizQuestion) -> String) -> [QuizChapterBreakdown] {
var order: [String] = []
var byKey: [String: QuizChapterBreakdown] = [:]
for q in questions {
let k = key(q)
if byKey[k] == nil {
order.append(k)
byKey[k] = QuizChapterBreakdown(key: k, title: title(q), total: 0, correct: 0)
}
byKey[k]?.total += 1
if q.isCorrect(selected: selections[q.id] ?? []) {
byKey[k]?.correct += 1
}
}
return order.compactMap { byKey[$0]}
}

/// 按题型归类（单选 / 多选 / 判断），错题分析用。
static func typeBreakdown(questions: [QuizQuestion],
selections: [String: [String]]) -> [QuizChapterBreakdown] {
groupedBreakdown(questions: questions, selections: selections,
key: { $0.type.rawValue }, title: { $0.type.title })
}

/// 按知识点归类：优先 primary 映射的主考点（标题走内容目录），
/// 无映射时用题目 knowledgeTags 首个标签兜底，再没有归「未标注知识点」。
static func knowledgeBreakdown(questions: [QuizQuestion],
selections: [String: [String]],
primaryKnowledgeByQuestion: [String: String],
knowledgeTitles: [String: String]) -> [QuizChapterBreakdown] {
groupedBreakdown(questions: questions, selections: selections,
key: { q in
if let knowledgeId = primaryKnowledgeByQuestion[q.id] {
return "knowledge|\(knowledgeId)"
}
if let tag = q.knowledgeTags.first, !tag.isEmpty {
return "tag|\(tag)"
}
return "knowledge|unknown"
},
title: { q in
if let knowledgeId = primaryKnowledgeByQuestion[q.id] {
return knowledgeTitles[knowledgeId] ?? q.knowledgeTags.first ?? "未标注知识点"
}
return q.knowledgeTags.first ?? "未标注知识点"
})
}

/// 本组错题 id（未答也算错，与交卷判分、错题本口径一致）。
static func wrongQuestionIds(questions: [QuizQuestion],
selections: [String: [String]]) -> [String] {
questions.filter { !$0.isCorrect(selected: selections[$0.id] ?? [])}.map(\.id)
}
}

// MARK: 章节随机刷题（v2.13.10）

/// 章节随机纯逻辑：本章题池内无放回抽 20/30 题，题量不足按实际量抽。
/// 抽题本身复用 QuizPracticeEngine.randomSample，不另造随机口径。
enum QuizChapterRandomEngine {
static let countOptions = [20, 30]

/// 实际可抽题数 = min(所选题量, 本章题量)。
static func actualCount(poolCount: Int, requestedCount: Int) -> Int {
min(max(requestedCount, 0), max(poolCount, 0))
}

static func sample(from pool: [QuizQuestion], requestedCount: Int) -> [QuizQuestion] {
QuizPracticeEngine.randomSample(
from: pool, count: actualCount(poolCount: pool.count, requestedCount: requestedCount))
}
}

// MARK: 作答事件与统计

/// 一次作答事件（按天趋势用）。练习确认、提交/模考交卷时逐题记一条；
/// 旧版本没有事件日志，首次升级时由首次作答记录播种（见 QuizStore）。
struct QuizAnswerEvent: Codable, Identifiable {
var id: String
var questionId: String
var correct: Bool
var answeredAt: Date
}

struct QuizDailyStat: Identifiable {
var day: Date
var answered: Int
var correct: Int

var id: Date { day}
var accuracy: Double? { answered > 0 ? Double(correct) / Double(answered) : nil}
}

struct QuizGroupStat: Identifiable {
var key: String
var title: String
var total: Int
var attempted: Int
var correct: Int
var wrong: Int

var id: String { key}
/// 当前正确率（最近一次作答口径，与头部「当前正确率」一致）。
var accuracy: Double? { attempted > 0 ? Double(correct) / Double(attempted) : nil}
}

enum QuizStatisticsEngine {
/// 最近 N 天（含今天）的做题量与正确率；没做题的日子也保留 0 行，
/// 趋势图/列表不跳日。
static func dailyStats(events: [QuizAnswerEvent], days: Int,
calendar: Calendar = .current,
now: Date = Date()) -> [QuizDailyStat] {
let today = calendar.startOfDay(for: now)
var byDay: [Date: (answered: Int, correct: Int)] = [:]
for event in events {
let day = calendar.startOfDay(for: event.answeredAt)
var entry = byDay[day] ?? (0, 0)
entry.answered += 1
if event.correct { entry.correct += 1}
byDay[day] = entry
}
return (0..<max(days, 1)).reversed().compactMap { offset in
guard let day = calendar.date(byAdding:.day, value: -offset, to: today) else {
return nil
}
let entry = byDay[day] ?? (0, 0)
return QuizDailyStat(day: day, answered: entry.answered, correct: entry.correct)
}
}

/// 按组（章节/知识点）聚合：只统计做过的题的正确率，
/// 薄弱排行 = 已答 > 0 的组按正确率升序、已答量降序。
static func groupStats(
questions: [QuizQuestion],
records: [String: QuizAttemptRecord],
groupKey: (QuizQuestion) -> String?,
groupTitle: (String) -> String
) -> [QuizGroupStat] {
var byKey: [String: QuizGroupStat] = [:]
for q in questions {
guard let key = groupKey(q) else { continue}
var stat = byKey[key] ?? QuizGroupStat(
key: key, title: groupTitle(key), total: 0, attempted: 0, correct: 0, wrong: 0)
stat.total += 1
if let record = records[q.id], record.attempts > 0 {
stat.attempted += 1
if record.lastCorrect == true { stat.correct += 1}
if record.isInWrongBook { stat.wrong += 1}
}
byKey[key] = stat
}
return Array(byKey.values)
}

static func weakestFirst(_ stats: [QuizGroupStat], limit: Int) -> [QuizGroupStat] {
stats.filter { $0.attempted > 0}
.sorted { a, b in
let aa = a.accuracy ?? 1
let ba = b.accuracy ?? 1
if aa != ba { return aa < ba}
if a.attempted != b.attempted { return a.attempted > b.attempted}
return a.title < b.title
}
.prefix(limit)
.map { $0}
}
}

// MARK: 错题导出文本

enum QuizWrongExport {
static func text(questions: [QuizQuestion],
records: [String: QuizAttemptRecord],
exportedAt: Date = Date()) -> String {
let formatter = DateFormatter()
formatter.dateFormat = "yyyy-MM-dd HH:mm"
var lines: [String] = [
"错题本导出（共 \(questions.count) 道）",
"导出时间：\(formatter.string(from: exportedAt))",
"",
]
for (index, q) in questions.enumerated() {
lines.append("\(q.subject.title) · \(q.chapterGroupTitle) · \(q.type.title)")
if let material = q.material, !material.isEmpty {
lines.append(material)
}
lines.append(q.stem)
for option in q.options {
lines.append("\(option.key). \(option.text)")
}
let answerText = q.answer.sorted().joined(separator: "、")
lines.append("正确答案：\(answerText)")
if let record = records[q.id], !record.lastSelected.isEmpty {
lines.append("我的答案：\(record.lastSelected.sorted().joined(separator: "、"))（错了 \(record.wrongCount) 次）")
}
lines.append("解析：\(q.explanation.isEmpty ? "暂无解析。" : q.explanation)")
if let source = q.source, !source.isEmpty {
lines.append("来源：\(source)")
}
lines.append("")
lines.append(String(repeating: "-", count: 32))
lines.append("")
}
return lines.joined(separator: "\n")
}
}
