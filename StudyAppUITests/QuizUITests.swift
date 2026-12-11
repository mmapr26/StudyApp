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
        app.launchArguments = ["-uitest-quiz-reset", "-display.fontSize", "standard", "-uitest-clear-compare-basket"]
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
        // v2.8.5：提交模式选完 A 后已自动切到第 2 题，提交后人停在第 2 题；
        // 点「上一题」回第 1 题再验判题结果（第 1 题选 A 为正确）。
        let previous = app.buttons["quiz.previous"].firstMatch
        XCTAssertTrue(previous.waitForExistence(timeout: 5), "提交后没有上一题按钮")
        previous.tap()
        XCTAssertTrue(staticText(containing: "回答正确").waitForExistence(timeout: 5), "提交后第一题应显示回答正确")
    }

    /// v2.8.5：提交模式下单选题点选后自动切下一题（样例第一章共 2 题）。
    /// 当前页用底部按钮状态断言：第 1 题时「上一题」禁用/「下一题」可用，
    /// 切到第 2 题后反转。最后一题点选不再切（状态保持）。
    func testQuizExamModeSingleChoiceAutoAdvances() {
        openQuizFirstChapter()

        let examMode = app.segmentedControls["quiz.modePicker"].buttons["提交"].firstMatch
        XCTAssertTrue(examMode.waitForExistence(timeout: 5), "没有提交模式")
        examMode.tap()

        let previous = app.buttons["quiz.previous"].firstMatch
        let next = app.buttons["quiz.next"].firstMatch
        XCTAssertTrue(previous.waitForExistence(timeout: 5), "没有上一题按钮")
        XCTAssertFalse(previous.isEnabled, "第 1 题时上一题应禁用")
        XCTAssertTrue(next.isEnabled, "第 1 题时下一题应可用")

        let optionA = app.buttons["quiz.option.A"].firstMatch
        XCTAssertTrue(optionA.waitForExistence(timeout: 5), "提交模式没有 A 选项")
        optionA.tap()

        // 点选后应自动切到第 2 题：上一题变可用、下一题变禁用
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline && !(previous.isEnabled && !next.isEnabled) {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertTrue(previous.isEnabled, "提交模式选完没有自动切到下一题（上一题仍禁用）")
        XCTAssertFalse(next.isEnabled, "提交模式选完没有自动切到下一题（下一题仍可用）")
        XCTAssertTrue(staticText(containing: "第 2 / 2 题").exists, "自动切题后题号没有变成第 2 题")

        // 最后一题点选不切：状态保持在第 2 题
        optionA.tap()
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertTrue(previous.isEnabled, "最后一题点选后不应再切题")
        XCTAssertFalse(next.isEnabled, "最后一题点选后不应再切题")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// v2.8.5：练习模式点选选项后绝不自动切题（解析要留给用户看），
    /// 必须停留在本题、确认按钮可用。
    func testQuizPracticeModeDoesNotAutoAdvance() {
        openQuizFirstChapter()

        let previous = app.buttons["quiz.previous"].firstMatch
        let next = app.buttons["quiz.next"].firstMatch
        XCTAssertTrue(previous.waitForExistence(timeout: 5), "没有上一题按钮")
        XCTAssertFalse(previous.isEnabled, "第 1 题时上一题应禁用")

        let optionB = app.buttons["quiz.option.B"].firstMatch
        XCTAssertTrue(optionB.waitForExistence(timeout: 5), "没有 B 选项")
        optionB.tap()

        Thread.sleep(forTimeInterval: 1.0)
        XCTAssertFalse(previous.isEnabled, "练习模式选完自动切题了（应停留在本题）")
        XCTAssertTrue(next.isEnabled, "练习模式选完自动切题了（应停留在本题）")
        XCTAssertTrue(staticText(containing: "第 1 / 2 题").exists, "练习模式选完题号变了")

        let confirm = app.buttons["quiz.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "练习模式没有确认按钮")
        XCTAssertTrue(confirm.isEnabled, "选了选项后确认按钮仍不可用")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// v2.8.4：答题页横滑切题——左滑下一题、右滑上一题（样例第一章共 2 题）。
    /// 用元素级 swipeLeft/swipeRight（与 QuizJump 分页测试同款已验证手法）；
    /// 坐标 press-drag 在 iPhone 上拖幅刚好卡在分页阈值边上、会弹回不切题
    /// （第三轮 CI 实测），不用。
    func testQuizSwipeSwitchesQuestion() {
        openQuizFirstChapter()
        XCTAssertTrue(staticText(containing: "第 1 / 2 题").waitForExistence(timeout: 5), "答题页不在第 1 题")

        let pager = element("quiz.questionArea")
        XCTAssertTrue(pager.waitForExistence(timeout: 5), "答题页没有分页区")

        // 左滑 → 第 2 题
        pager.swipeLeft()
        XCTAssertTrue(staticText(containing: "第 2 / 2 题").waitForExistence(timeout: 5), "左滑后没有切到第 2 题")
        XCTAssertTrue(element("quiz.stem").exists, "切题后没有题干")

        // 最后一题继续左滑不能越界：仍停在第 2 题
        pager.swipeLeft()
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertTrue(staticText(containing: "第 2 / 2 题").exists, "最后一题左滑越界了")

        // 右滑 → 回到第 1 题
        pager.swipeRight()
        XCTAssertTrue(staticText(containing: "第 1 / 2 题").waitForExistence(timeout: 5), "右滑后没有回到第 1 题")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    // MARK: - v2.9.0 错题本 / 收藏

    private func goBack() {
        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "没有返回按钮")
        back.tap()
    }

    /// 从答题页返回并等转场真正完成（题干元素消失）再继续。
    /// CI 模拟器负载高时导航转场可能拖数秒，转场未完就点下一页的
    /// 入口会丢导航（v2.9.0 首跑两条新测试即栽于此，录屏为证）。
    private func goBackFromSession() {
        goBack()
        let stem = element("quiz.stem")
        let gone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: stem)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 25), .completed,
                       "返回后答题页迟迟没有退出")
    }

    private func tapHomeEntry(_ identifier: String, _ name: String) {
        let entry = element(identifier)
        for _ in 0..<5 where !entry.exists {
            app.swipeUp()
            _ = entry.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "刷题首页没有\(name)入口")
        entry.tap()
    }

    /// 在选项重排的错题会话里按选项文字点正确项（位置不可知，只能认文字）。
    private func tapCorrectOptionByText() {
        let correct = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "有计划地促进受教育者身心发展")
        ).firstMatch
        XCTAssertTrue(correct.waitForExistence(timeout: 5), "错题会话里找不到正确选项")
        correct.tap()
        let confirm = app.buttons["quiz.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "错题会话没有确认按钮")
        XCTAssertTrue(confirm.isEnabled, "错题会话选了选项后确认按钮仍不可用")
        confirm.tap()
        XCTAssertTrue(staticText(containing: "回答正确").waitForExistence(timeout: 5), "错题重练应显示回答正确")
    }

    /// v2.9.0 错题本：章节里答错 → 错题本出现该题 → 重练连对 2 次
    /// （中间隔一次「再做一遍」重开会话）→ 已掌握移出错题本（空状态）。
    func testQuizWrongBookCollectsAndMasters() {
        openQuizFirstChapter()

        // 第 1 题（单选，答案 A）选 B 答错
        let optionB = app.buttons["quiz.option.B"].firstMatch
        XCTAssertTrue(optionB.waitForExistence(timeout: 5), "没有 B 选项")
        optionB.tap()
        let confirm = app.buttons["quiz.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "没有确认按钮")
        confirm.tap()
        XCTAssertTrue(staticText(containing: "回答错误").waitForExistence(timeout: 5), "选错后没有显示回答错误")

        // 回刷题首页 → 进错题本，该题应在列表里
        goBackFromSession()
        tapHomeEntry("quiz.wrongBookEntry", "错题本")
        let row = element("quiz.wrongBook.row.sample-beisong-001")
        XCTAssertTrue(row.waitForExistence(timeout: 15), "答错后错题本里没有该题")
        let start = element("quiz.wrongBook.start")
        XCTAssertTrue(start.waitForExistence(timeout: 15), "错题本没有开始重练入口")
        start.tap()
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 15), "错题重练没有打开答题页")

        // 第 1 次重排连对：答对后完成本组 → 再做一遍（新会话、重新洗牌）
        tapCorrectOptionByText()
        let finish = app.buttons["quiz.primary"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "错题会话没有完成本组按钮")
        finish.tap()
        let again = app.buttons["再做一遍"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 5), "总结卡没有再做一遍")
        again.tap()
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 5), "再做一遍后没有回到答题页")

        // 第 2 次答对 → 已掌握
        tapCorrectOptionByText()

        // 回错题本：该题应已移出，显示空状态
        goBackFromSession()
        XCTAssertTrue(element("quiz.wrongBook.empty").waitForExistence(timeout: 15), "连对 2 次后错题没有移出错题本")
        XCTAssertFalse(element("quiz.wrongBook.row.sample-beisong-001").exists, "已掌握的题还留在错题本里")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// v2.9.0 收藏：答题页星标收藏 → 首页收藏计数 → 收藏列表可见、
    /// 点行进答题页 → 列表里取消收藏后移出（空状态）。
    func testQuizFavoriteToggleAndList() {
        openQuizFirstChapter()

        let favorite = app.buttons["quiz.favoriteButton"].firstMatch
        XCTAssertTrue(favorite.waitForExistence(timeout: 5), "答题页没有收藏按钮")
        XCTAssertEqual(favorite.label, "收藏", "初始应为未收藏状态")
        favorite.tap()
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline && favorite.label != "取消收藏" {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertEqual(favorite.label, "取消收藏", "点收藏后按钮状态没有切换")

        goBackFromSession()
        tapHomeEntry("quiz.favoritesEntry", "收藏")
        let start = element("quiz.favorites.start")
        XCTAssertTrue(start.waitForExistence(timeout: 15), "收藏列表没有打开（开始练收藏题行未出现）")
        let row = element("quiz.favorites.row.sample-beisong-001")
        XCTAssertTrue(row.waitForExistence(timeout: 15), "收藏列表里没有刚收藏的题")

        // 点行进答题页重练
        staticText(containing: "下列哪一项最能体现教育的目的性").tap()
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 15), "从收藏列表点行没有打开答题页")
        goBackFromSession()

        // 列表里取消收藏 → 移出、空状态
        let remove = app.buttons["quiz.favorites.remove.sample-beisong-001"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 15), "收藏列表里没有取消收藏按钮")
        remove.tap()
        XCTAssertTrue(element("quiz.favorites.empty").waitForExistence(timeout: 15), "取消收藏后没有显示空状态")
        XCTAssertFalse(element("quiz.favorites.row.sample-beisong-001").exists, "取消收藏后题目还留在列表里")
        add(XCTAttachment(screenshot: app.screenshot()))
    }
}
