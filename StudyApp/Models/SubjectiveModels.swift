import Combine
import Foundation

// MARK: - 主观题（v2.13.8）：填空 / 名词 / 简答 / 论述，单独入口、与客观题不混排
//
// 数据口径（与客观题 quiz-bank.json 同一套私人包注入方式）：
// - 私人包把 subjective-bank.json 注入 App Bundle 根目录
// （Payload/Study.app/subjective-bank.json），装上即离线可背，不走网络同步；
// - 公开包不带该文件（CI 包检断言防泄漏），入口显示空状态，不崩、不编造样例；
// - 自评标记（已背/模糊/未背）与收藏按题目 id 存 Documents/quiz/
// subjective-progress.json，与题库文件分离，覆盖安装升级不丢；
// - chapterId 为 null 的题按 sourceChapter 分组进「未分类」区，不乱挂章节。

/// 主观题题型。rawValue 与 subjective-bank.json 的 type 字段一致。
enum SubjectiveType: String, Codable, CaseIterable {
case fill
case term
case short
case essay

var title: String {
switch self {
case .fill: return "填空"
case .term: return "名词解释"
case .short: return "简答"
case .essay: return "论述"
}
}

/// 筛选 chips 上的短名（名词解释 → 名词）。
var shortTitle: String {
switch self {
case .term: return "名词"
default: return title
}
}

init?(normalizing raw: String) {
switch raw.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() {
case "fill", "填空", "填空题":
self = .fill
case "term", "名词", "名词解释":
self = .term
case "short", "简答", "简答题":
self = .short
case "essay", "论述", "论述题":
self = .essay
default:
return nil
}
}
}

/// 自评三档。未标记过的题按「未背」口径统计（status(for:) 默认值），
/// 落盘只存用户显式标过的档位。
enum SubjectiveStatus: String, Codable, CaseIterable {
case memorized
case fuzzy
case unmemorized

var title: String {
switch self {
case .memorized: return "已背"
case .fuzzy: return "模糊"
case .unmemorized: return "未背"
}
}
}

/// 来源定位（书内章节 + 题号），详情页来源标注用。
struct SubjectiveSourceRef: Decodable, Hashable {
let book: String?
let chapter: String?
let no: Int?
}

struct SubjectiveQuestion: Decodable, Identifiable, Hashable {
let id: String
let subject: String
let kind: String
let type: SubjectiveType
/// 映射到的体育章节（学科名，如「学校体育学」）；null 表示未映射，
/// 按 sourceChapter 进未分类区。
let chapterId: String?
/// 书内章节原文（未分类分组与来源标注用）。
let sourceChapter: String?
let part: String?
/// 题干；填空题空缺处为「」。
let stem: String
/// 参考答案全文。填空题多空时按段（分号/换行）与空缺一一对应。
let answerText: String
let blankCount: Int?
let stars: Int?
let sourceBook: String?
let sourceRef: SubjectiveSourceRef?
let qualityFlags: [String]

private enum CodingKeys: String, CodingKey {
case id, subject, kind, type, chapterId, sourceChapter, part
case stem, answerText, blankCount, stars, sourceBook, sourceRef, qualityFlags
}

init(id: String, subject: String = "tiyu", kind: String = "subjective",
type: SubjectiveType, chapterId: String?, sourceChapter: String?,
part: String? = nil, stem: String, answerText: String,
blankCount: Int? = nil, stars: Int? = nil, sourceBook: String?,
sourceRef: SubjectiveSourceRef? = nil, qualityFlags: [String] = []) {
self.id = id
self.subject = subject
self.kind = kind
self.type = type
self.chapterId = chapterId
self.sourceChapter = sourceChapter
self.part = part
self.stem = stem
self.answerText = answerText
self.blankCount = blankCount
self.stars = stars
self.sourceBook = sourceBook
self.sourceRef = sourceRef
self.qualityFlags = qualityFlags
}

/// 容错解码：可选字段缺失不整库失败；type 认不出时按简答兜底，
/// 题干/答案缺失给空串（上层按空题过滤展示，不编造内容）。
init(from decoder: Decoder) throws {
let c = try decoder.container(keyedBy: CodingKeys.self)
id = try c.decode(String.self, forKey:.id)
subject = try c.decodeIfPresent(String.self, forKey:.subject) ?? "tiyu"
kind = try c.decodeIfPresent(String.self, forKey:.kind) ?? "subjective"
let rawType = try c.decodeIfPresent(String.self, forKey:.type) ?? ""
type = SubjectiveType(normalizing: rawType) ?? .short
chapterId = try c.decodeIfPresent(String.self, forKey:.chapterId)
sourceChapter = try c.decodeIfPresent(String.self, forKey:.sourceChapter)
part = try c.decodeIfPresent(String.self, forKey:.part)
stem = try c.decodeIfPresent(String.self, forKey:.stem) ?? ""
answerText = try c.decodeIfPresent(String.self, forKey:.answerText) ?? ""
blankCount = try c.decodeIfPresent(Int.self, forKey:.blankCount)
stars = try c.decodeIfPresent(Int.self, forKey:.stars)
sourceBook = try c.decodeIfPresent(String.self, forKey:.sourceBook)
sourceRef = try c.decodeIfPresent(SubjectiveSourceRef.self, forKey:.sourceRef)
qualityFlags = try c.decodeIfPresent([String].self, forKey:.qualityFlags) ?? []
}

/// 是否已映射到体育章节（chapterId 非空）。
var isClassified: Bool {
guard let chapterId else { return false}
return !chapterId.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
}

/// 分组键：已分类用 chapterId，未分类用书内章节（缺失时统一「未分类」）。
var groupKey: String {
if isClassified, let chapterId { return chapterId}
if let sourceChapter,
!sourceChapter.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
return sourceChapter
}
return "未分类"
}

/// 列表行题干首行（去首尾空白，取第一行）。
var stemFirstLine: String {
let trimmed = stem.trimmingCharacters(in:.whitespacesAndNewlines)
return trimmed.components(separatedBy:.newlines).first ?? trimmed
}

/// 来源标注：书名 + 书内章节 + 题号，缺哪项省哪项。
var sourceLabel: String {
var parts: [String] = []
if let sourceBook,!sourceBook.isEmpty { parts.append(sourceBook)}
let chapter = sourceRef?.chapter ?? sourceChapter
if let chapter,!chapter.isEmpty { parts.append(chapter)}
if let no = sourceRef?.no { parts.append("第 \(no) 题")}
return parts.joined(separator: " · ")
}

/// 填空答案按段拆分（分号/顿号分隔或换行），与题干空缺一一对应展示；
/// 拆不出多段时整段返回。非填空题返回整段。
var answerSegments: [String] {
let text = answerText.trimmingCharacters(in:.whitespacesAndNewlines)
guard type == .fill,!text.isEmpty else {
return text.isEmpty ? []: [text]
}
let separators = CharacterSet(charactersIn: "；;、\n")
let parts = text.components(separatedBy: separators)
.map { $0.trimmingCharacters(in:.whitespacesAndNewlines)}
.filter {!$0.isEmpty}
return parts.isEmpty ? [text]: parts
}
}

// MARK: - 分组与筛选（纯逻辑，可单测）

/// 章节分组：已分类章节一组，未分类（按书内章节）一组。
struct SubjectiveGroup: Identifiable, Hashable {
let id: String
let title: String
let isUnclassified: Bool
let questions: [SubjectiveQuestion]
}

/// 题目列表状态筛选：全部 / 只看未背·模糊 / 已背 / 收藏。
enum SubjectiveStatusFilter: String, CaseIterable {
case all
case pending
case memorized
case favorites

var title: String {
switch self {
case .all: return "全部"
case .pending: return "未背·模糊"
case .memorized: return "已背"
case .favorites: return "收藏"
}
}
}

enum SubjectiveGrouping {
/// 分组：已分类章节按 preferredOrder（体育学科顺序）排，未列出的
/// 按首次出现顺序跟在后面；未分类组按书内章节首次出现顺序排，
/// 整体放在已分类之后。组内保持题库原序。
static func groups(questions: [SubjectiveQuestion],
preferredOrder: [String] = []) -> [SubjectiveGroup] {
var classified: [String: [SubjectiveQuestion]] = [:]
var classifiedOrder: [String] = []
var unclassified: [String: [SubjectiveQuestion]] = [:]
var unclassifiedOrder: [String] = []
for question in questions {
if question.isClassified {
if classified[question.groupKey] == nil {
classifiedOrder.append(question.groupKey)
}
classified[question.groupKey, default: []].append(question)
} else {
if unclassified[question.groupKey] == nil {
unclassifiedOrder.append(question.groupKey)
}
unclassified[question.groupKey, default: []].append(question)
}
}
var preferredIndex: [String: Int] = [:]
for (offset, name) in preferredOrder.enumerated()
where preferredIndex[name] == nil {
preferredIndex[name] = offset
}
let sortedClassified = classifiedOrder.sorted { lhs, rhs in
let li = preferredIndex[lhs] ?? Int.max
let ri = preferredIndex[rhs] ?? Int.max
if li != ri { return li < ri}
return (classifiedOrder.firstIndex(of: lhs) ?? 0)
< (classifiedOrder.firstIndex(of: rhs) ?? 0)
}
var result = sortedClassified.map { key in
SubjectiveGroup(id: "chapter-\(key)", title: key,
isUnclassified: false, questions: classified[key] ?? [])
}
result += unclassifiedOrder.map { key in
SubjectiveGroup(id: "unclassified-\(key)", title: key,
isUnclassified: true, questions: unclassified[key] ?? [])
}
return result
}

/// 筛选：题型（nil=全部）× 状态 × 题干关键词，三个条件同时满足。
static func filter(questions: [SubjectiveQuestion],
type: SubjectiveType?,
statusFilter: SubjectiveStatusFilter,
keyword: String,
status: (String) -> SubjectiveStatus,
isFavorite: (String) -> Bool) -> [SubjectiveQuestion] {
let trimmedKeyword = keyword.trimmingCharacters(in:.whitespacesAndNewlines)
return questions.filter { question in
if let type, question.type != type { return false}
switch statusFilter {
case .all:
break
case .pending:
if status(question.id) == .memorized { return false}
case .memorized:
if status(question.id) != .memorized { return false}
case .favorites:
if !isFavorite(question.id) { return false}
}
if !trimmedKeyword.isEmpty,
!question.stem.localizedCaseInsensitiveContains(trimmedKeyword) {
return false
}
return true
}
}
}

// MARK: - 数据加载（私人包 Bundle 注入，公开包空集）

enum SubjectiveBankLoader {
/// 私人包注入路径：规范位置 App Bundle 根目录 subjective-bank.json，
/// 兼容 Resources/ 子目录，最后枚举包内兜底（与 quiz-bank.json 同规）。
static func bundledBankURL(bundle: Bundle = .main) -> URL? {
if let url = bundle.url(forResource: "subjective-bank", withExtension: "json") {
return url
}
if let url = bundle.url(forResource: "subjective-bank", withExtension: "json",
subdirectory: "Resources") {
return url
}
guard let enumerator = FileManager.default.enumerator(
at: bundle.bundleURL, includingPropertiesForKeys: nil) else {
return nil
}
var candidates: [URL] = []
for case let file as URL in enumerator
where file.lastPathComponent == "subjective-bank.json" {
candidates.append(file)
}
return candidates.sorted { $0.path.count < $1.path.count}.first
}

/// 解码题库文件：接受裸题目数组，或 envelope
/// （questions / items / subjective 任一键装题目数组）。
/// 解码失败返回 nil（上层按空集处理并记日志，不崩）。
static func decode(data: Data) -> [SubjectiveQuestion]? {
let decoder = JSONDecoder()
if let questions = try? decoder.decode([SubjectiveQuestion].self, from: data) {
return questions
}
struct Envelope: Decodable {
let questions: [SubjectiveQuestion]?
let items: [SubjectiveQuestion]?
let subjective: [SubjectiveQuestion]?
}
if let envelope = try? decoder.decode(Envelope.self, from: data) {
return envelope.questions ?? envelope.items ?? envelope.subjective
}
return nil
}

/// 读包内题库：无文件（公开包）返回空集；文件在但解码失败返回 nil
/// 以便上层区分「没注入」与「注入损坏」记日志。
static func loadBundled(bundle: Bundle = .main) -> [SubjectiveQuestion]? {
guard let url = bundledBankURL(bundle: bundle) else { return []}
guard let data = try? Data(contentsOf: url) else { return nil}
return decode(data: data)
}
}

// MARK: - 自评/收藏持久化（与题库文件分离，纯编解码可单测）

struct SubjectiveProgress: Codable, Equatable {
/// id → 自评档位 rawValue（只存显式标过的）。
var statuses: [String: String] = [:]
/// 收藏 id（落盘排序，字节确定）。
var favorites: [String] = []
}

enum SubjectiveProgressFile {
private static var encoder: JSONEncoder {
let e = JSONEncoder()
e.outputFormatting = [.sortedKeys]
return e
}

static func encode(_ progress: SubjectiveProgress) throws -> Data {
var copy = progress
copy.favorites = copy.favorites.sorted()
return try encoder.encode(copy)
}

static func decode(_ data: Data) -> SubjectiveProgress? {
try? JSONDecoder().decode(SubjectiveProgress.self, from: data)
}

static func save(_ progress: SubjectiveProgress, to url: URL) throws {
try FileManager.default.createDirectory(
at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
try encode(progress).write(to: url, options:.atomic)
}

static func load(from url: URL) -> SubjectiveProgress? {
guard let data = try? Data(contentsOf: url) else { return nil}
return decode(data)
}
}

// MARK: - Store（单例，题目懒加载、自评即时落盘）

final class SubjectiveStore: ObservableObject {
static let shared = SubjectiveStore()

@Published private(set) var questions: [SubjectiveQuestion] = []
@Published private(set) var isLoaded = false
@Published private(set) var statuses: [String: SubjectiveStatus] = [:]
@Published private(set) var favoriteIds: Set<String> = []

private var progressURL: URL {
let docs = FileManager.default.urls(for:.documentDirectory,
in:.userDomainMask)[0]
return docs.appendingPathComponent("quiz", isDirectory: true)
.appendingPathComponent("subjective-progress.json")
}

private init() {
// UI 测试种子：-uitest-subjective-reset 只在种子模式下清自评，
// 保证用例起点确定；正式包不带这两个参数，永不触发。
if SubjectiveSeed.isActive,
ProcessInfo.processInfo.arguments.contains("-uitest-subjective-reset") {
statuses = [:]
favoriteIds = []
saveProgress()
return
}
if let progress = SubjectiveProgressFile.load(from: progressURL) {
statuses = progress.statuses.compactMapValues {
SubjectiveStatus(rawValue: $0)
}
favoriteIds = Set(progress.favorites)
}
}

/// 首次进刷题页时加载包内题库（只读一次；公开包无文件即空集）。
func ensureLoaded() {
guard !isLoaded else { return}
isLoaded = true
if SubjectiveSeed.isActive {
questions = SubjectiveSeed.questions
return
}
if let loaded = SubjectiveBankLoader.loadBundled() {
// 题干为空的残缺条目不展示（数据侧隔离口径，App 不编造）。
questions = loaded.filter {
!$0.stem.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
}
} else {
questions = []
AppLog.error(.quiz, "subjective_bank_decode_failed")
}
AppLog.event(.quiz, "subjective_bank_loaded count=\(questions.count)")
}

var memorizedCount: Int {
questions.filter { status(for: $0.id) == .memorized}.count
}

func status(for id: String) -> SubjectiveStatus {
statuses[id] ?? .unmemorized
}

func setStatus(_ status: SubjectiveStatus, for id: String) {
statuses[id] = status
saveProgress()
}

func isFavorite(_ id: String) -> Bool {
favoriteIds.contains(id)
}

func toggleFavorite(_ id: String) {
if favoriteIds.contains(id) {
favoriteIds.remove(id)
} else {
favoriteIds.insert(id)
}
saveProgress()
}

func memorizedCount(in group: SubjectiveGroup) -> Int {
group.questions.filter { status(for: $0.id) == .memorized}.count
}

private func saveProgress() {
let progress = SubjectiveProgress(
statuses: statuses.mapValues { $0.rawValue},
favorites: Array(favoriteIds))
try? SubjectiveProgressFile.save(progress, to: progressURL)
}
}

// MARK: - UI 测试种子（自写样例题，不提交真实主观题数据）
//
// -uitest-subjective-seed：内存注入 8 道自写主观题（四种题型、
// 已分类两章 + 未分类一组），走同一套分组/筛选/详情路径；
// 公开包与正式包都不带此参数，真实数据只走私人包注入文件。

enum SubjectiveSeed {
static let launchArgument = "-uitest-subjective-seed"

static var isActive: Bool {
ProcessInfo.processInfo.arguments.contains(launchArgument)
}

static let questions: [SubjectiveQuestion] = [
SubjectiveQuestion(
id: "subj-seed-001", type:.fill, chapterId: "学校体育学",
sourceChapter: "学校体育概述",
stem: "学校体育的本质功能是，其基本组织形式是。",
answerText: "增强学生体质；体育课",
blankCount: 2, stars: 3, sourceBook: "自写样例",
sourceRef: SubjectiveSourceRef(book: "seed", chapter: "学校体育概述", no: 1)),
SubjectiveQuestion(
id: "subj-seed-002", type:.term, chapterId: "学校体育学",
sourceChapter: "学校体育概述",
stem: "体育课密度",
answerText: "体育课密度指一节体育课中各项活动合理运用的时间与上课总时间的比例。",
stars: 2, sourceBook: "自写样例",
sourceRef: SubjectiveSourceRef(book: "seed", chapter: "学校体育概述", no: 2)),
SubjectiveQuestion(
id: "subj-seed-003", type:.short, chapterId: "学校体育学",
sourceChapter: "体育教学",
stem: "简述体育课准备活动的作用。",
answerText: "提高中枢神经兴奋性；克服内脏器官生理惰性；预防运动损伤。",
stars: nil, sourceBook: "自写样例",
sourceRef: SubjectiveSourceRef(book: "seed", chapter: "体育教学", no: 3)),
SubjectiveQuestion(
id: "subj-seed-004", type:.essay, chapterId: "运动生理学",
sourceChapter: "运动与能量代谢",
stem: "论述有氧供能系统在耐力运动中的作用。",
answerText: "有氧供能以糖和脂肪氧化为主，产能总量大但速率慢，是耐力运动的主要供能方式。",
stars: 3, sourceBook: "自写样例",
sourceRef: SubjectiveSourceRef(book: "seed", chapter: "运动与能量代谢", no: 4)),
SubjectiveQuestion(
id: "subj-seed-005", type:.fill, chapterId: "运动生理学",
sourceChapter: "血液与心血管",
stem: "安静时正常成年人的心率约为次/分。",
answerText: "60～100",
blankCount: 1, stars: nil, sourceBook: "自写样例",
sourceRef: SubjectiveSourceRef(book: "seed", chapter: "血液与心血管", no: 5)),
SubjectiveQuestion(
id: "subj-seed-006", type:.short, chapterId: nil,
sourceChapter: "综合练习",
stem: "简述课外体育活动的特点。",
answerText: "自愿性、灵活性、趣味性与群众性。",
stars: nil, sourceBook: "自写样例",
sourceRef: SubjectiveSourceRef(book: "seed", chapter: "综合练习", no: 6)),
SubjectiveQuestion(
id: "subj-seed-007", type:.term, chapterId: nil,
sourceChapter: "综合练习",
stem: "终身体育",
answerText: "终身体育指一个人终身进行身体锻炼和接受体育教育。",
stars: 1, sourceBook: "自写样例",
sourceRef: SubjectiveSourceRef(book: "seed", chapter: "综合练习", no: 7)),
SubjectiveQuestion(
id: "subj-seed-008", type:.essay, chapterId: "学校体育学",
sourceChapter: "体育教学",
stem: "论述体育教师应具备的基本素养。",
answerText: "思想品德素养、专业知识素养、运动技能素养与教育教学能力。",
stars: 2, sourceBook: "自写样例",
sourceRef: SubjectiveSourceRef(book: "seed", chapter: "体育教学", no: 8)),
]
}
