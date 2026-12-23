// 口径出处：StudyApp/Models/QuizPractice.swift 文件头——
// 真题 = 结构化来源键（年份-省份-城市-阶段，unknown 年份仍算真题）；
// 星级经 primary 映射回卡片星级、cardKey ★ 串兜底；
// 专项筛选保持题库顺序、★★★优先稳定排序；模考混合各半；
// 统计薄弱排行按当前正确率升序。
import XCTest
@testable import Study

final class QuizPracticeTests: XCTestCase {

    private func question(
        _ id: String,
        subject: QuizSubject = .beisong,
        chapterId: String = "ch-edu-1",
        subchapterId: String? = nil,
        order: Int = 1,
        source: String? = nil,
        type: QuizQuestionType = .single,
        cardKey: String? = nil,
        knowledgeTags: [String] = []
    ) -> QuizQuestion {
        QuizQuestion(
            id: id, subject: subject,
            partId: subject == .beisong ? "edu" : nil,
            chapterId: chapterId,
            subchapterId: subchapterId,
            order: order,
            cardKey: cardKey,
            source: source,
            type: type,
            stem: "题干 \(id)",
            options: [QuizOption(key: "A", text: "甲"), QuizOption(key: "B", text: "乙")],
            answer: ["A"], explanation: "解析 \(id)",
            knowledgeTags: knowledgeTags)
    }

    private func record(attempts: Int = 1, wrongCount: Int = 0,
                        lastCorrect: Bool? = nil) -> QuizAttemptRecord {
        QuizAttemptRecord(
            firstSelected: nil, firstCorrect: nil, firstAnsweredAt: nil,
            lastSelected: [], lastCorrect: lastCorrect, attempts: attempts,
            wrongCount: wrongCount, correctStreak: 0,
            mastered: false, lastAnsweredAt: nil)
    }

    // MARK: 真题识别

    func testRealExamSourceKey() {
        XCTAssertTrue(question("a", source: "2024-河南-郑州-教基").isRealExam)
        XCTAssertTrue(question("b", source: "2025-河北--教基").isRealExam)
        XCTAssertTrue(question("c", source: "unknown-unknown--教基").isRealExam)
        XCTAssertTrue(question("d", subject: .tiyu, chapterId: "篮球运动",
                               subchapterId: "移动", source: "2023-天津--体育").isRealExam)
        XCTAssertFalse(question("e", source: "sx-edu-q 教育学基础部分 第一章 第1题").isRealExam)
        XCTAssertFalse(question("f", subject: .tiyu, chapterId: "运动生理学",
                                subchapterId: "血液",
                                source: "sports-q 第一部分 第二章 第1题").isRealExam)
        XCTAssertFalse(question("g", source: "样例题（自写）").isRealExam)
        XCTAssertFalse(question("h", source: nil).isRealExam)
    }

    // MARK: 星级解析

    func testStarResolver() {
        let primary = ["q1": "card-1", "q2": "card-2"]
        let stars = ["card-1": 3, "card-2": 5]
        XCTAssertEqual(QuizStarResolver.starLevel(
            question: question("q1"), primaryKnowledgeByQuestion: primary,
            starByKnowledge: stars), 3)
        // 体育 4/5 星按 ★★★ 档封顶。
        XCTAssertEqual(QuizStarResolver.starLevel(
            question: question("q2"), primaryKnowledgeByQuestion: primary,
            starByKnowledge: stars), 3)
        // 无映射时 cardKey ★ 串兜底。
        XCTAssertEqual(QuizStarResolver.starLevel(
            question: question("q3", cardKey: "□ ★★ 《教育法》要点"),
            primaryKnowledgeByQuestion: primary, starByKnowledge: stars), 2)
        XCTAssertEqual(QuizStarResolver.starLevel(
            question: question("q4"),
            primaryKnowledgeByQuestion: primary, starByKnowledge: stars), 0)
    }

    func testPrimaryKnowledgeMapSkipsSecondaryAndUncertain() {
        let mappings = [
            QuizMapping(questionId: "q1", knowledgeId: "k1", role: "secondary"),
            QuizMapping(questionId: "q1", knowledgeId: "k2", role: "primary"),
            QuizMapping(questionId: "q1", knowledgeId: "k3", role: "primary"),
            QuizMapping(questionId: "q2", knowledgeId: "k4", role: "primary", uncertain: true),
        ]
        let map = QuizStarResolver.primaryKnowledgeByQuestion(mappings: mappings)
        XCTAssertEqual(map["q1"], "k2")
        XCTAssertNil(map["q2"])
    }

    // MARK: 专项筛选

    func testSpecialFilterCombinations() {
        let questions = [
            question("q1", source: "2024-河南--教基", type: .single),
            question("q2", source: "sx-edu-q 第一章", type: .single),
            question("q3", source: "2024-河南--教基", type: .multiple),
            question("q4", subject: .tiyu, chapterId: "篮球运动", subchapterId: "移动",
                     source: "2024-天津--体育", type: .single),
        ]
        let records = [
            "q1": record(attempts: 1, wrongCount: 1, lastCorrect: false),
            "q2": record(attempts: 1, wrongCount: 0, lastCorrect: true),
        ]
        let star: (QuizQuestion) -> Int = { ["q1": 3, "q2": 1, "q3": 3, "q4": 2][$0.id] ?? 0 }

        var filter = QuizSpecialFilter()
        filter.scope = .beisong
        filter.type = .single
        filter.realOnly = true
        XCTAssertEqual(QuizPracticeEngine.specialQuestions(
            from: questions, filter: filter, records: records, starLevel: star).map(\.id),
            ["q1"])

        filter = QuizSpecialFilter()
        filter.attemptState = .unanswered
        XCTAssertEqual(QuizPracticeEngine.specialQuestions(
            from: questions, filter: filter, records: records, starLevel: star).map(\.id),
            ["q3", "q4"])

        filter = QuizSpecialFilter()
        filter.attemptState = .wrong
        XCTAssertEqual(QuizPracticeEngine.specialQuestions(
            from: questions, filter: filter, records: records, starLevel: star).map(\.id),
            ["q1"])

        filter = QuizSpecialFilter()
        filter.star = .star3Only
        XCTAssertEqual(QuizPracticeEngine.specialQuestions(
            from: questions, filter: filter, records: records, starLevel: star).map(\.id),
            ["q1", "q3"])
    }

    func testSpecialStar3FirstStableOrder() {
        let questions = ["q1", "q2", "q3", "q4"].map { question($0) }
        let star: (QuizQuestion) -> Int = { ["q1": 1, "q2": 3, "q3": 3, "q4": 2][$0.id] ?? 0 }
        var filter = QuizSpecialFilter()
        filter.star = .star3First
        XCTAssertEqual(QuizPracticeEngine.specialQuestions(
            from: questions, filter: filter, records: [:], starLevel: star).map(\.id),
            ["q2", "q3", "q4", "q1"])
    }

    // MARK: 随机与模考组卷

    func testRandomSampleNoDuplicates() {
        let pool = (0..<50).map { question("q\($0)") }
        let picked = QuizPracticeEngine.randomSample(from: pool, count: 20)
        XCTAssertEqual(picked.count, 20)
        XCTAssertEqual(Set(picked.map(\.id)).count, 20)
        XCTAssertEqual(QuizPracticeEngine.randomSample(from: pool, count: 999).count, 50)
        XCTAssertTrue(QuizPracticeEngine.randomSample(from: pool, count: 0).isEmpty)
    }

    func testMockPaperMixedBalanced() {
        let beisong = (0..<100).map { question("b\($0)") }
        let tiyu = (0..<100).map {
            question("t\($0)", subject: .tiyu, chapterId: "篮球运动", subchapterId: "移动")
        }
        let paper = QuizPracticeEngine.mockPaper(
            from: beisong + tiyu, scope: .all, count: 50)
        XCTAssertEqual(paper.count, 50)
        XCTAssertEqual(paper.filter { $0.subject == .beisong }.count, 25)
        XCTAssertEqual(paper.filter { $0.subject == .tiyu }.count, 25)
        XCTAssertEqual(Set(paper.map(\.id)).count, 50)
    }

    func testMockPaperFillsWhenOneSubjectShort() {
        let beisong = (0..<100).map { question("b\($0)") }
        let tiyu = (0..<5).map {
            question("t\($0)", subject: .tiyu, chapterId: "篮球运动", subchapterId: "移动")
        }
        let paper = QuizPracticeEngine.mockPaper(
            from: beisong + tiyu, scope: .all, count: 50)
        XCTAssertEqual(paper.count, 50)
        XCTAssertEqual(paper.filter { $0.subject == .tiyu }.count, 5)
    }

    func testDefaultMockMinutes() {
        XCTAssertEqual(QuizPracticeEngine.defaultMockMinutes(questionCount: 50), 60)
        XCTAssertEqual(QuizPracticeEngine.defaultMockMinutes(questionCount: 10), 12)
        XCTAssertEqual(QuizPracticeEngine.defaultMockMinutes(questionCount: 1), 5)
    }

    // MARK: 成绩单

    func testMockBreakdownAndScore() {
        let questions = [
            question("q1", chapterId: "ch-edu-1"),
            question("q2", chapterId: "ch-edu-1"),
            question("q3", chapterId: "ch-psy-1"),
        ]
        let selections = ["q1": ["A"], "q2": ["B"], "q3": ["A"]]
        let breakdown = QuizMockScorer.breakdown(
            questions: questions, selections: selections,
            chapterLabels: ["beisong|ch-edu-1": "第1章 教育与教育学"])
        XCTAssertEqual(breakdown.count, 2)
        XCTAssertEqual(breakdown[0].title, "第1章 教育与教育学")
        XCTAssertEqual(breakdown[0].total, 2)
        XCTAssertEqual(breakdown[0].correct, 1)
        XCTAssertEqual(QuizMockScorer.correctCount(
            questions: questions, selections: selections), 2)

        let record = QuizMockRecord(
            id: "m1", title: "教基模考", scope: .beisong,
            questionIds: ["q1", "q2", "q3"], selections: selections,
            markedIds: [], startedAt: Date(), submittedAt: Date(),
            timeLimitSeconds: 3600, elapsedSeconds: 1800,
            correctCount: 2, breakdown: breakdown)
        XCTAssertEqual(record.score, 67)
    }

    // MARK: 统计

    func testDailyStatsKeepsEmptyDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 12))!
        let events = [
            QuizAnswerEvent(id: "e1", questionId: "q1", correct: true, answeredAt: now),
            QuizAnswerEvent(id: "e2", questionId: "q2", correct: false, answeredAt: now),
            QuizAnswerEvent(id: "e3", questionId: "q3", correct: true,
                            answeredAt: calendar.date(byAdding: .day, value: -2, to: now)!),
        ]
        let daily = QuizStatisticsEngine.dailyStats(
            events: events, days: 3, calendar: calendar, now: now)
        XCTAssertEqual(daily.count, 3)
        XCTAssertEqual(daily.map(\.answered), [1, 0, 2])
        XCTAssertEqual(daily[2].correct, 1)
        XCTAssertEqual(daily[2].accuracy, 0.5)
        XCTAssertNil(daily[1].accuracy)
    }

    func testWeakestChaptersRanking() {
        let questions = [
            question("q1", chapterId: "ch-a"),
            question("q2", chapterId: "ch-a"),
            question("q3", chapterId: "ch-b"),
            question("q4", chapterId: "ch-c"),
        ]
        let records = [
            "q1": record(lastCorrect: true),
            "q2": record(wrongCount: 1, lastCorrect: false),
            "q3": record(wrongCount: 1, lastCorrect: false),
        ]
        let stats = QuizStatisticsEngine.groupStats(
            questions: questions, records: records,
            groupKey: { $0.chapterGroupKey },
            groupTitle: { $0 })
        let weak = QuizStatisticsEngine.weakestFirst(stats, limit: 10)
        // ch-b 正确率 0 最弱，ch-a 50% 次之；ch-c 未答不进排行。
        XCTAssertEqual(weak.map(\.key), ["beisong|ch-b", "beisong|ch-a"])
    }

    // MARK: 章节随机刷题（v2.13.10）

    /// 选 20/30 题：题池够时抽满且无重复，只抽本章题池内的题。
    func testChapterRandomSampleCounts() {
        let pool = (0..<40).map { question("q\($0)") }
        for requested in QuizChapterRandomEngine.countOptions {
            let picked = QuizChapterRandomEngine.sample(
                from: pool, requestedCount: requested)
            XCTAssertEqual(picked.count, requested)
            XCTAssertEqual(Set(picked.map(\.id)).count, requested)
            XCTAssertTrue(Set(picked.map(\.id)).isSubset(of: Set(pool.map(\.id))))
        }
        XCTAssertEqual(QuizChapterRandomEngine.countOptions, [20, 30])
    }

    /// 本章题量不足（2 题选 20/30）：按实际量抽，不重复凑数。
    func testChapterRandomSampleWhenPoolShort() {
        let pool = [question("q1"), question("q2")]
        XCTAssertEqual(QuizChapterRandomEngine.actualCount(
            poolCount: pool.count, requestedCount: 20), 2)
        XCTAssertEqual(QuizChapterRandomEngine.actualCount(
            poolCount: pool.count, requestedCount: 30), 2)
        XCTAssertEqual(QuizChapterRandomEngine.actualCount(
            poolCount: 0, requestedCount: 20), 0)
        for requested in [20, 30] {
            let picked = QuizChapterRandomEngine.sample(
                from: pool, requestedCount: requested)
            XCTAssertEqual(Set(picked.map(\.id)), ["q1", "q2"])
        }
        XCTAssertTrue(QuizChapterRandomEngine.sample(
            from: [], requestedCount: 20).isEmpty)
    }

    /// 错题分析归类：按题型、按知识点（primary 映射优先、
    /// knowledgeTags 兜底、未标注归一组），未答按答错计。
    func testChapterRandomBreakdowns() {
        let questions = [
            question("q1", type: .single),
            question("q2", type: .multiple),
            question("q3", type: .judgement, knowledgeTags: ["注意"]),
            question("q4", type: .single),
        ]
        // q1 对、q2 错、q3 未答（算错）、q4 对。
        let selections = ["q1": ["A"], "q2": ["B"], "q4": ["A"]]

        let byType = QuizMockScorer.typeBreakdown(
            questions: questions, selections: selections)
        XCTAssertEqual(byType.map(\.title), ["单选", "多选", "判断"])
        XCTAssertEqual(byType.map(\.total), [2, 1, 1])
        XCTAssertEqual(byType.map(\.correct), [2, 0, 0])

        let byKnowledge = QuizMockScorer.knowledgeBreakdown(
            questions: questions, selections: selections,
            primaryKnowledgeByQuestion: ["q1": "card-1", "q2": "card-1"],
            knowledgeTitles: ["card-1": "教育的本质"])
        XCTAssertEqual(byKnowledge.map(\.title),
                       ["教育的本质", "注意", "未标注知识点"])
        XCTAssertEqual(byKnowledge.map(\.total), [2, 1, 1])
        XCTAssertEqual(byKnowledge.map(\.correct), [1, 0, 1])

        XCTAssertEqual(QuizMockScorer.wrongQuestionIds(
            questions: questions, selections: selections), ["q2", "q3"])
    }

    /// 旧模考记录 JSON（无 v2.13.10 新字段）仍可解码，新字段为 nil；
    /// 章节随机记录带字段往返不丢。
    func testMockRecordBackwardCompatibleDecoding() throws {
        let legacy = """
        {"id":"m1","title":"教基模考","scope":"beisong",
         "questionIds":["q1"],"selections":{"q1":["A"]},"markedIds":[],
         "startedAt":"2026-12-20T00:00:00Z",
         "submittedAt":"2026-12-20T00:10:00Z",
         "timeLimitSeconds":3600,"elapsedSeconds":600,"correctCount":1,
         "breakdown":[{"key":"beisong|ch-edu-1","title":"第1章","total":1,"correct":1}]}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let record = try decoder.decode(
            QuizMockRecord.self, from: Data(legacy.utf8))
        XCTAssertFalse(record.isChapterRandom)
        XCTAssertNil(record.chapterId)
        XCTAssertNil(record.requestedCount)
        XCTAssertNil(record.typeBreakdown)
        XCTAssertNil(record.knowledgeBreakdown)
        XCTAssertEqual(record.score, 100)

        var chapterRandom = record
        chapterRandom.recordKind = "chapterRandom"
        chapterRandom.chapterId = "ch-edu-1"
        chapterRandom.requestedCount = 20
        chapterRandom.typeBreakdown = [
            QuizChapterBreakdown(key: "single", title: "单选", total: 1, correct: 1)]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let roundTripped = try decoder.decode(
            QuizMockRecord.self, from: encoder.encode(chapterRandom))
        XCTAssertTrue(roundTripped.isChapterRandom)
        XCTAssertEqual(roundTripped.chapterId, "ch-edu-1")
        XCTAssertEqual(roundTripped.requestedCount, 20)
        XCTAssertEqual(roundTripped.typeBreakdown?.first?.title, "单选")
    }

    // MARK: 错题导出

    func testWrongExportText() {
        let q = question("q1", source: "2024-河南--教基")
        let text = QuizWrongExport.text(
            questions: [q],
            records: ["q1": QuizAttemptRecord(
                firstSelected: ["B"], firstCorrect: false, firstAnsweredAt: nil,
                lastSelected: ["B"], lastCorrect: false, attempts: 2,
                wrongCount: 2, correctStreak: 0, mastered: false, lastAnsweredAt: nil)])
        XCTAssertTrue(text.contains("共 1 道"))
        XCTAssertTrue(text.contains("题干 q1"))
        XCTAssertTrue(text.contains("正确答案：A"))
        XCTAssertTrue(text.contains("我的答案：B（错了 2 次）"))
        XCTAssertTrue(text.contains("解析：解析 q1"))
    }
}
