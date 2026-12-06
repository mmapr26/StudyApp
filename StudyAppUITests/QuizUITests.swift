import XCTest

/// v2.8.0 刷题 UI 测试：iPad 与 iPhone 都跑这一组。
/// 用 -uitest-quiz-reset 清空刷题进度并切回自写样例题，保证结果确定。
final class QuizUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = ["-uitest-quiz-reset"]
        app.launch()
        dismissUpdateAlertIfNeeded()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    private func dismissUpdateAlertIfNeeded() {
        let alert = app.alerts.firstMatch
        if alert.waitForExistence(timeout: 3), alert.buttons["稍后"].exists {
            alert.buttons["稍后"].tap()
        }
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func staticText(containing text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func openQuizFirstChapter() {
        let quizTab = app.buttons["刷题"].firstMatch
        XCTAssertTrue(quizTab.waitForExistence(timeout: 15), "没有「刷题」入口")
        quizTab.tap()

        let category = app.buttons["quiz.category.ch-edu-1"].firstMatch
        // iPhone 上头部卡片较长，第一章可能在首屏下方，List 未渲染时不在无障碍树里。
        // 第一轮 CI 实测 app.swipeUp 可过；小步 press-drag 反而把选项滚到不可点。
        for _ in 0..<5 where !category.exists {
            app.swipeUp()
            _ = category.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(category.waitForExistence(timeout: 10), "刷题页没有教基第一章分类")
        category.tap()

        let stem = element("quiz.stem")
        XCTAssertTrue(stem.waitForExistence(timeout: 10), "答题页没有题干")
        XCTAssertTrue(staticText(containing: "样例").waitForExistence(timeout: 5), "样例题没有显示出来")
    }

    func testQuizPracticeWrongAnswerShowsExplanationAndAnswerCard() {
        openQuizFirstChapter()

        let optionB = app.buttons["quiz.option.B"].firstMatch
        XCTAssertTrue(optionB.waitForExistence(timeout: 5), "没有 B 选项")
        optionB.tap()

        let confirm = app.buttons["quiz.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "没有确认答案按钮")
        XCTAssertTrue(confirm.isEnabled, "选了选项后确认按钮仍不可用")
        confirm.tap()

        XCTAssertTrue(element("quiz.result").waitForExistence(timeout: 5), "确认后没有判题结果")
        XCTAssertTrue(staticText(containing: "回答错误").waitForExistence(timeout: 5), "选错后没有显示回答错误")

        let explanation = element("quiz.explanation")
        XCTAssertTrue(explanation.waitForExistence(timeout: 5), "确认后没有解析")

        let answerCard = app.buttons["quiz.answerCardButton"].firstMatch
        XCTAssertTrue(answerCard.waitForExistence(timeout: 5), "没有答题卡按钮")
        answerCard.tap()

        let second = app.buttons["quiz.answerCard.2"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 5), "答题卡没有第 2 题")
        second.tap()

        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 5), "答题卡跳题后没有题干")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    func testQuizExamModeSubmitShowsResult() {
        openQuizFirstChapter()

        let examMode = app.segmentedControls["quiz.modePicker"].buttons["提交"].firstMatch
        XCTAssertTrue(examMode.waitForExistence(timeout: 5), "没有提交模式")
        examMode.tap()

        let optionA = app.buttons["quiz.option.A"].firstMatch
        XCTAssertTrue(optionA.waitForExistence(timeout: 5), "提交模式没有 A 选项")
        optionA.tap()

        let submit = app.buttons["quiz.submit"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 5), "没有提交按钮")
        submit.tap()

        // 本章样例有 2 题，只答 1 题会先弹未答确认。
        let stillSubmit = app.buttons["仍要提交"].firstMatch
        if stillSubmit.waitForExistence(timeout: 3) {
            stillSubmit.tap()
        }

        XCTAssertTrue(element("quiz.result").waitForExistence(timeout: 5), "提交后没有判题结果")
        XCTAssertTrue(staticText(containing: "回答正确").waitForExistence(timeout: 5), "提交后第一题应显示回答正确")
    }

    /// v2.8.4：答题页横滑切题——左滑下一题、右滑上一题（样例第一章共 2 题）。
    func testQuizSwipeSwitchesQuestion() {
        openQuizFirstChapter()
        XCTAssertTrue(staticText(containing: "第 1 / 2 题").waitForExistence(timeout: 5), "答题页不在第 1 题")

        // 左滑 → 第 2 题
        let leftStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.42))
        let leftEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.42))
        leftStart.press(forDuration: 0.1, thenDragTo: leftEnd)
        XCTAssertTrue(staticText(containing: "第 2 / 2 题").waitForExistence(timeout: 5), "左滑后没有切到第 2 题")
        XCTAssertTrue(element("quiz.stem").exists, "切题后没有题干")

        // 最后一题继续左滑不能越界：仍停在第 2 题
        leftStart.press(forDuration: 0.1, thenDragTo: leftEnd)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertTrue(staticText(containing: "第 2 / 2 题").exists, "最后一题左滑越界了")

        // 右滑 → 回到第 1 题
        let rightStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.42))
        let rightEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.42))
        rightStart.press(forDuration: 0.1, thenDragTo: rightEnd)
        XCTAssertTrue(staticText(containing: "第 1 / 2 题").waitForExistence(timeout: 5), "右滑后没有回到第 1 题")
        add(XCTAttachment(screenshot: app.screenshot()))
    }
}
