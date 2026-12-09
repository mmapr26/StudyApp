// 口径出处：StudyApp/Stores/AutoFreq.swift 文件头与 AutoFreqIndex.build——
// 只算 role==primary 且 uncertain==false 的映射；考频按题次计（同一题多条
// primary 只认第一条）；知识点频次>=3（AutoFreqConfig.knowledgeMinFrequency）
// 进高频；章节频次是其下知识点 primary 题次之和（归属按 knowledgeChapter，
// 不按题目 chapterId），高频章取 Top 5（频次降序、并列按章节 id 升序）；
// secondary 只进 secondaryFrequency（按 知识点×题 去重、与同题 primary 冲突
// 时以 primary 为准），不计考频、不进高频判定。
import XCTest
@testable import StudyApp

final class AutoFreqTests: XCTestCase {

    private func mapping(_ q: String, _ k: String, role: String = "primary",
                         uncertain: Bool = false) -> QuizMapping {
        QuizMapping(questionId: q, knowledgeId: k, role: role, uncertain: uncertain, reason: "test")
    }

    /// 给某知识点连造 n 道不同题的 primary 映射（题 id 带前缀保证唯一）。
    private func primaries(_ k: String, count n: Int, prefix: String) -> [QuizMapping] {
        (0..<n).map { mapping("\(prefix)-q\($0)", k) }
    }

    // MARK: 频次聚合

    func testPrimaryCountsPerKnowledge() {
        let index = AutoFreqIndex.build(
            mappings: primaries("k1", count: 2, prefix: "a") + primaries("k2", count: 1, prefix: "b"),
            knowledgeChapter: [:])
        XCTAssertEqual(index.knowledgeFrequency["k1"], 2)
        XCTAssertEqual(index.knowledgeFrequency["k2"], 1)
    }

    func testSameQuestionMultiplePrimaryCountsOnceFirstOnly() {
        // 按题次计：同一题两条 primary（挂两个知识点）只认第一条。
        let index = AutoFreqIndex.build(
            mappings: [mapping("q1", "k1"), mapping("q1", "k2")],
            knowledgeChapter: ["k1": "ch1", "k2": "ch1"])
        XCTAssertEqual(index.knowledgeFrequency["k1"], 1)
        XCTAssertNil(index.knowledgeFrequency["k2"])
        XCTAssertEqual(index.chapterFrequency["ch1"], 1)
    }

    func testUncertainAndSecondaryExcludedFromFrequency() {
        let index = AutoFreqIndex.build(
            mappings: [
                mapping("q1", "k1", uncertain: true),
                mapping("q2", "k1", role: "secondary"),
                mapping("q3", "k1", role: "other"),
            ],
            knowledgeChapter: ["k1": "ch1"])
        XCTAssertTrue(index.knowledgeFrequency.isEmpty)
        XCTAssertTrue(index.chapterFrequency.isEmpty)
        XCTAssertTrue(index.highFreqKnowledge.isEmpty)
    }

    func testEmptyMappingsGiveEmptyIndex() {
        let index = AutoFreqIndex.build(mappings: [], knowledgeChapter: [:])
        XCTAssertEqual(index, AutoFreqIndex.empty)
    }

    // MARK: 徽标分级（阈值）

    func testKnowledgeThresholdBoundary() {
        // >=3 达阈值；=2 不达，但全量频次仍保留 2。
        let mappings = primaries("hot", count: 3, prefix: "h") + primaries("warm", count: 2, prefix: "w")
        let index = AutoFreqIndex.build(mappings: mappings, knowledgeChapter: [:])
        XCTAssertEqual(index.highFreqKnowledge["hot"], 3)
        XCTAssertNil(index.highFreqKnowledge["warm"])
        XCTAssertEqual(index.knowledgeFrequency["warm"], 2)
    }

    func testChapterFrequencySumsKnowledgeAndSkipsUnknownKnowledge() {
        // 章节归属按 knowledgeChapter：不在表里的知识点计知识点频次、不计章节。
        let mappings = primaries("k1", count: 2, prefix: "a")
            + primaries("k2", count: 3, prefix: "b")
            + primaries("orphan", count: 4, prefix: "c")
        let index = AutoFreqIndex.build(
            mappings: mappings,
            knowledgeChapter: ["k1": "ch1", "k2": "ch1"])
        XCTAssertEqual(index.chapterFrequency["ch1"], 5)
        XCTAssertEqual(index.knowledgeFrequency["orphan"], 4)
    }

    func testChapterTop5CutoffAndTieBreakByChapterId() {
        // 频次：a=10 b=10 c=9 d=8 e=7 f=7 → Top5 取 a,b,c,d,e；
        // e/f 并列 7 时按章节 id 升序，e 进 f 出（结果确定不漂移）。
        var mappings: [QuizMapping] = []
        var chapters: [String: String] = [:]
        for (ch, n) in [("ch-a", 10), ("ch-b", 10), ("ch-c", 9), ("ch-d", 8), ("ch-e", 7), ("ch-f", 7)] {
            let k = "k-\(ch)"
            chapters[k] = ch
            mappings += primaries(k, count: n, prefix: ch)
        }
        let index = AutoFreqIndex.build(mappings: mappings, knowledgeChapter: chapters)
        XCTAssertEqual(index.chapterFrequency.count, 6)
        XCTAssertEqual(Set(index.highFreqChapters.keys), ["ch-a", "ch-b", "ch-c", "ch-d", "ch-e"])
        XCTAssertEqual(index.highFreqChapters["ch-e"], 7)
    }

    func testChapterTop5WhenFewerThanFiveChapters() {
        let mappings = primaries("k1", count: 1, prefix: "a")
        let index = AutoFreqIndex.build(mappings: mappings, knowledgeChapter: ["k1": "only"])
        XCTAssertEqual(index.highFreqChapters, ["only": 1])
    }

    // MARK: 关联题次（secondary）

    func testSecondaryFrequencyDedupAndPrimaryWins() {
        let mappings = [
            mapping("q1", "k1", role: "secondary"),
            mapping("q1", "k1", role: "secondary"), // 同题同知识点重复只计一次
            mapping("q2", "k1", role: "secondary"),
            mapping("q3", "k1", role: "secondary"),
            mapping("q3", "k1"), // q3 对 k1 已有 primary → 不再算关联
            mapping("q4", "k1", role: "secondary", uncertain: true), // uncertain 不算
        ]
        let index = AutoFreqIndex.build(mappings: mappings, knowledgeChapter: [:])
        XCTAssertEqual(index.secondaryFrequency["k1"], 2)
        // 关联不进考频：k1 的 primary 题次只有 q3 一道。
        XCTAssertEqual(index.knowledgeFrequency["k1"], 1)
        XCTAssertTrue(index.highFreqKnowledge.isEmpty)
    }

    // MARK: 题目→考点反向解析（QuestionKnowledgeResolver）

    func testResolverPrimaryFirstDedupAndUncertainExcluded() {
        let cardA = KnowledgeCardRef(knowledgeId: "k-a", kind: .beisong, chapterId: "ch1",
                                     cardId: "c-a", title: "甲卡", location: "第1章")
        let cardB = KnowledgeCardRef(knowledgeId: "k-b", kind: .beisong, chapterId: "ch1",
                                     cardId: "c-b", title: "乙卡", location: "第1章")
        let mappings = [
            mapping("q1", "k-b", role: "secondary"),
            mapping("q1", "k-a", role: "secondary"),
            mapping("q1", "k-a", role: "primary"), // 同知识点 primary 优先于 secondary
            mapping("q1", "k-x", role: "primary", uncertain: true), // uncertain 不挂
            mapping("q2", "k-a", role: "primary"), // 别的题不算
        ]
        let refs = QuestionKnowledgeResolver.refs(
            mappings: mappings, questionId: "q1", directory: ["k-a": cardA, "k-b": cardB])
        XCTAssertEqual(refs.map(\.knowledgeId), ["k-a", "k-b"])
        XCTAssertTrue(refs[0].isPrimary)
        XCTAssertFalse(refs[1].isPrimary)
    }

    func testResolverMissingCardSortsLast() {
        let card = KnowledgeCardRef(knowledgeId: "k-a", kind: .tiyu, chapterId: "运动解剖学",
                                    cardId: "c-a", title: "甲卡", location: "运动解剖学")
        let mappings = [
            mapping("q1", "k-missing", role: "secondary"),
            mapping("q1", "k-a", role: "secondary"),
        ]
        let refs = QuestionKnowledgeResolver.refs(
            mappings: mappings, questionId: "q1", directory: ["k-a": card])
        XCTAssertEqual(refs.map(\.knowledgeId), ["k-a", "k-missing"])
        XCTAssertNil(refs[1].card)
        XCTAssertEqual(refs[1].location, "当前内容里未找到对应卡片")
    }
}
