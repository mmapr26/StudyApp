// 口径出处：StudyApp/Models/QuizModels.swift 的 QuizAttemptRecord /
// QuizStatsCalculator（原 QuizStore.recordAnswer 与 stats(for:) 下沉的纯逻辑）——
// 进错题本 ⇔ wrongCount>0 且未 mastered；曾答错的题普通练习重做对不算掌握，
// 须在错题重练（shuffledRetry，选项重排）中连对 2 次才置 mastered 移出错题本；
// QuizStats 只统计 attempts>0 的记录，mastered 含「从未答错且最近一次答对」。
import XCTest
@testable import StudyApp

final class QuizWrongBookTests: XCTestCase {

    private func question(_ id: String) -> QuizQuestion {
        QuizQuestion(
            id: id, subject: .beisong, partId: "edu", chapterId: "ch-edu-1", order: 1,
            type: .single, stem: "题干 \(id)",
            options: [QuizOption(key: "A", text: "甲"), QuizOption(key: "B", text: "乙")],
            answer: ["A"], explanation: "")
    }

    private func record(wrongCount: Int = 0, mastered: Bool = false, attempts: Int = 1,
                        firstCorrect: Bool? = nil, lastCorrect: Bool? = nil,
                        correctStreak: Int = 0) -> QuizAttemptRecord {
        QuizAttemptRecord(
            firstSelected: nil, firstCorrect: firstCorrect, firstAnsweredAt: nil,
            lastSelected: [], lastCorrect: lastCorrect, attempts: attempts,
            wrongCount: wrongCount, correctStreak: correctStreak,
            mastered: mastered, lastAnsweredAt: nil)
    }

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: 进错题本口径（isInWrongBook）

    func testWrongBookMembershipMatrix() {
        XCTAssertTrue(record(wrongCount: 1, mastered: false).isInWrongBook)
        XCTAssertTrue(record(wrongCount: 3, mastered: false).isInWrongBook)
        XCTAssertFalse(record(wrongCount: 1, mastered: true).isInWrongBook, "已掌握要移出错题本")
        XCTAssertFalse(record(wrongCount: 0, mastered: false).isInWrongBook, "没答错过不进错题本")
        XCTAssertFalse(record(wrongCount: 0, mastered: true).isInWrongBook)
    }

    // MARK: 作答状态转移（applyAnswer）

    func testFirstAnswerCorrectMarksMasteredAndKeepsFirstSnapshot() {
        var r = QuizAttemptRecord()
        r.applyAnswer(correct: true, selected: ["A"], shuffledRetry: false, now: now)
        XCTAssertEqual(r.attempts, 1)
        XCTAssertEqual(r.firstCorrect, true)
        XCTAssertEqual(r.firstSelected, ["A"])
        XCTAssertEqual(r.firstAnsweredAt, now)
        XCTAssertTrue(r.mastered)
        XCTAssertFalse(r.isInWrongBook)
    }

    func testFirstAnswerWrongEntersWrongBook() {
        var r = QuizAttemptRecord()
        r.applyAnswer(correct: false, selected: ["B"], shuffledRetry: false, now: now)
        XCTAssertEqual(r.wrongCount, 1)
        XCTAssertEqual(r.firstCorrect, false)
        XCTAssertFalse(r.mastered)
        XCTAssertTrue(r.isInWrongBook)
    }

    func testShuffledRetryTwoConsecutiveCorrectMasters() {
        var r = QuizAttemptRecord()
        r.applyAnswer(correct: false, selected: ["B"], shuffledRetry: false, now: now)
        r.applyAnswer(correct: true, selected: ["A"], shuffledRetry: true, now: now)
        XCTAssertEqual(r.correctStreak, 1)
        XCTAssertFalse(r.mastered, "重练连对 1 次还不能移出错题本")
        XCTAssertTrue(r.isInWrongBook)
        r.applyAnswer(correct: true, selected: ["A"], shuffledRetry: true, now: now)
        XCTAssertEqual(r.correctStreak, 2)
        XCTAssertTrue(r.mastered, "重练连对 2 次置 mastered")
        XCTAssertFalse(r.isInWrongBook)
        // 首次快照不被后续作答覆盖
        XCTAssertEqual(r.firstCorrect, false)
        XCTAssertEqual(r.attempts, 3)
    }

    func testPlainRetryCorrectDoesNotMasterAndResetsStreak() {
        var r = QuizAttemptRecord()
        r.applyAnswer(correct: false, selected: ["B"], shuffledRetry: false, now: now)
        r.applyAnswer(correct: true, selected: ["A"], shuffledRetry: true, now: now)
        XCTAssertEqual(r.correctStreak, 1)
        // 普通练习里答对：不算掌握且连对清零（避免只记住选项位置）
        r.applyAnswer(correct: true, selected: ["A"], shuffledRetry: false, now: now)
        XCTAssertEqual(r.correctStreak, 0)
        XCTAssertFalse(r.mastered)
        XCTAssertTrue(r.isInWrongBook)
        // 之后重练还要重新连对 2 次
        r.applyAnswer(correct: true, selected: ["A"], shuffledRetry: true, now: now)
        XCTAssertFalse(r.mastered)
        r.applyAnswer(correct: true, selected: ["A"], shuffledRetry: true, now: now)
        XCTAssertTrue(r.mastered)
    }

    func testWrongAgainClearsMasteryAndStreak() {
        var r = record(wrongCount: 1, mastered: true, attempts: 3, correctStreak: 2)
        r.applyAnswer(correct: false, selected: ["B"], shuffledRetry: true, now: now)
        XCTAssertEqual(r.wrongCount, 2)
        XCTAssertEqual(r.correctStreak, 0)
        XCTAssertFalse(r.mastered)
        XCTAssertTrue(r.isInWrongBook)
    }

    func testNeverWrongCorrectStaysMastered() {
        var r = QuizAttemptRecord()
        r.applyAnswer(correct: true, selected: ["A"], shuffledRetry: false, now: now)
        r.applyAnswer(correct: true, selected: ["A"], shuffledRetry: false, now: now)
        XCTAssertTrue(r.mastered)
        XCTAssertEqual(r.wrongCount, 0)
    }

    // MARK: 统计派生（QuizStatsCalculator）

    func testStatsAggregation() {
        let questions = ["q1", "q2", "q3", "q4", "q5"].map(question)
        let records: [String: QuizAttemptRecord] = [
            // 从未答错、最近答对：attempted + first/current correct + mastered
            "q1": record(wrongCount: 0, mastered: true, firstCorrect: true, lastCorrect: true),
            // 答错未掌握：wrong
            "q2": record(wrongCount: 2, mastered: false, firstCorrect: false, lastCorrect: false),
            // 答错后已掌握：mastered，不算 wrong；首次错、最近对
            "q3": record(wrongCount: 1, mastered: true, firstCorrect: false, lastCorrect: true),
            // q4 无记录：只计 total
            // 有记录但 attempts==0：不计 attempted
            "q5": record(wrongCount: 0, mastered: false, attempts: 0),
        ]
        let stats = QuizStatsCalculator.stats(questions: questions, records: records)
        XCTAssertEqual(stats.total, 5)
        XCTAssertEqual(stats.attempted, 3)
        XCTAssertEqual(stats.firstCorrect, 1)
        XCTAssertEqual(stats.currentCorrect, 2)
        XCTAssertEqual(stats.wrong, 1)
        XCTAssertEqual(stats.mastered, 2)
        XCTAssertEqual(stats.firstAccuracy ?? -1, 1.0 / 3.0, accuracy: 0.0001)
        XCTAssertEqual(stats.currentAccuracy ?? -1, 2.0 / 3.0, accuracy: 0.0001)
    }

    func testStatsMasteredCountsNeverWrongLastCorrectWithoutFlag() {
        // mastered 派生口径：mastered 标记为 false，但从未答错且最近一次答对也计掌握。
        let stats = QuizStatsCalculator.stats(
            questions: [question("q1")],
            records: ["q1": record(wrongCount: 0, mastered: false, firstCorrect: true, lastCorrect: true)])
        XCTAssertEqual(stats.mastered, 1)
        XCTAssertEqual(stats.wrong, 0)
    }

    func testStatsEmptyHasNilAccuracy() {
        let stats = QuizStatsCalculator.stats(questions: [], records: [:])
        XCTAssertEqual(stats.total, 0)
        XCTAssertNil(stats.firstAccuracy)
        XCTAssertNil(stats.currentAccuracy)
    }
}
