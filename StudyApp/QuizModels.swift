import Foundation

// MARK: - 刷题题库 schema（v2.8.0）
//
// 商业题库不进公开仓库 / 公开 content.json / 公开网页 / 公开包。
// App 只带少量自写样例联调；正式题库走登录后的 Firestore 私有集合
// quizPrivate，或由用户从“文件”导入 JSON。导入与私有同步共用同一校验器。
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

struct QuizBankEnvelope: Codable {
var schemaVersion: Int
var revision: Int
var sourceKind: String
var sourceLabel: String
var savedAt: Date
var questions: [QuizQuestion]
}

struct QuizImportEnvelope: Decodable {
let schemaVersion: Int?
let revision: Int?
let questions: [QuizQuestion]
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
@Published private(set) var session: QuizSessionState?
@Published private(set) var isSyncing = false
@Published var message: String?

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
private var sessionURL: URL { quizDirectory.appendingPathComponent("session.json")}

private init() {
bank = QuizSampleBank.envelope
let resetForUITest = ProcessInfo.processInfo.arguments.contains("-uitest-quiz-reset")
if resetForUITest {
records = [:]
session = nil
saveRecords()
saveSession()
return
}
if let data = try? Data(contentsOf: activeBankURL),
let loaded = try? decoder.decode(QuizBankEnvelope.self, from: data),
QuizBankValidator.validate(schemaVersion: loaded.schemaVersion, questions: loaded.questions).isEmpty {
bank = loaded
}
// 私人包内置题库：quiz-bank.json 只在给用户本人的包里注入，不进公开仓库；
// 有它时装上就能离线刷，不依赖账号登录与网络。同步/导入的题库优先于内置。
if bank.sourceKind == "sample",
let url = Bundle.main.url(forResource: "quiz-bank", withExtension: "json"),
let data = try? Data(contentsOf: url),
let loaded = try? decoder.decode(QuizBankEnvelope.self, from: data),
QuizBankValidator.validate(schemaVersion: loaded.schemaVersion, questions: loaded.questions).isEmpty {
bank = loaded
}
if let data = try? Data(contentsOf: recordsURL),
let loaded = try? decoder.decode([String: QuizAttemptRecord].self, from: data) {
records = loaded
}
if let data = try? Data(contentsOf: sessionURL),
let loaded = try? decoder.decode(QuizSessionState.self, from: data) {
session = loaded
}
}

var questions: [QuizQuestion] {
bank.questions.sorted {
if $0.subject != $1.subject { return $0.subject.rawValue < $1.subject.rawValue}
if $0.chapterId != $1.chapterId { return $0.chapterId < $1.chapterId}
if ($0.subchapterId ?? "") != ($1.subchapterId ?? "") {
return ($0.subchapterId ?? "") < ($1.subchapterId ?? "")
}
if $0.order != $1.order { return $0.order < $1.order}
return $0.id < $1.id
}
}

func question(id: String) -> QuizQuestion? {
bank.questions.first { $0.id == id}
}

func questions(in category: QuizCategory, filter: QuizFilter) -> [QuizQuestion] {
questions.filter { q in
guard category.contains(q) else { return false}
switch filter {
case .all:
return true
case .wrong:
guard let record = records[q.id] else { return false}
return record.wrongCount > 0 && !record.mastered
case .unanswered:
return (records[q.id]?.attempts ?? 0) == 0
}
}
}

func stats(for questions: [QuizQuestion]) -> QuizStats {
var attempted = 0
var firstCorrect = 0
var currentCorrect = 0
var wrong = 0
var mastered = 0
for q in questions {
guard let record = records[q.id], record.attempts > 0 else { continue}
attempted += 1
if record.firstCorrect == true { firstCorrect += 1}
if record.lastCorrect == true { currentCorrect += 1}
if record.wrongCount > 0 && !record.mastered { wrong += 1}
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
var record = records[question.id] ?? QuizAttemptRecord()
let now = Date()
if record.attempts == 0 {
record.firstSelected = selected
record.firstCorrect = correct
record.firstAnsweredAt = now
record.mastered = correct
}
record.lastSelected = selected
record.lastCorrect = correct
record.attempts += 1
record.lastAnsweredAt = now
if correct {
if record.wrongCount == 0 {
record.correctStreak += 1
record.mastered = true
} else if shuffledRetry {
record.correctStreak += 1
if record.correctStreak >= 2 {
record.mastered = true
}
} else {
// 普通练习里紧接着重做对，不直接移出错题；要到错题重练里
// 选项重排后连对 2 次，避免只记住选项位置。
record.correctStreak = 0
}
} else {
record.wrongCount += 1
record.correctStreak = 0
record.mastered = false
}
records[question.id] = record
saveRecords()
}

// MARK: 导入

func importBank(data: Data) {
do {
let questions: [QuizQuestion]
let schemaVersion: Int
let revision: Int
if let envelope = try? decoder.decode(QuizImportEnvelope.self, from: data) {
questions = envelope.questions
schemaVersion = envelope.schemaVersion ?? QuizBankValidator.supportedSchemaVersion
revision = envelope.revision ?? 1
} else {
questions = try decoder.decode([QuizQuestion].self, from: data)
schemaVersion = QuizBankValidator.supportedSchemaVersion
revision = 1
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
questions: questions
)
try saveActiveBank(imported)
bank = imported
session = nil
saveSession()
message = "导入成功：共 \(questions.count) 题。"
} catch {
message = "导入失败：文件不是有效的题库 JSON，或字段不符合刷题 schema。"
}
}

func clearCustomBank() {
try? fileManager.removeItem(at: activeBankURL)
bank = QuizSampleBank.envelope
session = nil
saveSession()
message = "已切回自写样例题。"
}

// MARK: Firestore 私有同步

/// 私有集合结构：
/// - quizPrivate/meta：{schemaVersion, revision, totalQuestions, chunkIds[], updatedAt}
/// - quizPrivate/{chunkId}：{schemaVersion, revision, questionCount, byteCount, payloadJson}
/// payloadJson 是 QuizQuestion 数组的 JSON 字符串，按序列化字节拆片（≤700KB）。
/// 图片不进 Firestore，只存 URL。规则必须只允许本人账号读取，并与现有
/// beisong/tiyu 规则合并测试，不能覆盖现有规则。
func syncPrivateBank() async {
guard !isSyncing else { return}
guard auth.isSignedIn else {
message = "请先登录，再同步私有题库。"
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
message = "私有题库清单格式不对，暂未同步。"
return
}
let chunkIds = chunkValues.compactMap(\.stringValue)
guard !chunkIds.isEmpty, chunkIds.count == chunkValues.count else {
message = "私有题库清单里没有有效分片。"
return
}

var allQuestions: [QuizQuestion] = []
for chunkId in chunkIds {
let chunk = try await FirestoreClient.shared.getDocument(
collection: "quizPrivate", docId: chunkId, idToken: token)
guard chunk.fields["schemaVersion"]?.intValue == schemaVersion,
chunk.fields["revision"]?.intValue == revision,
let payload = chunk.fields["payloadJson"]?.stringValue else {
message = "私有题库分片 \(chunkId) 格式不对，暂未同步。"
return
}
let chunkErrors = QuizBankValidator.validateChunkPayload(payload)
guard chunkErrors.isEmpty else {
message = chunkErrors.joined(separator: "\n")
return
}
let decoded = try decoder.decode([QuizQuestion].self, from: Data(payload.utf8))
if let expected = chunk.fields["questionCount"]?.intValue,
expected != decoded.count {
message = "私有题库分片 \(chunkId) 题量对不上，暂未同步。"
return
}
allQuestions += decoded
}
guard allQuestions.count == totalQuestions else {
message = "私有题库总题量对不上（清单 \(totalQuestions)，实际 \(allQuestions.count)），暂未同步。"
return
}
let errors = QuizBankValidator.validate(schemaVersion: schemaVersion, questions: allQuestions)
guard errors.isEmpty else {
message = "私有题库校验未通过：\n" + errors.prefix(8).joined(separator: "\n")
return
}
let synced = QuizBankEnvelope(
schemaVersion: schemaVersion,
revision: revision,
sourceKind: "private",
sourceLabel: "私有题库",
savedAt: Date(),
questions: allQuestions
)
try saveActiveBank(synced)
bank = synced
session = nil
saveSession()
message = "私有题库同步成功：共 \(allQuestions.count) 题（revision \(revision)）。"
} catch let error as FirestoreError {
switch error {
case .notFound:
message = "私有题库还没有灌入，当前继续使用本机题库。"
case .permissionDenied:
message = "私有题库暂时读不到：请确认 quizPrivate 规则已合并为仅本人账号可读。"
default:
message = error.userMessage
}
} catch let error as AuthError {
message = error.userMessage
} catch {
message = "私有题库同步失败，请检查网络后重试。"
}
}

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
