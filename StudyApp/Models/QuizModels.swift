import Foundation

// MARK: - 刷题题库 schema（v2.8.0）
//
// 商业题库不进公开仓库 / 公开 content.json / 公开网页 / 公开包。
// 公开包只带少量自写样例联调；正式题库优先私人包 Bundle 内置
// quiz-bank.json（装上即离线可刷，见 QuizBankSelection.swift），
// 登录后的 Firestore 私有集合 quizPrivate 同步降为可选的检查更新，
// 也可由用户从“文件”导入 JSON。导入与私有同步共用同一校验器。
//
// ID 按来源稳定，不编码映射后的章节；章节归属只放在 subject / partId /
// chapterId / subchapterId 字段里，后续改映射不牵动错题记录。

enum QuizSubject: String, Codable, CaseIterable {
case beisong
case tiyu

var title: String {
switch self {
case .beisong: return "教基"
case .tiyu: return "学科体育"
}
}

init?(normalizing raw: String) {
switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
case "beisong", "教基", "教育基础", "教育理论基础":
self = .beisong
case "tiyu", "体育", "学科体育":
self = .tiyu
default:
return nil
}
}
}

enum QuizQuestionType: String, Codable, CaseIterable {
case single
case multiple
case judgement

var title: String {
switch self {
case .single: return "单选"
case .multiple: return "多选"
case .judgement: return "判断"
}
}

init?(normalizing raw: String) {
switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
case "single", "single_choice", "single-choice", "单选", "单选题":
self = .single
case "multiple", "multiple_choice", "multiple-choice", "多选", "多选题":
self = .multiple
case "judgement", "judgment", "true_false", "true-false", "判断", "判断题":
self = .judgement
default:
return nil
}
}
}

struct QuizOption: Codable, Identifiable, Hashable {
var id: String { key}
let key: String
let text: String
let imageURL: String?

init(key: String, text: String, imageURL: String? = nil) {
self.key = key.uppercased()
self.text = text
self.imageURL = imageURL
}

private enum CodingKeys: String, CodingKey {
case key, text, imageURL
}

init(from decoder: Decoder) throws {
let c = try decoder.container(keyedBy: CodingKeys.self)
key = try c.decode(String.self, forKey: .key).uppercased()
text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
imageURL = try c.decodeIfPresent(String.self, forKey: .imageURL)
}
}

struct QuizQuestion: Codable, Identifiable, Hashable {
let id: String
let subject: QuizSubject
let partId: String?
let chapterId: String
let chapterTitle: String?
let subchapterId: String?
let subchapterTitle: String?
let order: Int
let originalChapter: String?
let originalPage: Int?
let cardKey: String?
let source: String?
let year: Int?
let type: QuizQuestionType
let stem: String
let options: [QuizOption]
/// 统一数组：单选/判断 1 个，多选多个。存选项原始 key，不存展示位置。
let answer: [String]
/// 允许为空；为空时 UI 明示“暂无解析”，不编造。
let explanation: String
let knowledgeTags: [String]
let tags: [String]
let qualityFlags: [String]
/// 材料题预留：同一 groupId 共用 material。
let groupId: String?
let material: String?
let stemImageURL: String?

var correctAnswerSet: Set<String> { Set(answer.map { $0.uppercased()})}

func isCorrect(selected: [String]) -> Bool {
Set(selected.map { $0.uppercased()}) == correctAnswerSet
}

private enum CodingKeys: String, CodingKey {
case id, subject, partId, chapterId, chapterTitle, subchapterId, subchapterTitle
case order, originalChapter, originalPage, cardKey, source, year, type, stem
case options, answer, explanation, knowledgeTags, tags, qualityFlags
case groupId, material, stemImageURL
}

init(
id: String,
subject: QuizSubject,
partId: String?,
chapterId: String,
chapterTitle: String? = nil,
subchapterId: String? = nil,
subchapterTitle: String? = nil,
order: Int,
originalChapter: String? = nil,
originalPage: Int? = nil,
cardKey: String? = nil,
source: String? = nil,
year: Int? = nil,
type: QuizQuestionType,
stem: String,
options: [QuizOption],
answer: [String],
explanation: String,
knowledgeTags: [String] = [],
tags: [String] = [],
qualityFlags: [String] = [],
groupId: String? = nil,
material: String? = nil,
stemImageURL: String? = nil
) {
self.id = id
self.subject = subject
self.partId = partId
self.chapterId = chapterId
self.chapterTitle = chapterTitle
self.subchapterId = subchapterId
self.subchapterTitle = subchapterTitle
self.order = order
self.originalChapter = originalChapter
self.originalPage = originalPage
self.cardKey = cardKey
self.source = source
self.year = year
self.type = type
self.stem = stem
self.options = options
self.answer = answer.map { $0.uppercased()}
self.explanation = explanation
self.knowledgeTags = knowledgeTags
self.tags = tags
self.qualityFlags = qualityFlags
self.groupId = groupId
self.material = material
self.stemImageURL = stemImageURL
}

init(from decoder: Decoder) throws {
let c = try decoder.container(keyedBy: CodingKeys.self)
id = try c.decode(String.self, forKey: .id)
let subjectRaw = try c.decode(String.self, forKey: .subject)
guard let parsedSubject = QuizSubject(normalizing: subjectRaw) else {
throw DecodingError.dataCorruptedError(
forKey: .subject, in: c, debugDescription: "未知 subject：\(subjectRaw)")
}
subject = parsedSubject
partId = try c.decodeIfPresent(String.self, forKey: .partId)
chapterId = try c.decode(String.self, forKey: .chapterId)
chapterTitle = try c.decodeIfPresent(String.self, forKey: .chapterTitle)
subchapterId = try c.decodeIfPresent(String.self, forKey: .subchapterId)
subchapterTitle = try c.decodeIfPresent(String.self, forKey: .subchapterTitle)
order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
originalChapter = try c.decodeIfPresent(String.self, forKey: .originalChapter)
originalPage = try c.decodeIfPresent(Int.self, forKey: .originalPage)
cardKey = try c.decodeIfPresent(String.self, forKey: .cardKey)
source = try c.decodeIfPresent(String.self, forKey: .source)
year = try c.decodeIfPresent(Int.self, forKey: .year)
let typeRaw = try c.decode(String.self, forKey: .type)
guard let parsedType = QuizQuestionType(normalizing: typeRaw) else {
throw DecodingError.dataCorruptedError(
forKey: .type, in: c, debugDescription: "未知 type：\(typeRaw)")
}
type = parsedType
stem = try c.decode(String.self, forKey: .stem)
options = try c.decode([QuizOption].self, forKey: .options)
answer = try c.decode([String].self, forKey: .answer).map { $0.uppercased()}
explanation = try c.decodeIfPresent(String.self, forKey: .explanation) ?? ""
knowledgeTags = try c.decodeIfPresent([String].self, forKey: .knowledgeTags) ?? []
tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
qualityFlags = try c.decodeIfPresent([String].self, forKey: .qualityFlags) ?? []
groupId = try c.decodeIfPresent(String.self, forKey: .groupId)
material = try c.decodeIfPresent(String.self, forKey: .material)
stemImageURL = try c.decodeIfPresent(String.self, forKey: .stemImageURL)
}
}

/// 题目→知识点映射（数据侧全量映射产出，随私有题库一起进 App）。
/// knowledgeId：教基为卡片 webKey，体育为卡 id；role 为 primary / secondary，
/// autoFreq 聚合只算 primary 且 uncertain 为 false 的（见 AutoFreq.swift）。
/// 映射只含 ID 与角色，不含题目原文；仍只走私有通道，不进公开仓库。
struct QuizMapping: Codable, Hashable {
let questionId: String
let knowledgeId: String
let role: String
let uncertain: Bool
let reason: String?

init(questionId: String, knowledgeId: String, role: String,
uncertain: Bool = false, reason: String? = nil) {
self.questionId = questionId
self.knowledgeId = knowledgeId
self.role = role
self.uncertain = uncertain
self.reason = reason
}

private enum CodingKeys: String, CodingKey {
case questionId, knowledgeId, role, uncertain, reason
}

init(from decoder: Decoder) throws {
let c = try decoder.container(keyedBy: CodingKeys.self)
questionId = try c.decode(String.self, forKey: .questionId)
knowledgeId = try c.decode(String.self, forKey: .knowledgeId)
role = try c.decode(String.self, forKey: .role)
uncertain = try c.decodeIfPresent(Bool.self, forKey: .uncertain) ?? false
reason = try c.decodeIfPresent(String.self, forKey: .reason)
}
}

struct QuizBankEnvelope: Codable {
var schemaVersion: Int
var revision: Int
var sourceKind: String
var sourceLabel: String
var savedAt: Date
var questions: [QuizQuestion]
/// 题目→知识点映射；旧缓存 / 样例题没有此键，按空处理。
/// Firestore 私有同步经 meta.mappingChunkIds 下发映射分片后填入。
var mappings: [QuizMapping]
/// 题目 id → 所在分片 id（quizPrivate/meta.chunkIndex），
/// 跳转未缓存题时据此只下载所在分片；没有索引时按分片顺序扫描。
var chunkIndex: [String: String]

init(schemaVersion: Int, revision: Int, sourceKind: String, sourceLabel: String,
savedAt: Date, questions: [QuizQuestion], mappings: [QuizMapping] = [],
chunkIndex: [String: String] = [:]) {
self.schemaVersion = schemaVersion
self.revision = revision
self.sourceKind = sourceKind
self.sourceLabel = sourceLabel
self.savedAt = savedAt
self.questions = questions
self.mappings = mappings
self.chunkIndex = chunkIndex
}

private enum CodingKeys: String, CodingKey {
case schemaVersion, revision, sourceKind, sourceLabel, savedAt, questions, mappings, chunkIndex
}

init(from decoder: Decoder) throws {
let c = try decoder.container(keyedBy: CodingKeys.self)
schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
revision = try c.decode(Int.self, forKey: .revision)
sourceKind = try c.decode(String.self, forKey: .sourceKind)
sourceLabel = try c.decode(String.self, forKey: .sourceLabel)
savedAt = try c.decode(Date.self, forKey: .savedAt)
questions = try c.decode([QuizQuestion].self, forKey: .questions)
mappings = try c.decodeIfPresent([QuizMapping].self, forKey: .mappings) ?? []
chunkIndex = try c.decodeIfPresent([String: String].self, forKey: .chunkIndex) ?? [:]
}
}

struct QuizImportEnvelope: Decodable {
let schemaVersion: Int?
let revision: Int?
let questions: [QuizQuestion]
let mappings: [QuizMapping]?
}

// MARK: - 校验器（导入 / 私有同步 / 样例共用）

enum QuizBankValidator {
static let supportedSchemaVersion = 1
/// Firestore 单文档上限 1MiB；payloadJson 按序列化字节控制在 700KB 内，
/// 给文档字段与索引开销留余量。一章可以拆多片。
static let maxChunkPayloadBytes = 700_000

static func validate(schemaVersion: Int, questions: [QuizQuestion]) -> [String] {
var errors: [String] = []
if schemaVersion != supportedSchemaVersion {
errors.append("schemaVersion=\(schemaVersion) 不受支持（当前只支持 \(supportedSchemaVersion)）")
}
if questions.isEmpty {
errors.append("题库为空")
}

var seenIds = Set<String>()
for (index, q) in questions.enumerated() {
let label = q.id.isEmpty ? "第 \(index + 1) 题" : q.id
if q.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
errors.append("\(label)：id 为空")
} else if q.id.contains(where: { $0.isWhitespace}) {
errors.append("\(label)：id 不能含空白")
} else if !seenIds.insert(q.id).inserted {
errors.append("\(label)：id 重复")
}

if q.chapterId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
errors.append("\(label)：chapterId 为空")
}
if q.subject == .beisong,
(q.partId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
errors.append("\(label)：教基题缺 partId")
}
if q.subject == .tiyu,
(q.subchapterId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
errors.append("\(label)：体育题缺 subchapterId")
}
if q.order < 0 {
errors.append("\(label)：order 不能为负数")
}
if q.stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
errors.append("\(label)：题干为空")
}
if q.options.count < 2 {
errors.append("\(label)：选项少于 2 个")
}

var optionKeys = Set<String>()
for option in q.options {
let key = option.key.uppercased()
if key.isEmpty || key.count != 1 || !"ABCDEFGHTF".contains(key) {
errors.append("\(label)：选项 key 不合法（\(option.key)）")
} else if !optionKeys.insert(key).inserted {
errors.append("\(label)：选项 key 重复（\(key)）")
}
let hasText = !option.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
let hasImage = !(option.imageURL ?? "").isEmpty
if !hasText && !hasImage {
errors.append("\(label)：选项 \(key) 既无文字也无图片")
}
}

let answerSet = Set(q.answer.map { $0.uppercased()})
if answerSet.isEmpty {
errors.append("\(label)：answer 为空")
}
if !answerSet.isSubset(of: optionKeys) {
errors.append("\(label)：answer 含不存在的选项")
}
switch q.type {
case .single,.judgement:
if answerSet.count != 1 {
errors.append("\(label)：\(q.type.title)题 answer 必须恰好 1 个")
}
case .multiple:
if answerSet.count < 2 {
errors.append("\(label)：多选题 answer 至少 2 个")
}
}
if let year = q.year,!(1900...2100).contains(year) {
errors.append("\(label)：year 不合理（\(year)）")
}
if let page = q.originalPage, page < 0 {
errors.append("\(label)：originalPage 不能为负数")
}
}
return errors
}

static func validateChunkPayload(_ payload: String) -> [String] {
let bytes = payload.utf8.count
if bytes > maxChunkPayloadBytes {
return ["分片 payload \(bytes) 字节，超过上限 \(maxChunkPayloadBytes) 字节"]
}
return []
}
}

// MARK: - 答题记录与统计

struct QuizAttemptRecord: Codable {
var firstSelected: [String]?
var firstCorrect: Bool?
var firstAnsweredAt: Date?
var lastSelected: [String] = []
var lastCorrect: Bool?
var attempts: Int = 0
var wrongCount: Int = 0
var correctStreak: Int = 0
/// 曾答错后，需在错题重练（选项重排）中连对 2 次才移出错题。
var mastered: Bool = false
var lastAnsweredAt: Date?
}

extension QuizAttemptRecord {
/// 错题本口径（单测层钉死，见 StudyAppTests/QuizWrongBookTests.swift）：
/// wrongCount > 0 且未 mastered 才进错题本（与 QuizFilter.wrong、
/// QuizStore.wrongQuestions、QuizStats.wrong 共用同一判断，不另起记账）。
var isInWrongBook: Bool { wrongCount > 0 && !mastered }

/// 一次作答的纯状态转移（原 QuizStore.recordAnswer 的记录更新部分逐行下沉，
/// 调用点行为不变：首次作答记 first*；曾答错的题普通重做对不算掌握，
/// 须在错题重练 shuffledRetry 中连对 2 次（correctStreak >= 2）才置 mastered）。
mutating func applyAnswer(correct: Bool, selected: [String], shuffledRetry: Bool, now: Date) {
if attempts == 0 {
firstSelected = selected
firstCorrect = correct
firstAnsweredAt = now
mastered = correct
}
lastSelected = selected
lastCorrect = correct
attempts += 1
lastAnsweredAt = now
if correct {
if wrongCount == 0 {
correctStreak += 1
mastered = true
} else if shuffledRetry {
correctStreak += 1
if correctStreak >= 2 {
mastered = true
}
} else {
// 普通练习里紧接着重做对，不直接移出错题；要到错题重练里
// 选项重排后连对 2 次，避免只记住选项位置。
correctStreak = 0
}
} else {
wrongCount += 1
correctStreak = 0
mastered = false
}
}
}

/// QuizStats 的纯计算（原 QuizStore.stats(for:) 逐行下沉，调用点行为不变）：
/// 只统计 attempts > 0 的记录；wrong 与错题本同口径；
/// mastered 计 mastered 标记，或从未答错且最近一次答对。
enum QuizStatsCalculator {
static func stats(questions: [QuizQuestion], records: [String: QuizAttemptRecord]) -> QuizStats {
var attempted = 0
var firstCorrect = 0
var currentCorrect = 0
var wrong = 0
var mastered = 0
for q in questions {
guard let record = records[q.id], record.attempts > 0 else { continue }
attempted += 1
if record.firstCorrect == true { firstCorrect += 1 }
if record.lastCorrect == true { currentCorrect += 1 }
if record.isInWrongBook { wrong += 1 }
if record.mastered || (record.wrongCount == 0 && record.lastCorrect == true) {
mastered += 1
}
}
return QuizStats(
total: questions.count,
attempted: attempted,
firstCorrect: firstCorrect,
currentCorrect: currentCorrect,
wrong: wrong,
mastered: mastered
)
}
}

struct QuizStats {
let total: Int
let attempted: Int
let firstCorrect: Int
let currentCorrect: Int
let wrong: Int
let mastered: Int

var firstAccuracy: Double? {
attempted > 0 ? Double(firstCorrect) / Double(attempted) : nil
}
var currentAccuracy: Double? {
attempted > 0 ? Double(currentCorrect) / Double(attempted) : nil
}
}

enum QuizMode: String, Codable, CaseIterable {
case practice
case exam

var title: String {
switch self {
case .practice: return "练习"
case .exam: return "提交"
}
}
}

enum QuizFilter: String, Codable, CaseIterable {
case all
case wrong
case unanswered

var title: String {
switch self {
case .all: return "全部"
case .wrong: return "错题"
case .unanswered: return "未答"
}
}
}

struct QuizSessionState: Codable {
var categoryId: String
var categoryTitle: String
var subject: QuizSubject
var partId: String?
var chapterId: String
var subchapterId: String?
var mode: QuizMode
var filter: QuizFilter
var questionIds: [String]
var index: Int
var selections: [String: [String]]
var revealedIds: [String]
var optionOrders: [String: [String]]
var submitted: Bool
var finished: Bool
var startedAt: Date
var updatedAt: Date
// v2.13.6 刷题模式扩展（全部可选，旧 session.json 缺键按 nil 解码）：
// markedIds 待复查标记、skippedIds 跳过、sessionKind 区分
// category/list/sequence/random/special/mock/review，
// 模考带 timeLimitSeconds + deadline（到时自动交卷）+ mockRecordId，
// 顺序练带 sequenceStartIndex（本组在全科顺序中的起始下标，续做定位）。
var markedIds: [String]? = nil
var skippedIds: [String]? = nil
var sessionKind: String? = nil
var timeLimitSeconds: Int? = nil
var deadline: Date? = nil
var mockRecordId: String? = nil
var sequenceStartIndex: Int? = nil
var mockScope: QuizSubjectScope? = nil
// v2.13.10 章节随机：用户所选题量（20/30），实际题数看 questionIds；
// chapterId 在章节随机会话里存分类 id（startCustomSession 传入），
// 结算记录据此按章回看。旧 session.json 缺键按 nil 解码。
var requestedCount: Int? = nil
}

struct QuizCategory: Identifiable, Hashable {
let id: String
let title: String
let subtitle: String
let subject: QuizSubject
let partId: String?
let chapterId: String
let chapterTitle: String?
let subchapterId: String?
let subchapterTitle: String?

func contains(_ question: QuizQuestion) -> Bool {
guard question.subject == subject else { return false}
let chapterMatches = question.chapterId == chapterId
|| (chapterTitle != nil && question.chapterId == chapterTitle)
|| (question.chapterTitle != nil && question.chapterTitle == chapterTitle)
guard chapterMatches else { return false}
guard let subchapterId else { return true}
return question.subchapterId == subchapterId
|| (subchapterTitle != nil && question.subchapterId == subchapterTitle)
|| (question.subchapterTitle != nil && question.subchapterTitle == subchapterTitle)
}
}

// MARK: - 题库与进度存储

@MainActor
final class QuizStore: ObservableObject {
static let shared = QuizStore()

@Published private(set) var bank: QuizBankEnvelope
@Published private(set) var records: [String: QuizAttemptRecord] = [:]
/// v2.9.0 收藏：用户手动收藏的题目 id 集合，与作答记录相互独立，
/// 存 quiz/favorites.json（与 records.json 同目录、同落盘方式，离线可用）。
@Published private(set) var favoriteIds: Set<String> = []
@Published private(set) var session: QuizSessionState?
/// v2.13.6：模考成绩单记录（本地保存，可回看/逐题回顾）。
@Published private(set) var mockRecords: [QuizMockRecord] = []
/// v2.13.6：进行中的模考会话（与普通 session 分开存，切换其他练习不丢卷）。
@Published private(set) var activeMockSession: QuizSessionState?
/// v2.13.6：作答事件日志（按天趋势统计用）。
@Published private(set) var answerEvents: [QuizAnswerEvent] = []
/// v2.13.6：顺序练进度（科目 rawValue → 全科顺序下标，退出再进续做）。
@Published private(set) var sequenceProgress: [String: Int] = [:]
@Published private(set) var isSyncing = false
/// 跳转按需下载分片中（QuizJumpView 加载态文案用）。
@Published private(set) var isFetchingChunk = false
/// 弹窗消息：只留给导入等显式操作；同步（可选更新）改走 syncNotice
/// inline 通知，不再弹窗打断刷题。
@Published var message: String?
/// 当前题库来源（内置 / 本机 / 样例），刷题页头部据此显示口径。
@Published private(set) var bankOrigin: QuizBankOrigin = .sample
/// 私人包内置题库元信息；公开包无内置或内置损坏时为 nil。
@Published private(set) var bundledBankInfo: QuizBundledBankInfo?
/// 题库加载诊断（内置损坏 / 缓存损坏 / 落盘失败）：刷题页头部
/// 非阻断提示，不静默回退样例题。
@Published private(set) var bankDiagnostic: String?
/// 同步（检查题库更新）的 inline 通知：成功 / 失败 / 未登录都走这里。
@Published private(set) var syncNotice: QuizSyncNotice?

/// 是否已有完整本地题库（内置或本机同步/导入），可离线刷。
var hasCompleteBank: Bool { bankOrigin != .sample }
/// 包内是否有可用的内置题库（私人包）。
var hasBundledBank: Bool { bundledBankInfo != nil }

func clearSyncNotice() {
syncNotice = nil
}

// v2.8.4 性能：派生数据缓存。原先 `questions` 每次访问都对全库（6768 题）
// 重新排序，列表每行调 questions(in:)/stats 时又整库 filter，滚动时反复
// 重算导致刷题页严重掉帧。改为：题库或作答记录变更时才失效，平时全走缓存。
private var sortedQuestionsCache: [QuizQuestion]?
private var questionByIdCache: [String: QuizQuestion]?
private var categoryQuestionsCache: [String: [QuizQuestion]] = [:]
private var categoryStatsCache: [String: QuizStats] = [:]
private var wrongQuestionsCache: [QuizQuestion]?
private var favoriteQuestionsCache: [QuizQuestion]?

/// 题库内容变了（导入/同步/合并分片）：全部派生缓存失效。
private func invalidateBankCaches() {
sortedQuestionsCache = nil
questionByIdCache = nil
categoryQuestionsCache = [:]
categoryStatsCache = [:]
wrongQuestionsCache = nil
favoriteQuestionsCache = nil
}

/// 只作答记录变了：依赖记录的分类题单（错题/未答筛选）与统计失效，
/// 排序与 id 索引不受影响、保留。
private func invalidateRecordCaches() {
wrongQuestionsCache = nil
categoryQuestionsCache = [:]
categoryStatsCache = [:]
}

let auth = FirebaseAuthStore.shared
private let fileManager = FileManager.default
private let encoder: JSONEncoder = {
let e = JSONEncoder()
e.dateEncodingStrategy = .iso8601
e.outputFormatting = [.sortedKeys]
return e
}()
private let decoder: JSONDecoder = {
let d = JSONDecoder()
d.dateDecodingStrategy = .iso8601
return d
}()

private var quizDirectory: URL {
let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
return docs.appendingPathComponent("quiz", isDirectory: true)
}
private var activeBankURL: URL { quizDirectory.appendingPathComponent("active-bank.json")}
private var recordsURL: URL { quizDirectory.appendingPathComponent("records.json")}
private var favoritesURL: URL { quizDirectory.appendingPathComponent("favorites.json")}
private var sessionURL: URL { quizDirectory.appendingPathComponent("session.json")}
private var mockRecordsURL: URL { quizDirectory.appendingPathComponent("mock-records.json")}
private var activeMockURL: URL { quizDirectory.appendingPathComponent("active-mock.json")}
private var answerEventsURL: URL { quizDirectory.appendingPathComponent("answer-events.json")}
private var sequenceProgressURL: URL { quizDirectory.appendingPathComponent("sequence-progress.json")}

private init() {
bank = QuizSampleBank.envelope
// 内置种子（UI 测试）优先于 reset：它要验的正是内置选择路径。
let resetForUITest = ProcessInfo.processInfo.arguments.contains("-uitest-quiz-reset")
&& !QuizBundledBankSeed.isActive
if resetForUITest {
records = [:]
session = nil
favoriteIds = []
mockRecords = []
activeMockSession = nil
answerEvents = []
sequenceProgress = [:]
saveRecords()
saveSession()
saveFavorites()
saveMockRecords()
saveActiveMock()
saveAnswerEvents()
saveSequenceProgress()
// 同步删本机题库缓存：否则无 reset 的重启（如作答记录持久化用例）
// 会选到先前用例/同步留下的 active-bank，题单与样例假设对不上。
try? fileManager.removeItem(at: activeBankURL)
return
}
// 题库选择（QuizBankSelector 纯逻辑，单测钉死）：私人包内置
// quiz-bank.json 存在且校验通过时，优先于样例题 / 旧 revision /
// 同 revision 更小题量的本机缓存；仅本机同步/导入题库 revision
// 更高（或同 revision 题量不少于内置）才保留本机。内置损坏产出
// 诊断文案 + 日志，不静默样例；公开包无内置文件不报诊断。
let localLoad = loadLocalBank()
let bundledLoad: (bank: QuizBankEnvelope?, diagnostic: String?,
infoOverride: QuizBundledBankInfo?)
let localForSelection: QuizBankEnvelope?
let localDiagnosticForSelection: String?
if QuizBundledBankSeed.isActive {
// UI 测试内置种子：合成全量题库模拟私人包内置，并模拟本机留有
// 样例 active-bank 的用户场景，走同一条选择路径；不落盘。
bundledLoad = (QuizBundledBankSeed.envelope(), nil, nil)
localForSelection = QuizSampleBank.envelope
localDiagnosticForSelection = nil
} else {
bundledLoad = loadBundledBank(local: localLoad.bank)
localForSelection = localLoad.bank
localDiagnosticForSelection = localLoad.diagnostic
}
let selection = QuizBankSelector.select(
local: localForSelection,
localDiagnostic: localDiagnosticForSelection,
bundled: bundledLoad.bank,
bundledDiagnostic: bundledLoad.diagnostic,
bundledInfoOverride: bundledLoad.infoOverride,
sample: QuizSampleBank.envelope)
bank = selection.bank
bankOrigin = selection.origin
bundledBankInfo = selection.bundledInfo
bankDiagnostic = selection.diagnostic
AppLog.event(.quiz, "quiz_bank_selected origin=\(selection.origin.rawValue) revision=\(bank.revision) questions=\(bank.questions.count) bundled=\(bundledBankInfo != nil)")
if selection.shouldPersistBundled, !QuizBundledBankSeed.isActive {
// 首次采用内置即落盘 active-bank，后续启动零网络直达；
// 落盘失败不打断本次刷题（内存里已是全量题库），但要明示。
do {
try saveActiveBank(bank)
AppLog.event(.quiz, "quiz_bank_bundled_persisted revision=\(bank.revision) questions=\(bank.questions.count)")
} catch {
AppLog.error(.quiz, "quiz_bank_bundled_persist_failed")
bankDiagnostic = "内置题库已加载，但写入本机缓存失败；本次可离线刷，重启后会重新从包内读取。"
}
}
// UI 测试跳转种子：合成自写题覆盖本机题库，保证结果确定、不落盘。
if ProcessInfo.processInfo.arguments.contains(QuizJumpSeedArgs.cached) {
bank = QuizJumpSeed.envelope(questions: QuizJumpSeed.cachedQuestions)
bankOrigin = .sample
bundledBankInfo = nil
bankDiagnostic = nil
} else if ProcessInfo.processInfo.arguments.contains(QuizJumpSeedArgs.download) {
bank = QuizJumpSeed.envelope(questions: QuizJumpSeed.downloadQuestions)
bankOrigin = .sample
bundledBankInfo = nil
bankDiagnostic = nil
}
if let data = try? Data(contentsOf: recordsURL),
let loaded = try? decoder.decode([String: QuizAttemptRecord].self, from: data) {
records = loaded
}
if let loaded = QuizFavoritesFile.load(from: favoritesURL) {
favoriteIds = loaded
}
if let data = try? Data(contentsOf: sessionURL),
let loaded = try? decoder.decode(QuizSessionState.self, from: data) {
session = loaded
}
if let data = try? Data(contentsOf: mockRecordsURL),
let loaded = try? decoder.decode([QuizMockRecord].self, from: data) {
mockRecords = loaded
}
if let data = try? Data(contentsOf: activeMockURL),
let loaded = try? decoder.decode(QuizSessionState.self, from: data),
!loaded.submitted {
activeMockSession = loaded
}
let answerEventsFileExisted = fileManager.fileExists(atPath: answerEventsURL.path)
if let data = try? Data(contentsOf: answerEventsURL),
let loaded = try? decoder.decode([QuizAnswerEvent].self, from: data) {
answerEvents = loaded
}
if let data = try? Data(contentsOf: sequenceProgressURL),
let loaded = try? decoder.decode([String: Int].self, from: data) {
sequenceProgress = loaded
}
// 旧版本没有作答事件日志：首次升级用每题首次作答时间播种，
// 按天趋势不至于从零开始；之后的新作答逐条追加（见 recordAnswer）。
if !answerEventsFileExisted, answerEvents.isEmpty, !records.isEmpty {
answerEvents = records.compactMap { questionId, record in
guard let at = record.firstAnsweredAt, let correct = record.firstCorrect else { return nil }
return QuizAnswerEvent(id: "seed-\(questionId)", questionId: questionId,
correct: correct, answeredAt: at)
}.sorted { $0.answeredAt < $1.answeredAt }
saveAnswerEvents()
}
// 跳转 / 内置种子模式：会话与记录也清内存，保证刷题页从首题开始、
// 结果确定（只清内存不落盘，种子参数只在 UI 测试出现）。
if QuizJumpSeedArgs.isActive || QuizBundledBankSeed.isActive {
records = [:]
favoriteIds = []
session = nil
mockRecords = []
activeMockSession = nil
answerEvents = []
sequenceProgress = [:]
}
}

var questions: [QuizQuestion] {
if let sortedQuestionsCache { return sortedQuestionsCache }
let sorted = bank.questions.sorted {
if $0.subject != $1.subject { return $0.subject.rawValue < $1.subject.rawValue}
if $0.chapterId != $1.chapterId { return $0.chapterId < $1.chapterId}
if ($0.subchapterId ?? "") != ($1.subchapterId ?? "") {
return ($0.subchapterId ?? "") < ($1.subchapterId ?? "")
}
if $0.order != $1.order { return $0.order < $1.order}
return $0.id < $1.id
}
sortedQuestionsCache = sorted
return sorted
}

func question(id: String) -> QuizQuestion? {
if questionByIdCache == nil {
questionByIdCache = Dictionary(bank.questions.map { ($0.id, $0) },
uniquingKeysWith: { first, _ in first })
}
return questionByIdCache?[id]
}

func questions(in category: QuizCategory, filter: QuizFilter) -> [QuizQuestion] {
let cacheKey = "\(category.id)|\(filter.rawValue)"
if let cached = categoryQuestionsCache[cacheKey] { return cached }
let result = questions.filter { q in
guard category.contains(q) else { return false}
switch filter {
case .all:
return true
case .wrong:
guard let record = records[q.id] else { return false}
return record.isInWrongBook
case .unanswered:
return (records[q.id]?.attempts ?? 0) == 0
}
}
categoryQuestionsCache[cacheKey] = result
return result
}

// MARK: - v2.9.0 错题本与收藏（跨分类题单，全部从现有数据派生）

/// 错题本口径（与 QuizFilter.wrong、QuizStats.wrong 完全一致，不另起记账）：
/// 作答记录里 wrongCount > 0 且尚未 mastered 的题。掌握口径同样沿用
/// recordAnswer 既有规则——曾答错的题要在错题重练（选项重排）中连对
/// 2 次才置 mastered、移出错题本；普通练习里紧接着重做对不算。
/// 排序：最近答错的在前（按 lastAnsweredAt 倒序）。
func wrongQuestions() -> [QuizQuestion] {
if let wrongQuestionsCache { return wrongQuestionsCache }
let result = questions
.filter { q in
guard let record = records[q.id] else { return false }
return record.isInWrongBook
}
.sorted { a, b in
let da = records[a.id]?.lastAnsweredAt ?? .distantPast
let db = records[b.id]?.lastAnsweredAt ?? .distantPast
if da != db { return da > db }
return a.id < b.id
}
wrongQuestionsCache = result
return result
}

func isFavorite(_ questionId: String) -> Bool {
favoriteIds.contains(questionId)
}

func toggleFavorite(_ questionId: String) {
favoriteIds = QuizFavoritesFile.toggled(favoriteIds, questionId: questionId)
favoriteQuestionsCache = nil
saveFavorites()
}

/// 收藏题单：按题库顺序（科目/章节/order）排列，与分类列表观感一致。
func favoriteQuestions() -> [QuizQuestion] {
if let favoriteQuestionsCache { return favoriteQuestionsCache }
let result = questions.filter { favoriteIds.contains($0.id) }
favoriteQuestionsCache = result
return result
}

/// 错题本 / 收藏共用的自定义题单会话：题目快照由调用方按当时的
/// wrongQuestions()/favoriteQuestions() 传入。filter 传 .wrong 时与
/// 章节内错题重练完全同规：选项重排、判分走 shuffledRetry（连对 2 次
/// 掌握）；传 .all 时为普通练习。同一题单（id 集合相同）再次进入时
/// 恢复原会话、只把页码挪到 startIndex；题单变了（有题被掌握移出
/// 或新收藏）则按新快照重开。
func startListSession(listId: String, title: String, questionIds: [String],
                      mode: QuizMode, filter: QuizFilter,
                      startIndex: Int = 0, forceRestart: Bool = false) -> QuizSessionState {
let validIds = questionIds.filter { question(id: $0) != nil }
if !forceRestart, let existing = session,
existing.categoryId == listId,
existing.mode == mode,
existing.filter == filter,
Set(existing.questionIds) == Set(validIds),
!existing.questionIds.isEmpty {
var resumed = existing
resumed.index = min(max(startIndex, 0), existing.questionIds.count - 1)
session = resumed
saveSession()
return resumed
}
var optionOrders: [String: [String]] = [:]
if filter == .wrong {
for id in validIds {
if let q = question(id: id) {
optionOrders[id] = shuffledOptionKeys(for: q)
}
}
}
let now = Date()
let newSession = QuizSessionState(
categoryId: listId,
categoryTitle: title,
subject: validIds.first.flatMap { question(id: $0)?.subject } ?? .beisong,
partId: nil,
chapterId: listId,
subchapterId: nil,
mode: mode,
filter: filter,
questionIds: validIds,
index: validIds.isEmpty ? 0 : min(max(startIndex, 0), validIds.count - 1),
selections: [:],
revealedIds: [],
optionOrders: optionOrders,
submitted: false,
finished: false,
startedAt: now,
updatedAt: now
)
session = newSession
saveSession()
return newSession
}

/// 全库总统计（刷题页头部用）：走缓存。
func overallStats() -> QuizStats {
if let cached = categoryStatsCache["__overall__"] { return cached }
let value = stats(for: questions)
categoryStatsCache["__overall__"] = value
return value
}

/// 分类行专用统计（.all 口径）：走缓存，列表滚动时不再整库重算。
func stats(for category: QuizCategory) -> QuizStats {
if let cached = categoryStatsCache[category.id] { return cached }
let value = stats(for: questions(in: category, filter: .all))
categoryStatsCache[category.id] = value
return value
}

/// 多个互不重叠分类的合计统计（体育学科行 = 其子章节之和）：逐个走缓存再相加。
func stats(for categories: [QuizCategory]) -> QuizStats {
var total = QuizStats(total: 0, attempted: 0, firstCorrect: 0,
                      currentCorrect: 0, wrong: 0, mastered: 0)
for category in categories {
let s = stats(for: category)
total = QuizStats(total: total.total + s.total,
                  attempted: total.attempted + s.attempted,
                  firstCorrect: total.firstCorrect + s.firstCorrect,
                  currentCorrect: total.currentCorrect + s.currentCorrect,
                  wrong: total.wrong + s.wrong,
                  mastered: total.mastered + s.mastered)
}
return total
}

func stats(for questions: [QuizQuestion]) -> QuizStats {
QuizStatsCalculator.stats(questions: questions, records: records)
}

// MARK: 会话

func startOrResumeSession(category: QuizCategory, mode: QuizMode, filter: QuizFilter) -> QuizSessionState {
if let existing = session,
existing.categoryId == category.id,
existing.mode == mode,
existing.filter == filter,
!existing.questionIds.isEmpty,
existing.questionIds.allSatisfy({ question(id: $0) != nil}) {
return existing
}
return makeSession(category: category, mode: mode, filter: filter)
}

func restartSession(category: QuizCategory, mode: QuizMode, filter: QuizFilter) -> QuizSessionState {
makeSession(category: category, mode: mode, filter: filter)
}

private func makeSession(category: QuizCategory, mode: QuizMode, filter: QuizFilter) -> QuizSessionState {
let list = questions(in: category, filter: filter)
var optionOrders: [String: [String]] = [:]
if filter == .wrong {
for q in list {
optionOrders[q.id] = shuffledOptionKeys(for: q)
}
}
let now = Date()
let newSession = QuizSessionState(
categoryId: category.id,
categoryTitle: category.title,
subject: category.subject,
partId: category.partId,
chapterId: category.chapterId,
subchapterId: category.subchapterId,
mode: mode,
filter: filter,
questionIds: list.map(\.id),
index: 0,
selections: [:],
revealedIds: [],
optionOrders: optionOrders,
submitted: false,
finished: false,
startedAt: now,
updatedAt: now
)
session = newSession
saveSession()
return newSession
}

func updateSession(_ updated: QuizSessionState) {
var copy = updated
copy.updatedAt = Date()
if !copy.questionIds.isEmpty {
copy.index = min(max(copy.index, 0), copy.questionIds.count - 1)
} else {
copy.index = 0
}
session = copy
saveSession()
// 顺序练：记住离开时的全科位置，下次打开接着做。
if copy.sessionKind == "sequence" {
let globalIndex = (copy.sequenceStartIndex ?? 0) + copy.index
if sequenceProgress[copy.subject.rawValue] != globalIndex {
sequenceProgress[copy.subject.rawValue] = globalIndex
saveSequenceProgress()
}
}
// 模考：进行中单独存一份（切去做别的练习也不丢卷）；交卷后清掉。
if copy.sessionKind == "mock" {
if copy.submitted {
if activeMockSession != nil {
activeMockSession = nil
saveActiveMock()
}
} else {
activeMockSession = copy
saveActiveMock()
}
}
}


// MARK: v2.13.6 自定义题单会话（顺序 / 随机 / 专项 / 模考 / 回顾）

/// 自定义题单会话：题目快照由调用方组好（顺序批次 / 随机抽题 /
/// 专项筛选 / 模考组卷 / 成绩单回顾）。resumeExisting 时同 id 同题单
/// 的未完成会话直接续做（顺序练退出再进接着上次位置）；
/// forceRestart 每次重开（随机/专项/新模考）。
func startCustomSession(
id: String, title: String, questionIds: [String],
mode: QuizMode, filter: QuizFilter, kind: String,
timeLimitSeconds: Int? = nil,
sequenceStartIndex: Int? = nil,
mockScope: QuizSubjectScope? = nil,
resumeExisting: Bool = false,
forceRestart: Bool = false,
initialSelections: [String: [String]] = [:],
initialMarkedIds: [String] = [],
submitted: Bool = false,
initialIndex: Int = 0,
requestedCount: Int? = nil,
chapterId: String? = nil
) -> QuizSessionState {
let validIds = questionIds.filter { question(id: $0) != nil }
if resumeExisting, !forceRestart, let existing = session,
existing.categoryId == id,
existing.sessionKind == kind,
existing.mode == mode,
existing.filter == filter,
existing.questionIds == validIds,
!existing.questionIds.isEmpty,
!existing.finished {
return existing
}
var optionOrders: [String: [String]] = [:]
if filter == .wrong {
for qid in validIds {
if let q = question(id: qid) {
optionOrders[qid] = shuffledOptionKeys(for: q)
}
}
}
let now = Date()
let newSession = QuizSessionState(
categoryId: id,
categoryTitle: title,
subject: validIds.first.flatMap { question(id: $0)?.subject } ?? .beisong,
partId: nil,
chapterId: chapterId ?? id,
subchapterId: nil,
mode: mode,
filter: filter,
questionIds: validIds,
index: validIds.isEmpty ? 0 : min(max(initialIndex, 0), validIds.count - 1),
selections: initialSelections,
revealedIds: submitted ? validIds : [],
optionOrders: optionOrders,
submitted: submitted,
finished: submitted,
startedAt: now,
updatedAt: now,
markedIds: initialMarkedIds,
skippedIds: [],
sessionKind: kind,
timeLimitSeconds: timeLimitSeconds,
deadline: (kind == "mock" && !submitted)
? timeLimitSeconds.map { now.addingTimeInterval(TimeInterval($0)) } : nil,
mockRecordId: (kind == "mock" || kind == "chapterRandom") ? id : nil,
sequenceStartIndex: sequenceStartIndex,
mockScope: mockScope,
requestedCount: requestedCount
)
session = newSession
saveSession()
if kind == "mock", !submitted {
activeMockSession = newSession
saveActiveMock()
}
return newSession
}

/// 顺序练当前进度下标（全科顺序，0 起）；无记录为 0。
func sequenceCursor(subject: QuizSubject) -> Int {
max(sequenceProgress[subject.rawValue] ?? 0, 0)
}

func resetSequence(subject: QuizSubject) {
sequenceProgress[subject.rawValue] = 0
saveSequenceProgress()
if session?.sessionKind == "sequence", session?.subject == subject {
session = nil
saveSession()
}
}

/// 继续进行中的模考（题单仍有效才恢复）。
func resumeActiveMock() -> QuizSessionState? {
guard let active = activeMockSession,
!active.questionIds.isEmpty,
active.questionIds.allSatisfy({ question(id: $0) != nil }) else {
return nil
}
session = active
saveSession()
return active
}

func discardActiveMock() {
activeMockSession = nil
saveActiveMock()
if session?.sessionKind == "mock", session?.submitted == false {
session = nil
saveSession()
}
}

/// 章节随机成绩记录（与模考同存 mock-records.json，按 recordKind 区分；
/// mockRecords 已是新→旧顺序，过滤后保持）。
var chapterRandomRecords: [QuizMockRecord] {
mockRecords.filter(\.isChapterRandom)
}

/// 某章节的随机刷题记录（设置页回看用，chapterId 为分类 id）。
func chapterRandomRecords(chapterId: String) -> [QuizMockRecord] {
chapterRandomRecords.filter { $0.chapterId == chapterId }
}

/// 模考交卷结算：生成成绩单记录并本地保存（同 id 幂等，自动交卷与
/// 手动交卷重复触发不重复记）。chapterLabels 为章节键→中文名映射。
@discardableResult
func finalizeMock(session submittedSession: QuizSessionState,
chapterLabels: [String: String]) -> QuizMockRecord? {
finalizeReport(session: submittedSession, chapterLabels: chapterLabels,
knowledgeTitles: [:])
}

/// 章节随机提交结算：复用模考同一套成绩记录与落盘，额外带题型 /
/// 知识点归类供错题分析；错题进错题本走 submitExam 的 recordAnswer
/// 既有口径，这里不重复记账。
@discardableResult
func finalizeChapterRandom(session submittedSession: QuizSessionState,
chapterLabels: [String: String],
knowledgeTitles: [String: String]) -> QuizMockRecord? {
finalizeReport(session: submittedSession, chapterLabels: chapterLabels,
knowledgeTitles: knowledgeTitles)
}

private func finalizeReport(session submittedSession: QuizSessionState,
chapterLabels: [String: String],
knowledgeTitles: [String: String]) -> QuizMockRecord? {
let kind = submittedSession.sessionKind
guard kind == "mock" || kind == "chapterRandom" else { return nil }
let recordId = submittedSession.mockRecordId ?? submittedSession.categoryId
if let existing = mockRecords.first(where: { $0.id == recordId }) {
return existing
}
let questions = submittedSession.questionIds.compactMap { question(id: $0) }
let submittedAt = Date()
let limit = submittedSession.timeLimitSeconds ?? 0
let rawElapsed = Int(submittedAt.timeIntervalSince(submittedSession.startedAt))
let elapsed = limit > 0 ? min(max(rawElapsed, 0), limit) : max(rawElapsed, 0)
let isChapterRandom = kind == "chapterRandom"
let record = QuizMockRecord(
id: recordId,
title: submittedSession.categoryTitle,
scope: submittedSession.mockScope
?? (submittedSession.subject == .tiyu ? .tiyu : .beisong),
questionIds: submittedSession.questionIds,
selections: submittedSession.selections,
markedIds: submittedSession.markedIds ?? [],
startedAt: submittedSession.startedAt,
submittedAt: submittedAt,
timeLimitSeconds: limit,
elapsedSeconds: elapsed,
correctCount: QuizMockScorer.correctCount(
questions: questions, selections: submittedSession.selections),
breakdown: QuizMockScorer.breakdown(
questions: questions, selections: submittedSession.selections,
chapterLabels: chapterLabels),
recordKind: isChapterRandom ? "chapterRandom" : nil,
chapterId: isChapterRandom ? submittedSession.chapterId : nil,
requestedCount: isChapterRandom ? submittedSession.requestedCount : nil,
typeBreakdown: isChapterRandom
? QuizMockScorer.typeBreakdown(
questions: questions, selections: submittedSession.selections) : nil,
knowledgeBreakdown: isChapterRandom
? QuizMockScorer.knowledgeBreakdown(
questions: questions, selections: submittedSession.selections,
primaryKnowledgeByQuestion: QuizStarResolver
.primaryKnowledgeByQuestion(mappings: bank.mappings),
knowledgeTitles: knowledgeTitles) : nil
)
mockRecords.insert(record, at: 0)
saveMockRecords()
if activeMockSession?.mockRecordId == recordId {
activeMockSession = nil
saveActiveMock()
}
return record
}

/// 错题重练时重排选项，避免只记住位置。顺序随作答次数变化。
private func shuffledOptionKeys(for question: QuizQuestion) -> [String] {
var keys = question.options.map(\.key)
guard keys.count > 2 else { return keys}
var seed = UInt64(question.id.utf8.reduce(0) { ($0 &* 131) &+ UInt64($1)})
seed &+= UInt64((records[question.id]?.attempts ?? 0) + 1) &* 2_654_435_761
func nextRandom() -> UInt64 {
seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
return seed >> 33
}
for i in stride(from: keys.count - 1, through: 1, by: -1) {
let j = Int(nextRandom() % UInt64(i + 1))
keys.swapAt(i, j)
}
if keys == question.options.map(\.key) {
keys.swapAt(0, 1)
}
return keys
}

// MARK: 判分记录

func recordAnswer(question: QuizQuestion, selected: [String], shuffledRetry: Bool) {
let correct = question.isCorrect(selected: selected)
let now = Date()
var record = records[question.id] ?? QuizAttemptRecord()
record.applyAnswer(correct: correct, selected: selected, shuffledRetry: shuffledRetry, now: now)
records[question.id] = record
answerEvents.append(QuizAnswerEvent(
id: UUID().uuidString, questionId: question.id, correct: correct, answeredAt: now))
if answerEvents.count > 20000 {
answerEvents.removeFirst(answerEvents.count - 20000)
}
invalidateRecordCaches()
saveRecords()
saveAnswerEvents()
}

// MARK: 导入

func importBank(data: Data) {
do {
let questions: [QuizQuestion]
let schemaVersion: Int
let revision: Int
let mappings: [QuizMapping]
if let envelope = try? decoder.decode(QuizImportEnvelope.self, from: data) {
questions = envelope.questions
schemaVersion = envelope.schemaVersion ?? QuizBankValidator.supportedSchemaVersion
revision = envelope.revision ?? 1
// mappings 随题库一起保留（autoFreq 本机聚合用）；没带的按空处理。
mappings = envelope.mappings ?? []
} else {
questions = try decoder.decode([QuizQuestion].self, from: data)
schemaVersion = QuizBankValidator.supportedSchemaVersion
revision = 1
mappings = []
}
let errors = QuizBankValidator.validate(schemaVersion: schemaVersion, questions: questions)
guard errors.isEmpty else {
message = "导入校验未通过：\n" + errors.prefix(8).joined(separator: "\n")
return
}
let imported = QuizBankEnvelope(
schemaVersion: schemaVersion,
revision: revision,
sourceKind: "imported",
sourceLabel: "本地导入题库",
savedAt: Date(),
questions: questions,
mappings: mappings
)
try saveActiveBank(imported)
bank = imported
bankOrigin = .local
bankDiagnostic = nil
syncNotice = nil
invalidateBankCaches()
session = nil
saveSession()
message = "导入成功：共 \(QuizCountFormatter.string(questions.count)) 题。"
if let info = bundledBankInfo,
!QuizBankSelector.localShouldWin(
localRevision: revision, localQuestionCount: questions.count,
localSourceKind: imported.sourceKind,
bundledRevision: info.revision, bundledQuestionCount: info.questionCount) {
// 导入是显式操作，本次照用；但它压不过内置，重启会恢复内置，
// 先说清，免得下次打开题量变回去以为丢了数据。
message = (message ?? "") + "\n注意：该题库版本 / 题量低于包内内置题库，重启 App 后将恢复内置题库。"
}
} catch {
message = "导入失败：文件不是有效的题库 JSON，或字段不符合刷题 schema。"
}
}

/// 读本机缓存题库：文件不存在返回 (nil, nil)；存在但读取 / 解码 /
/// 校验失败返回诊断文案并记日志，不静默当作没有缓存。
private func loadLocalBank() -> (bank: QuizBankEnvelope?, diagnostic: String?) {
guard fileManager.fileExists(atPath: activeBankURL.path) else {
return (nil, nil)
}
do {
let data = try Data(contentsOf: activeBankURL)
switch QuizBankLoader.decode(
data: data, sourceName: "本机题库缓存",
fallbackSourceKind: "private", fallbackSourceLabel: "本机题库") {
case .success(let loaded):
return (loaded, nil)
case .failure(let failure):
AppLog.error(.quiz, "quiz_bank_local_load_failed \(failure.logDetail)")
return (nil, failure.diagnostic)
}
} catch {
AppLog.error(.quiz, "quiz_bank_local_read_failed")
return (nil, "本机题库缓存读取失败，未使用缓存题库。")
}
}

/// 读私人包内置题库：包内无 quiz-bank.json（公开包）返回全 nil
/// 不报诊断；文件在但读取 / 解码 / 校验失败返回诊断文案并记日志，
/// 刷题页头部非阻断提示，绝不静默回退样例题。
/// 本机题库已确认压过内置（revision 更高，或同 revision 题量不少于
/// 内置）时只 peek 内置元信息、不整库解码，稳态启动不解码第二遍
/// 全量题库；peek 不出元信息时走完整解码产出诊断。
private func loadBundledBank(local: QuizBankEnvelope?)
-> (bank: QuizBankEnvelope?, diagnostic: String?,
infoOverride: QuizBundledBankInfo?) {
guard let url = QuizBankLoader.bundledBankURL() else {
return (nil, nil, nil)
}
do {
let data = try Data(contentsOf: url)
if let local, let info = QuizBankLoader.peekMetadata(data: data),
QuizBankSelector.localShouldWin(
localRevision: local.revision,
localQuestionCount: local.questions.count,
localSourceKind: local.sourceKind,
bundledRevision: info.revision,
bundledQuestionCount: info.questionCount) {
return (nil, nil, info)
}
switch QuizBankLoader.decode(
data: data, sourceName: "内置题库",
fallbackSourceKind: "bundled", fallbackSourceLabel: "正式题库") {
case .success(let loaded):
return (loaded, nil, nil)
case .failure(let failure):
AppLog.error(.quiz, "quiz_bank_bundled_load_failed \(failure.logDetail)")
return (nil, failure.diagnostic, nil)
}
} catch {
AppLog.error(.quiz, "quiz_bank_bundled_read_failed")
return (nil, "内置题库文件读取失败，未使用包内题库。", nil)
}
}

/// 回到默认题库：有内置题库时恢复内置（绝不把用户带回 8 道样例题），
/// 无内置（公开包）时才切回自写样例题。
func clearCustomBank() {
if hasBundledBank {
let bundledLoad: (bank: QuizBankEnvelope?, diagnostic: String?,
infoOverride: QuizBundledBankInfo?) =
QuizBundledBankSeed.isActive
? (QuizBundledBankSeed.envelope(), nil, nil)
: loadBundledBank(local: nil)
guard let bundled = bundledLoad.bank else {
// 内置此刻读不到：保留当前题库并明示，不静默切样例。
bankDiagnostic = bundledLoad.diagnostic
syncNotice = QuizSyncNotice(
text: QuizSyncNoticeText.failure(
"恢复内置题库失败。", hasCompleteBank: hasCompleteBank),
isError: true)
return
}
let selection = QuizBankSelector.select(
local: nil, bundled: bundled, sample: QuizSampleBank.envelope)
bank = selection.bank
bankOrigin = .bundled
bundledBankInfo = selection.bundledInfo
bankDiagnostic = nil
invalidateBankCaches()
session = nil
saveSession()
if !QuizBundledBankSeed.isActive {
do {
try saveActiveBank(bank)
} catch {
AppLog.error(.quiz, "quiz_bank_bundled_persist_failed")
bankDiagnostic = "内置题库已加载，但写入本机缓存失败；本次可离线刷，重启后会重新从包内读取。"
}
}
syncNotice = QuizSyncNotice(
text: "已恢复内置题库：共 \(QuizCountFormatter.string(bank.questions.count)) 题（revision \(bank.revision)），可离线刷。",
isError: false)
return
}
try? fileManager.removeItem(at: activeBankURL)
bank = QuizSampleBank.envelope
bankOrigin = .sample
bankDiagnostic = nil
syncNotice = nil
invalidateBankCaches()
session = nil
saveSession()
message = "已切回自写样例题。"
}

// MARK: Firestore 私有同步

/// 同步失败 / 格式问题的统一出口：inline 通知（刷题页头部可见），
/// 不走 message 弹窗；已有完整题库时文案明确可继续离线刷。
private func setSyncFailure(_ detail: String) {
syncNotice = QuizSyncNotice(
text: QuizSyncNoticeText.failure(detail, hasCompleteBank: hasCompleteBank),
isError: true)
AppLog.error(.quiz, "quiz_sync_failed hasCompleteBank=\(hasCompleteBank)")
}


/// 私有集合结构：
/// - quizPrivate/meta：{schemaVersion, revision, totalQuestions, chunkIds[],
///   chunkIndex{questionId: chunkId}?, mappingChunkIds[]?, updatedAt}
/// - quizPrivate/{chunkId}：{schemaVersion, revision, questionCount, byteCount, payloadJson}
/// - quizPrivate/{mappingChunkId}：同上，payloadJson 是 QuizMapping 数组
/// payloadJson 是 QuizQuestion 数组的 JSON 字符串，按序列化字节拆片（≤700KB）。
/// 图片不进 Firestore，只存 URL。规则必须只允许本人账号读取，并与现有
/// beisong/tiyu 规则合并测试，不能覆盖现有规则。
/// 检查题库更新（可选操作）：本地已有完整题库时，失败 / 未登录 /
/// 云端无更新都不影响离线刷，结果只在刷题页头部 inline 提示。
func syncPrivateBank() async {
guard !isSyncing else { return}
if QuizBundledBankSeed.isActive {
// UI 测试种子：模拟一次检查更新失败，验 inline 通知且无弹窗
// （合成场景，不联网、不依赖登录态）。
setSyncFailure("检查题库更新失败，请检查网络后重试。")
return
}
guard auth.isSignedIn else {
syncNotice = QuizSyncNotice(
text: QuizSyncNoticeText.notSignedIn(hasCompleteBank: hasCompleteBank),
isError: true)
return
}
isSyncing = true
defer { isSyncing = false}
do {
let token = try await auth.validIdToken()
let meta = try await FirestoreClient.shared.getDocument(
collection: "quizPrivate", docId: "meta", idToken: token)
guard let schemaVersion = meta.fields["schemaVersion"]?.intValue,
let revision = meta.fields["revision"]?.intValue,
let totalQuestions = meta.fields["totalQuestions"]?.intValue,
let chunkValues = meta.fields["chunkIds"]?.arrayValue else {
setSyncFailure("云端题库清单格式不对，未替换当前题库。")
return
}
let chunkIds = chunkValues.compactMap(\.stringValue)
guard !chunkIds.isEmpty, chunkIds.count == chunkValues.count else {
setSyncFailure("云端题库清单里没有有效分片，未替换当前题库。")
return
}
// 可选：题目→分片索引（跳转按需下载用）与映射分片清单（autoFreq/跳转用）。
let chunkIndex = (meta.fields["chunkIndex"]?.mapValue ?? [:])
.compactMapValues(\.stringValue)
let mappingChunkIds = (meta.fields["mappingChunkIds"]?.arrayValue ?? [])
.compactMap(\.stringValue)

var allQuestions: [QuizQuestion] = []
for chunkId in chunkIds {
let chunk = try await FirestoreClient.shared.getDocument(
collection: "quizPrivate", docId: chunkId, idToken: token)
guard chunk.fields["schemaVersion"]?.intValue == schemaVersion,
chunk.fields["revision"]?.intValue == revision,
let payload = chunk.fields["payloadJson"]?.stringValue else {
setSyncFailure("云端题库分片 \(chunkId) 格式不对，未替换当前题库。")
return
}
let chunkErrors = QuizBankValidator.validateChunkPayload(payload)
guard chunkErrors.isEmpty else {
setSyncFailure(chunkErrors.joined(separator: "\n"))
return
}
let decoded = try decoder.decode([QuizQuestion].self, from: Data(payload.utf8))
if let expected = chunk.fields["questionCount"]?.intValue,
expected != decoded.count {
setSyncFailure("云端题库分片 \(chunkId) 题量对不上，未替换当前题库。")
return
}
allQuestions += decoded
}
guard allQuestions.count == totalQuestions else {
setSyncFailure("云端题库总题量对不上（清单 \(totalQuestions)，实际 \(allQuestions.count)），未替换当前题库。")
return
}
let errors = QuizBankValidator.validate(schemaVersion: schemaVersion, questions: allQuestions)
guard errors.isEmpty else {
setSyncFailure("云端题库校验未通过（\(errors.count) 处问题），未替换当前题库。")
return
}
var allMappings: [QuizMapping] = []
for mappingChunkId in mappingChunkIds {
let chunk = try await FirestoreClient.shared.getDocument(
collection: "quizPrivate", docId: mappingChunkId, idToken: token)
guard chunk.fields["schemaVersion"]?.intValue == schemaVersion,
chunk.fields["revision"]?.intValue == revision,
let payload = chunk.fields["payloadJson"]?.stringValue else {
setSyncFailure("云端题库映射分片 \(mappingChunkId) 格式不对，未替换当前题库。")
return
}
let chunkErrors = QuizBankValidator.validateChunkPayload(payload)
guard chunkErrors.isEmpty else {
setSyncFailure(chunkErrors.joined(separator: "\n"))
return
}
allMappings += try decoder.decode([QuizMapping].self, from: Data(payload.utf8))
}
let synced = QuizBankEnvelope(
schemaVersion: schemaVersion,
revision: revision,
sourceKind: "private",
sourceLabel: "私有题库",
savedAt: Date(),
questions: allQuestions,
mappings: allMappings,
chunkIndex: chunkIndex
)
if hasCompleteBank, revision == bank.revision,
allQuestions.count == bank.questions.count, bankOrigin == .bundled {
// 云端与内置同版同量：已是最新，不替换、不丢「已内置」口径。
syncNotice = QuizSyncNotice(
text: "已是最新：当前内置题库 revision \(bank.revision)，共 \(QuizCountFormatter.string(bank.questions.count)) 题，可继续离线刷。",
isError: false)
return
}
if hasCompleteBank,
!(revision > bank.revision
|| (revision == bank.revision && allQuestions.count >= bank.questions.count)) {
// 云端不比本机新：检查更新不做降级替换。
syncNotice = QuizSyncNotice(
text: "云端题库 revision \(revision) 未高于当前本地 revision \(bank.revision)，未替换。\(QuizSyncNoticeText.offlineHint)",
isError: false)
return
}
try saveActiveBank(synced)
bank = synced
bankOrigin = .local
bankDiagnostic = nil
invalidateBankCaches()
session = nil
saveSession()
syncNotice = QuizSyncNotice(
text: QuizSyncNoticeText.success(
questionCount: allQuestions.count, revision: revision),
isError: false)
AppLog.event(.quiz, "quiz_sync_succeeded revision=\(revision) questions=\(allQuestions.count)")
} catch let error as FirestoreError {
switch error {
case .notFound:
setSyncFailure("云端还没有可更新的题库。")
case .permissionDenied:
setSyncFailure("云端题库暂时读不到：请确认已用本人账号登录。")
default:
setSyncFailure(error.userMessage)
}
} catch let error as AuthError {
setSyncFailure(error.userMessage)
} catch {
setSyncFailure("检查题库更新失败，请检查网络后重试。")
}
}


// MARK: 跳转按需取题（缓存直达 / 未缓存下载所在分片）

/// 按 id 取题，返回顺序与 ids 一致。全部在本机缓存时直接返回；
/// 有未缓存题时经 quizPrivate 私有通道下载所在分片：
/// meta.chunkIndex 有索引只下命中的分片，没有索引按 chunkIds 顺序
/// 扫描、找到即停。下载到的题目合并进本机题库并落盘（离线优先，
/// 下次直达）；已有题目不覆盖，mappings 不动。任何失败都抛错给
/// 跳转页显式提示 + 重试，不静默失败。
func ensureQuestions(ids: [String]) async throws -> [QuizQuestion] {
let uniqueIds = Array(Set(ids))
var byId = Dictionary(uniqueKeysWithValues: bank.questions.map { ($0.id, $0) })
var missing = uniqueIds.filter { byId[$0] == nil }
if missing.isEmpty {
return ids.compactMap { byId[$0] }
}
// UI 测试下载种子：首次模拟分片下载失败、重试成功（合成题，不联网不落盘）。
if ProcessInfo.processInfo.arguments.contains(QuizJumpSeedArgs.download),
missing.contains(QuizJumpSeed.downloadedQuestion.id) {
isFetchingChunk = true
defer { isFetchingChunk = false }
seedDownloadAttempts += 1
if seedDownloadAttempts == 1 {
try? await Task.sleep(nanoseconds: 2_500_000_000)
throw QuizJumpFetchError.message("模拟分片下载失败（UI 测试种子），请重试。")
}
try? await Task.sleep(nanoseconds: 800_000_000)
mergeDownloaded([QuizJumpSeed.downloadedQuestion], revision: nil, chunkIndex: nil)
byId[QuizJumpSeed.downloadedQuestion.id] = QuizJumpSeed.downloadedQuestion
return ids.compactMap { byId[$0] }
}
guard auth.isSignedIn else {
throw QuizJumpFetchError.needsLogin
}
isFetchingChunk = true
defer { isFetchingChunk = false }
do {
let token = try await auth.validIdToken()
let meta = try await FirestoreClient.shared.getDocument(
collection: "quizPrivate", docId: "meta", idToken: token)
guard let schemaVersion = meta.fields["schemaVersion"]?.intValue,
let revision = meta.fields["revision"]?.intValue,
let chunkValues = meta.fields["chunkIds"]?.arrayValue else {
throw QuizJumpFetchError.message("私有题库清单格式不对，题目暂时下不了，请稍后重试。")
}
let chunkIds = chunkValues.compactMap(\.stringValue)
guard !chunkIds.isEmpty, chunkIds.count == chunkValues.count else {
throw QuizJumpFetchError.message("私有题库清单里没有有效分片，题目暂时下不了。")
}
let chunkIndex = (meta.fields["chunkIndex"]?.mapValue ?? [:])
.compactMapValues(\.stringValue)
// 有索引：只下缺题所在分片（按清单顺序）；无索引：顺序扫描找到即停。
let indexedChunkIds = chunkIds.filter { chunkId in
missing.contains { chunkIndex[$0] == chunkId }
}
let candidateChunkIds = indexedChunkIds.isEmpty && chunkIndex.isEmpty
? chunkIds : indexedChunkIds
for chunkId in candidateChunkIds where !missing.isEmpty {
let chunk = try await FirestoreClient.shared.getDocument(
collection: "quizPrivate", docId: chunkId, idToken: token)
guard chunk.fields["schemaVersion"]?.intValue == schemaVersion,
chunk.fields["revision"]?.intValue == revision,
let payload = chunk.fields["payloadJson"]?.stringValue else {
throw QuizJumpFetchError.message("私有题库分片 \(chunkId) 格式不对，题目暂时下不了，请稍后重试。")
}
let chunkErrors = QuizBankValidator.validateChunkPayload(payload)
guard chunkErrors.isEmpty else {
throw QuizJumpFetchError.message(chunkErrors.joined(separator: "\n"))
}
let decoded = try decoder.decode([QuizQuestion].self, from: Data(payload.utf8))
let fresh = decoded.filter { byId[$0.id] == nil }
if !fresh.isEmpty {
mergeDownloaded(fresh, revision: revision, chunkIndex: chunkIndex)
for question in fresh { byId[question.id] = question }
missing = uniqueIds.filter { byId[$0] == nil }
}
}
guard missing.isEmpty else {
throw QuizJumpFetchError.notFound(missing)
}
return ids.compactMap { byId[$0] }
} catch let error as QuizJumpFetchError {
throw error
} catch let error as FirestoreError {
switch error {
case .notFound:
throw QuizJumpFetchError.message("私有题库还没有灌入，未缓存的题目下不了；请先检查题库更新或导入题库后重试。")
case .permissionDenied:
throw QuizJumpFetchError.message("私有题库暂时读不到：请确认已用本人账号登录、quizPrivate 规则已合并为仅本人可读。")
default:
throw QuizJumpFetchError.message(error.userMessage)
}
} catch let error as AuthError {
throw QuizJumpFetchError.message(error.userMessage)
} catch {
throw QuizJumpFetchError.message("题目下载失败，请检查网络后重试。")
}
}

/// 把按需下载到的题目合并进本机题库：已有题不覆盖、mappings 不动；
/// 样例题库合并后转为私有题库口径。落盘失败不打断本次打开
/// （内存里已有，下次同步会补齐），种子模式不落盘。
private func mergeDownloaded(_ fresh: [QuizQuestion], revision: Int?,
chunkIndex: [String: String]?) {
var merged = bank
var seenIds = Set(merged.questions.map(\.id))
merged.questions += fresh.filter { seenIds.insert($0.id).inserted }
if merged.sourceKind == "sample" {
merged.sourceKind = "private"
merged.sourceLabel = "私有题库"
}
if let revision {
merged.revision = max(merged.revision, revision)
}
if let chunkIndex, !chunkIndex.isEmpty {
merged.chunkIndex = chunkIndex
}
merged.savedAt = Date()
bank = merged
if bankOrigin == .sample {
bankOrigin = .local
}
invalidateBankCaches()
if !QuizJumpSeedArgs.isActive {
try? saveActiveBank(merged)
}
}

private var seedDownloadAttempts = 0

// MARK: 落盘

private func ensureQuizDirectory() throws {
try fileManager.createDirectory(at: quizDirectory, withIntermediateDirectories: true)
}

private func saveActiveBank(_ envelope: QuizBankEnvelope) throws {
try ensureQuizDirectory()
let data = try encoder.encode(envelope)
try data.write(to: activeBankURL, options:.atomic)
}

private func saveRecords() {
do {
try ensureQuizDirectory()
let data = try encoder.encode(records)
try data.write(to: recordsURL, options:.atomic)
} catch {
// 进度落盘失败不打断答题；内存记录仍在。
}
}

private func saveFavorites() {
do {
try QuizFavoritesFile.save(ids: favoriteIds, to: favoritesURL)
} catch {
// 收藏落盘失败不打断答题；内存集合仍在。
}
}

private func saveSession() {
do {
try ensureQuizDirectory()
if let session {
let data = try encoder.encode(session)
try data.write(to: sessionURL, options:.atomic)
} else if fileManager.fileExists(atPath: sessionURL.path) {
try fileManager.removeItem(at: sessionURL)
}
} catch {
// 会话落盘失败不打断答题。
}
}

private func saveMockRecords() {
do {
try ensureQuizDirectory()
let data = try encoder.encode(mockRecords)
try data.write(to: mockRecordsURL, options:.atomic)
} catch {
// 模考记录落盘失败不打断答题；内存记录仍在。
}
}

private func saveActiveMock() {
do {
try ensureQuizDirectory()
if let activeMockSession {
let data = try encoder.encode(activeMockSession)
try data.write(to: activeMockURL, options:.atomic)
} else if fileManager.fileExists(atPath: activeMockURL.path) {
try fileManager.removeItem(at: activeMockURL)
}
} catch {
// 进行中模考落盘失败不打断答题。
}
}

private func saveAnswerEvents() {
do {
try ensureQuizDirectory()
let data = try encoder.encode(answerEvents)
try data.write(to: answerEventsURL, options:.atomic)
} catch {
// 事件日志落盘失败不打断答题。
}
}

private func saveSequenceProgress() {
do {
try ensureQuizDirectory()
let data = try encoder.encode(sequenceProgress)
try data.write(to: sequenceProgressURL, options:.atomic)
} catch {
// 顺序进度落盘失败不打断答题。
}
}
}

// MARK: - 自写样例（只为联调 UI / 判分 / 错题 / 私有通道，不是正式题库）

enum QuizSampleBank {
static var envelope: QuizBankEnvelope {
QuizBankEnvelope(
schemaVersion: 1,
revision: 1,
sourceKind: "sample",
sourceLabel: "自写样例题",
savedAt: Date(timeIntervalSince1970: 0),
questions: questions
)
}

static let questions: [QuizQuestion] = [
QuizQuestion(
id: "sample-beisong-001", subject: .beisong, partId: "edu",
chapterId: "ch-edu-1", chapterTitle: "第1章 教育与教育学", order: 1,
source: "样例题（自写）", type: .single,
stem: "下列哪一项最能体现教育的目的性？",
options: [
QuizOption(key: "A", text: "有计划地促进受教育者身心发展"),
QuizOption(key: "B", text: "偶然受到外界刺激"),
QuizOption(key: "C", text: "无意识地模仿他人"),
QuizOption(key: "D", text: "自然生长成熟"),
],
answer: ["A"],
explanation: "教育是有目的、有计划地培养人的活动；偶然影响和自然成熟不属于严格意义上的教育。",
knowledgeTags: ["教育的本质"], qualityFlags: ["sample"]
),
QuizQuestion(
id: "sample-beisong-002", subject: .beisong, partId: "edu",
chapterId: "ch-edu-1", chapterTitle: "第1章 教育与教育学", order: 2,
source: "样例题（自写）", type: .multiple,
stem: "下列属于教育基本要素的有（　）。",
options: [
QuizOption(key: "A", text: "教育者"),
QuizOption(key: "B", text: "受教育者"),
QuizOption(key: "C", text: "教育影响"),
QuizOption(key: "D", text: "自然环境"),
],
answer: ["A", "B", "C"],
explanation: "教育的基本要素通常包括教育者、受教育者和教育影响。",
knowledgeTags: ["教育要素"], qualityFlags: ["sample"]
),
QuizQuestion(
id: "sample-beisong-003", subject: .beisong, partId: "psy",
chapterId: "ch-psy-2", chapterTitle: "第2章 认知过程（一）：感觉、知觉、注意", order: 1,
source: "样例题（自写）", type: .judgement,
stem: "注意的分配是指在同一时间内把注意指向不同对象。",
options: [
QuizOption(key: "A", text: "正确"),
QuizOption(key: "B", text: "错误"),
],
answer: ["A"],
explanation: "注意分配强调同一时间内注意指向两种或两种以上对象或活动。",
knowledgeTags: ["注意"], qualityFlags: ["sample"]
),
QuizQuestion(
id: "sample-beisong-004", subject: .beisong, partId: "edpsy",
chapterId: "ch-edpsy-1", order: 1,
source: "样例题（自写）", type: .single,
stem: "学生通过观察榜样行为而学习，属于哪类学习？",
options: [
QuizOption(key: "A", text: "观察学习"),
QuizOption(key: "B", text: "机械识记"),
QuizOption(key: "C", text: "无意注意"),
QuizOption(key: "D", text: "遗忘"),
],
answer: ["A"],
explanation: "观察榜样并习得行为，是班杜拉所说的观察学习。",
knowledgeTags: ["观察学习"], qualityFlags: ["sample"]
),
QuizQuestion(
id: "sample-tiyu-001", subject: .tiyu, partId: nil,
chapterId: "运动解剖学", chapterTitle: "运动解剖学",
subchapterId: "人体基本结构", subchapterTitle: "人体基本结构", order: 1,
source: "样例题（自写）", type: .single,
stem: "人体运动系统的组成不包括下列哪一项？",
options: [
QuizOption(key: "A", text: "骨"),
QuizOption(key: "B", text: "骨连结"),
QuizOption(key: "C", text: "骨骼肌"),
QuizOption(key: "D", text: "神经"),
],
answer: ["D"],
explanation: "运动系统由骨、骨连结和骨骼肌组成；神经系统负责调节。",
knowledgeTags: ["运动系统"], qualityFlags: ["sample"]
),
QuizQuestion(
id: "sample-tiyu-002", subject: .tiyu, partId: nil,
chapterId: "运动生理学", chapterTitle: "运动生理学",
subchapterId: "血液与心血管", subchapterTitle: "血液与心血管", order: 1,
source: "样例题（自写）", type: .multiple,
stem: "下列哪些属于心血管系统的主要功能？",
options: [
QuizOption(key: "A", text: "运输氧和营养物质"),
QuizOption(key: "B", text: "运走代谢产物"),
QuizOption(key: "C", text: "参与体温调节"),
QuizOption(key: "D", text: "直接产生骨骼肌收缩的肌丝滑行"),
],
answer: ["A", "B", "C"],
explanation: "心血管系统主要承担运输和调节功能；肌丝滑行发生在肌纤维内部。",
knowledgeTags: ["心血管系统"], qualityFlags: ["sample"]
),
QuizQuestion(
id: "sample-tiyu-003", subject: .tiyu, partId: nil,
chapterId: "篮球运动", chapterTitle: "篮球运动",
subchapterId: "移动与传接球技术", subchapterTitle: "移动与传接球技术", order: 1,
source: "样例题（自写）", type: .judgement,
stem: "篮球传球时，传球手应尽量使球的飞行路线与接球人的移动方向相配合。",
options: [
QuizOption(key: "A", text: "正确"),
QuizOption(key: "B", text: "错误"),
],
answer: ["A"],
explanation: "传球要考虑接球人的位置和移动方向，提前量有助于连续进攻。",
knowledgeTags: ["篮球传球"], qualityFlags: ["sample"]
),
QuizQuestion(
id: "sample-tiyu-004", subject: .tiyu, partId: nil,
chapterId: "田径运动", chapterTitle: "田径运动",
subchapterId: "短跑与起跑", subchapterTitle: "短跑与起跑", order: 1,
source: "样例题（自写）", type: .single,
stem: "短跑起跑后加速阶段的主要任务是（　）。",
options: [
QuizOption(key: "A", text: "逐步提高步频和步长并过渡到途中跑"),
QuizOption(key: "B", text: "立即保持身体完全直立"),
QuizOption(key: "C", text: "主动降低速度保存体力"),
QuizOption(key: "D", text: "停止摆臂"),
],
answer: ["A"],
explanation: "起跑后加速阶段要连续加速，身体姿势逐渐抬起并过渡到途中跑。",
knowledgeTags: ["短跑"], qualityFlags: ["sample"]
),
]
}

// MARK: - 跳转 UI 测试种子（合成自写题，只在种子启动参数下用）
//
// cached：q1/q2/q3 主考点 + q4 关联考点 + q5 uncertain（不挂跳转），
// q1/q2 另对第 2 卡为关联考点（一题多处标记）；映射见
// AutoFreqStore.seedMappings；download：本机只有 q1/q2，
// q3 未缓存，首次下载模拟失败、重试由 ensureQuestions 补入。

enum QuizJumpSeed {
static func envelope(questions: [QuizQuestion]) -> QuizBankEnvelope {
QuizBankEnvelope(
schemaVersion: 1,
revision: 1,
sourceKind: "sample",
sourceLabel: "跳转种子题（自写）",
savedAt: Date(timeIntervalSince1970: 0),
questions: questions
)
}

private static func question(id: String, order: Int, stem: String) -> QuizQuestion {
QuizQuestion(
id: id, subject: .beisong, partId: "edu",
chapterId: "ch-edu-1", chapterTitle: "第1章 教育与教育学", order: order,
source: "跳转种子题（自写）", type: .single,
stem: stem,
options: [
QuizOption(key: "A", text: "种子选项甲"),
QuizOption(key: "B", text: "种子选项乙"),
QuizOption(key: "C", text: "种子选项丙"),
QuizOption(key: "D", text: "种子选项丁"),
],
answer: ["A"],
explanation: "种子题解析：正确答案是 A。",
qualityFlags: ["sample"]
)
}

static let cachedQuestions: [QuizQuestion] = [
question(id: "uitest-jump-q1", order: 1, stem: "跳转种子题一：下列哪一项正确？"),
question(id: "uitest-jump-q2", order: 2, stem: "跳转种子题二：下列哪一项正确？"),
question(id: "uitest-jump-q3", order: 3, stem: "跳转种子题三：下列哪一项正确？"),
question(id: "uitest-jump-q4", order: 4, stem: "跳转种子题四（关联考点）：下列哪一项正确？"),
question(id: "uitest-jump-q5", order: 5, stem: "跳转种子题五（不确定映射）：下列哪一项正确？"),
]

static let downloadQuestions: [QuizQuestion] = Array(cachedQuestions.prefix(2))

static let downloadedQuestion: QuizQuestion =
question(id: "uitest-jump-q3", order: 3, stem: "跳转种子题三（分片下载）：下列哪一项正确？")
}

/// 跳转取题失败：跳转页据此显式报错并给重试，绝不静默失败。
enum QuizJumpFetchError: Error {
case needsLogin
case notFound([String])
case message(String)

var userMessage: String {
switch self {
case .needsLogin:
return "这道题不在本机缓存里，需要登录后下载所在分片。登录后点重试。"
case .notFound:
return "私有题库分片里没有这道题，题库可能已更新；请先检查题库更新或重新导入带 mappings 的题库后重试。"
case .message(let text):
return text
}
}
}
