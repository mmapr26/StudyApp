// 主观题（v2.13.8）口径单测：数据格式解码（chapterId/stars 可为 null）、
// 章节分组与未分类区、题型/状态/关键词筛选、自评收藏持久化、填空答案分段。
// fixture 全部自写样例，不含真实主观题数据。
import XCTest
@testable import Study

final class SubjectiveTests: XCTestCase {

private let fixtureJSON = """
[
{"id":"subj-a-1","subject":"tiyu","kind":"subjective","type":"fill",
"chapterId":"学校体育学","sourceChapter":"学校体育概述","part":null,
"stem":"学校体育的本质功能是，基本组织形式是。",
"answerText":"增强学生体质；体育课","blankCount":2,"stars":3,
"sourceBook":"高分题库上册",
"sourceRef":{"book":"a","chapter":"学校体育概述","no":1},
"qualityFlags":[]},
{"id":"subj-a-2","subject":"tiyu","kind":"subjective","type":"term",
"chapterId":null,"sourceChapter":"综合练习","part":null,
"stem":"终身体育","answerText":"一个人终身进行身体锻炼和接受体育教育。",
"blankCount":null,"stars":null,"sourceBook":"高分题库上册",
"sourceRef":{"book":"a","chapter":"综合练习","no":2},
"qualityFlags":[]},
{"id":"subj-b-1","subject":"tiyu","kind":"subjective","type":"short",
"chapterId":"运动生理学","sourceChapter":"血液与心血管","part":null,
"stem":"简述准备活动的作用。","answerText":"提高兴奋性，预防损伤。",
"blankCount":null,"stars":2,"sourceBook":"客观题高分题库",
"sourceRef":{"book":"b","chapter":"血液与心血管","no":7},
"qualityFlags":[]},
{"id":"subj-b-2","subject":"tiyu","kind":"subjective","type":"essay",
"chapterId":"学校体育学","sourceChapter":"体育教学","part":null,
"stem":"论述体育教师的基本素养。","answerText":"品德、知识、技能与教学能力。",
"blankCount":null,"stars":null,"sourceBook":"高分题库下册",
"sourceRef":{"book":"b","chapter":"体育教学","no":9},
"qualityFlags":[]}
]
"""

private func fixtureQuestions() throws -> [SubjectiveQuestion] {
let decoded = SubjectiveBankLoader.decode(data: Data(fixtureJSON.utf8))
return try XCTUnwrap(decoded)
}

// MARK: 解码

func testDecodeArrayWithNullFields() throws {
let questions = try fixtureQuestions()
XCTAssertEqual(questions.count, 4)
XCTAssertEqual(questions[0].type,.fill)
XCTAssertEqual(questions[0].chapterId, "学校体育学")
XCTAssertEqual(questions[0].blankCount, 2)
XCTAssertEqual(questions[0].stars, 3)
XCTAssertNil(questions[1].chapterId)
XCTAssertNil(questions[1].stars)
XCTAssertFalse(questions[1].isClassified)
XCTAssertEqual(questions[1].groupKey, "综合练习")
XCTAssertEqual(questions[3].type,.essay)
}

func testDecodeEnvelopeAndGarbage() throws {
let envelope = "{\"questions\":\(fixtureJSON)}"
XCTAssertEqual(
SubjectiveBankLoader.decode(data: Data(envelope.utf8))?.count, 4)
XCTAssertNil(SubjectiveBankLoader.decode(data: Data("not json".utf8)))
XCTAssertEqual(
SubjectiveBankLoader.decode(data: Data("[]".utf8))?.count, 0)
}

func testSourceLabel() throws {
let questions = try fixtureQuestions()
XCTAssertEqual(questions[0].sourceLabel,
"高分题库上册 · 学校体育概述 · 第 1 题")
}

func testFillAnswerSegments() throws {
let questions = try fixtureQuestions()
XCTAssertEqual(questions[0].answerSegments, ["增强学生体质", "体育课"])
// 非填空不拆段，整段返回。
XCTAssertEqual(questions[2].answerSegments, ["提高兴奋性，预防损伤。"])
}

// MARK: 分组

func testGroupingClassifiedFirstUnclassifiedLast() throws {
let questions = try fixtureQuestions()
let groups = SubjectiveGrouping.groups(
questions: questions,
preferredOrder: ["运动生理学", "学校体育学"])
// 已分类按体育学科顺序，未分类组殿后。
XCTAssertEqual(groups.map(\.title),
["运动生理学", "学校体育学", "综合练习"])
XCTAssertEqual(groups.map(\.isUnclassified), [false, false, true])
XCTAssertEqual(groups[1].questions.map(\.id), ["subj-a-1", "subj-b-2"])
}

func testGroupingEmpty() {
XCTAssertTrue(SubjectiveGrouping.groups(questions: []).isEmpty)
}

// MARK: 筛选

func testFilterByTypeStatusKeyword() throws {
let questions = try fixtureQuestions()
let statuses: [String: SubjectiveStatus] = [
"subj-a-1":.memorized, "subj-b-1":.fuzzy,
]
let status: (String) -> SubjectiveStatus = { statuses[$0] ?? .unmemorized}
let favorites: (String) -> Bool = { $0 == "subj-b-2"}

XCTAssertEqual(
SubjectiveGrouping.filter(
questions: questions, type:.fill, statusFilter:.all,
keyword: "", status: status, isFavorite: favorites).map(\.id),
["subj-a-1"])
// 只看未背/模糊：已背的 subj-a-1 被排除。
XCTAssertEqual(
SubjectiveGrouping.filter(
questions: questions, type: nil, statusFilter:.pending,
keyword: "", status: status, isFavorite: favorites).map(\.id),
["subj-a-2", "subj-b-1", "subj-b-2"])
XCTAssertEqual(
SubjectiveGrouping.filter(
questions: questions, type: nil, statusFilter:.favorites,
keyword: "", status: status, isFavorite: favorites).map(\.id),
["subj-b-2"])
XCTAssertEqual(
SubjectiveGrouping.filter(
questions: questions, type: nil, statusFilter:.all,
keyword: "体育教师", status: status,
isFavorite: favorites).map(\.id),
["subj-b-2"])
XCTAssertTrue(
SubjectiveGrouping.filter(
questions: questions, type: nil, statusFilter:.all,
keyword: "不存在的词", status: status,
isFavorite: favorites).isEmpty)
}

// MARK: 自评/收藏持久化

func testProgressFileRoundTrip() throws {
let dir = FileManager.default.temporaryDirectory
.appendingPathComponent("subjective-tests-\(UUID().uuidString)")
let url = dir.appendingPathComponent("quiz/subjective-progress.json")
defer { try? FileManager.default.removeItem(at: dir)}

// 文件不存在读回 nil（首次启动口径）。
XCTAssertNil(SubjectiveProgressFile.load(from: url))

let progress = SubjectiveProgress(
statuses: ["subj-a-1": "memorized", "subj-b-1": "fuzzy"],
favorites: ["subj-b-2", "subj-a-1"])
try SubjectiveProgressFile.save(progress, to: url)
let loaded = try XCTUnwrap(SubjectiveProgressFile.load(from: url))
XCTAssertEqual(loaded.statuses, progress.statuses)
XCTAssertEqual(Set(loaded.favorites), Set(progress.favorites))

// 损坏文件读回 nil，不崩。
try Data("garbage".utf8).write(to: url)
XCTAssertNil(SubjectiveProgressFile.load(from: url))
}

// MARK: 种子（UI 测试 fixture 自洽）

func testSeedCoversAllTypesAndUnclassified() {
let seed = SubjectiveSeed.questions
XCTAssertEqual(Set(seed.map(\.type)), Set(SubjectiveType.allCases))
XCTAssertTrue(seed.contains {!$0.isClassified})
XCTAssertEqual(Set(seed.map(\.id)).count, seed.count)
}
}
