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
        // 入口在首页上部（错题本/收藏在做题模式上方）。从章节返回时
        // 列表可能停在下方：小步拖动回顶部找，整屏 swipe 会越过入口。
        let win = app.windows.firstMatch
        for _ in 0..<14 where !entry.isHittable {
            let start = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            let end = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            start.press(forDuration: 0.05, thenDragTo: end)
            _ = entry.waitForExistence(timeout: 1)
        }
        for _ in 0..<8 where !entry.isHittable {
            let start = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            let end = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            start.press(forDuration: 0.05, thenDragTo: end)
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

    // MARK: - v2.13.6 做题模式（顺序 / 随机 / 专项 / 模考 / 统计 / 导出）

    private func openQuizHome() {
        let quizTab = app.buttons["刷题"].firstMatch
        XCTAssertTrue(quizTab.waitForExistence(timeout: 15), "没有「刷题」入口")
        quizTab.tap()
    }

    private func tapModeEntry(_ identifier: String, _ name: String) {
        let entry = element(identifier)
        for _ in 0..<6 where !entry.exists {
            app.swipeUp()
            _ = entry.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "刷题首页没有\(name)入口")
        entry.tap()
    }

    /// 顺序练：教基样例 4 题一组，做到第 2 题退出，再进接着第 2 题。
    func testQuizSequenceResumesPosition() {
        openQuizHome()
        tapModeEntry("quiz.mode.sequence", "顺序练")
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10), "顺序练没有打开")
        XCTAssertTrue(staticText(containing: "第 1 / 4 题").waitForExistence(timeout: 5),
                      "顺序练不在第 1 题")
        let next = app.buttons["quiz.next"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 5), "没有下一题按钮")
        next.tap()
        XCTAssertTrue(staticText(containing: "第 2 / 4 题").waitForExistence(timeout: 5),
                      "顺序练没有切到第 2 题")
        add(XCTAttachment(screenshot: app.screenshot()))

        goBackFromSession()
        tapModeEntry("quiz.mode.sequence", "顺序练")
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10), "顺序练二次打开失败")
        XCTAssertTrue(staticText(containing: "第 2 / 4 题").waitForExistence(timeout: 5),
                      "顺序练没有续上次位置（应停在第 2 题）")
    }

    /// 随机练：全库抽题进答题页，标记与跳过可用。
    func testQuizRandomPracticeMarkAndSkip() {
        openQuizHome()
        tapModeEntry("quiz.mode.random", "随机练")
        let start = app.buttons["quiz.random.start"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10), "随机练没有开始按钮")
        start.tap()
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10), "随机练没有打开答题页")

        let mark = app.buttons["quiz.markButton"].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 5), "答题页没有标记按钮")
        mark.tap()
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline && mark.label != "取消标记" {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertEqual(mark.label, "取消标记", "标记后按钮状态没有切换")

        let skip = app.buttons["quiz.skip"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 5), "答题页没有跳过按钮")
        skip.tap()
        XCTAssertTrue(staticText(containing: "第 2 /").waitForExistence(timeout: 5),
                      "跳过后没有去下一题")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// 专项练：单选筛选（样例单选共 4 道）进答题页并逐题判分。
    func testQuizSpecialFilterSingleChoice() {
        openQuizHome()
        tapModeEntry("quiz.mode.special", "专项练")
        let typePicker = app.segmentedControls["quiz.special.type"]
        XCTAssertTrue(typePicker.waitForExistence(timeout: 10), "专项练没有题型筛选")
        typePicker.buttons["单选"].firstMatch.tap()
        let matchedButton = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "符合 4 道")).firstMatch
        for _ in 0..<4 where !matchedButton.exists {
            app.swipeUp()
            _ = matchedButton.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(matchedButton.waitForExistence(timeout: 5),
                      "单选筛选数量不对（样例单选应为 4 道）")
        let start = app.buttons["quiz.special.start"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5), "专项练没有开始按钮")
        start.tap()
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10), "专项练没有打开答题页")
        XCTAssertTrue(staticText(containing: "第 1 / 4 题").waitForExistence(timeout: 5),
                      "专项练题量不对")
        let optionA = app.buttons["quiz.option.A"].firstMatch
        XCTAssertTrue(optionA.waitForExistence(timeout: 5), "专项练没有 A 选项")
        optionA.tap()
        let confirm = app.buttons["quiz.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "专项练没有确认按钮")
        confirm.tap()
        XCTAssertTrue(element("quiz.result").waitForExistence(timeout: 5),
                      "专项练确认后没有判题结果")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// 计时模考全流程：组卷（教基样例 4 题）→ 标记/跳过/答题卡 →
    /// 交卷 → 成绩单 → 逐题回顾。
    func testQuizMockExamFullFlow() {
        openQuizHome()
        tapModeEntry("quiz.mode.mock", "计时模考")
        let start = app.buttons["quiz.mock.start"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10), "模考没有开始按钮")
        start.tap()
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10), "模考没有打开答题页")
        XCTAssertTrue(element("quiz.mock.countdown").waitForExistence(timeout: 5),
                      "模考没有倒计时")
        XCTAssertTrue(staticText(containing: "第 1 / 4 题").waitForExistence(timeout: 5),
                      "模考题量不对（教基样例应为 4 题）")

        // 第 1 题标记待复查，再跳过到第 2 题
        let mark = app.buttons["quiz.markButton"].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 5), "模考没有标记按钮")
        mark.tap()
        let skip = app.buttons["quiz.skip"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 5), "模考没有跳过按钮")
        skip.tap()
        XCTAssertTrue(staticText(containing: "第 2 / 4 题").waitForExistence(timeout: 5),
                      "模考跳过后没有去下一题")

        // 第 2 题选 A（多选题不自动切），答题卡跳到第 4 题选 A
        let optionA = app.buttons["quiz.option.A"].firstMatch
        XCTAssertTrue(optionA.waitForExistence(timeout: 5), "模考没有 A 选项")
        optionA.tap()
        let answerCard = app.buttons["quiz.answerCardButton"].firstMatch
        XCTAssertTrue(answerCard.waitForExistence(timeout: 5), "模考没有答题卡按钮")
        answerCard.tap()
        let fourth = app.buttons["quiz.answerCard.4"].firstMatch
        XCTAssertTrue(fourth.waitForExistence(timeout: 5), "答题卡没有第 4 题")
        add(XCTAttachment(screenshot: app.screenshot()))
        fourth.tap()
        XCTAssertTrue(staticText(containing: "第 4 / 4 题").waitForExistence(timeout: 5),
                      "答题卡没有跳到第 4 题")
        optionA.tap()

        // 交卷（有未答题先确认）
        let submit = app.buttons["quiz.submit"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 5), "模考没有交卷按钮")
        submit.tap()
        let stillSubmit = app.buttons["仍要提交"].firstMatch
        if stillSubmit.waitForExistence(timeout: 3) {
            stillSubmit.tap()
        }

        // 成绩单弹出：分数 + 章节分布 + 逐题回顾
        XCTAssertTrue(element("quiz.mock.report.score").waitForExistence(timeout: 10),
                      "交卷后没有成绩单分数")
        XCTAssertTrue(staticText(containing: "按章节对错分布").waitForExistence(timeout: 5),
                      "成绩单没有章节分布")
        add(XCTAttachment(screenshot: app.screenshot()))
        let review = app.buttons["quiz.mock.report.review"].firstMatch
        for _ in 0..<4 where !review.exists {
            app.swipeUp()
            _ = review.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(review.waitForExistence(timeout: 5), "成绩单没有逐题回顾")
        review.tap()
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10),
                      "逐题回顾没有打开")
        XCTAssertTrue(element("quiz.result").waitForExistence(timeout: 5),
                      "逐题回顾没有判题结果")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// 学习统计页可打开（总览/趋势/薄弱章节分区都在）。
    func testQuizStatsPageOpens() {
        openQuizHome()
        tapModeEntry("quiz.mode.stats", "学习统计")
        XCTAssertTrue(staticText(containing: "近 14 天趋势").waitForExistence(timeout: 10),
                      "统计页没有趋势区")
        let weak = staticText(containing: "薄弱章节")
        for _ in 0..<5 where !weak.exists {
            app.swipeUp()
            _ = weak.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(weak.waitForExistence(timeout: 5),
                      "统计页没有薄弱章节区")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// 错题本导出入口：答错一题后错题本工具栏出现导出菜单。
    func testQuizWrongBookExportEntry() {
        openQuizFirstChapter()
        let optionB = app.buttons["quiz.option.B"].firstMatch
        XCTAssertTrue(optionB.waitForExistence(timeout: 5), "没有 B 选项")
        optionB.tap()
        let confirm = app.buttons["quiz.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "没有确认按钮")
        confirm.tap()
        XCTAssertTrue(staticText(containing: "回答错误").waitForExistence(timeout: 5),
                      "选错后没有显示回答错误")
        goBackFromSession()
        tapHomeEntry("quiz.wrongBookEntry", "错题本")
        let export = element("quiz.wrongBook.export")
        XCTAssertTrue(export.waitForExistence(timeout: 10), "错题本没有导出入口")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    // MARK: - iPhone 布局（特大字号下底栏不竖排、题干/选项不被盖）
    //
    // 回归背景：iPhone 顺序练截图里底部四按钮文字竖排、按钮区过高，
    // 题干上下被裁、选项被底栏盖。本组用 App 内最大字号（特大
    // extraLarge）重开，断言真实 frame：按钮单行（宽>高）、高度合理、
    // 同排不重叠且在窗口内；题干与选项 A 完整落在底栏上方。
    // 本类同时在 iPhone job 与 iPad job 跑，两端都应成立。

    private func relaunchExtraLarge() {
        app.terminate()
        app.launchArguments = ["-uitest-quiz-reset", "-display.fontSize", "extraLarge",
                               "-uitest-clear-compare-basket"]
        app.launch()
        dismissUpdateAlertIfNeeded()
    }

    /// 滚到入口可点为止（特大字号下刷题首页更长，入口可能在首屏下方）。
    private func tapEntryWhenHittable(_ identifier: String, _ name: String) {
        let entry = element(identifier)
        // 小步拖动找入口：整屏 swipeUp 在特大字号下容易划过头。
        let win = app.windows.firstMatch
        for _ in 0..<14 where !entry.isHittable {
            let start = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            let end = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            start.press(forDuration: 0.05, thenDragTo: end)
            _ = entry.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "刷题首页没有\(name)入口")
        XCTAssertTrue(entry.isHittable, "\(name)入口滚不到可点位置")
        entry.tap()
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 断言底部四按钮布局，返回底栏顶边 y（按钮最小 minY）。
    @discardableResult
    private func assertBottomBarLayout() -> CGFloat {
        let window = app.windows.firstMatch.frame
        let ids = ["quiz.previous", "quiz.confirm", "quiz.skip", "quiz.next"]
        var frames: [String: CGRect] = [:]
        for id in ids {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10), "底栏没有 \(id) 按钮")
            let frame = button.frame
            frames[id] = frame
            // 单行文字：横向按钮宽应大于高；竖排时宽窄高大，此断言会红。
            XCTAssertGreaterThan(frame.width, frame.height,
                                 "\(id) 宽 \(frame.width) ≤ 高 \(frame.height)，疑似文字竖排")
            // 高度合理：不许被竖排文字撑高，也不许塌成不可点。
            XCTAssertLessThanOrEqual(frame.height, 72,
                                     "\(id) 高度 \(frame.height) 过高，底栏被撑大")
            XCTAssertGreaterThanOrEqual(frame.height, 36,
                                        "\(id) 高度 \(frame.height) 过矮，不好点")
            // 完整落在窗口内（左右不溢出、底部不被窗口裁掉）。
            XCTAssertGreaterThanOrEqual(frame.minX, window.minX - 1,
                                        "\(id) 左边溢出窗口")
            XCTAssertLessThanOrEqual(frame.maxX, window.maxX + 1,
                                     "\(id) 右边溢出窗口")
            XCTAssertLessThanOrEqual(frame.maxY, window.maxY + 1,
                                     "\(id) 底部溢出窗口")
        }
        // 四按钮同排（中心 y 对齐）且横向互不重叠、顺序左→右。
        let ordered = ids.compactMap { frames[$0] }
        XCTAssertEqual(ordered.count, ids.count, "底栏按钮 frame 不全")
        if let first = ordered.first {
            for frame in ordered {
                XCTAssertLessThanOrEqual(abs(frame.midY - first.midY), 2,
                                         "底栏按钮不在同一排")
            }
        }
        for (left, right) in zip(ordered, ordered.dropFirst()) {
            XCTAssertLessThanOrEqual(left.maxX, right.minX + 1,
                                     "底栏相邻按钮横向重叠")
        }
        return ordered.map(\.minY).min() ?? window.maxY
    }

    /// 题干与选项 A 完整在导航栏下方、底栏上方，且选项 A 可点。
    private func assertStemAndOptionAClearOfBottomBar(bottomBarTop: CGFloat) {
        let stem = element("quiz.stem")
        XCTAssertTrue(stem.waitForExistence(timeout: 10), "答题页没有题干")
        let navBar = app.navigationBars.firstMatch
        XCTAssertTrue(navBar.waitForExistence(timeout: 5), "答题页没有导航栏")
        XCTAssertGreaterThanOrEqual(stem.frame.minY, navBar.frame.maxY - 1,
                                    "题干被导航栏/信息栏盖住（题干顶 \(stem.frame.minY) < 导航栏底 \(navBar.frame.maxY)）")
        XCTAssertLessThanOrEqual(stem.frame.maxY, bottomBarTop + 1,
                                 "题干下半被底栏盖住")
        XCTAssertGreaterThan(stem.frame.width, stem.frame.height,
                             "题干 frame 宽≤高，疑似被横向挤压")

        let optionA = app.buttons["quiz.option.A"].firstMatch
        XCTAssertTrue(optionA.waitForExistence(timeout: 10), "答题页没有 A 选项")
        XCTAssertGreaterThanOrEqual(optionA.frame.minY, stem.frame.maxY - 1,
                                    "选项 A 与题干重叠")
        XCTAssertLessThanOrEqual(optionA.frame.maxY, bottomBarTop + 1,
                                 "选项 A 被底栏盖住（选项底 \(optionA.frame.maxY) > 底栏顶 \(bottomBarTop)）")
        XCTAssertTrue(optionA.isHittable, "选项 A 不可点（被遮挡）")
    }

    /// 顺序练（自定义信息栏 + 底栏）：特大字号下全套布局断言，
    /// 并验末选项能滚到底栏上方（不被盖住滚不出来）。
    func testQuizSequenceLayoutExtraLargeFont() {
        relaunchExtraLarge()
        openQuizHome()
        tapEntryWhenHittable("quiz.mode.sequence", "顺序练")
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10),
                      "顺序练没有打开")

        // 信息栏单行不挤压：标题与「全科第 N 题」都是宽>高的单行。
        for text in ["顺序练", "全科第 1 题"] {
            let label = app.staticTexts[text].firstMatch
            XCTAssertTrue(label.waitForExistence(timeout: 5),
                          "信息栏没有「\(text)」")
            XCTAssertGreaterThan(label.frame.width, label.frame.height,
                                 "信息栏「\(text)」疑似竖排/被挤压")
            XCTAssertLessThanOrEqual(label.frame.height, 40,
                                     "信息栏「\(text)」高度异常，疑似换行")
        }

        let bottomBarTop = assertBottomBarLayout()
        assertStemAndOptionAClearOfBottomBar(bottomBarTop: bottomBarTop)
        attachScreenshot("顺序练答题页-特大字号")

        // 末选项（D）应能完整滚到底栏上方：内容已全显时直接成立，
        // 否则在题区内上拖滚动再验（被底栏盖住滚不出来则红）。
        let optionD = app.buttons["quiz.option.D"].firstMatch
        XCTAssertTrue(optionD.waitForExistence(timeout: 10), "答题页没有 D 选项")
        let win = app.windows.firstMatch
        for _ in 0..<4 where optionD.frame.maxY > bottomBarTop + 1 {
            let start = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
            let end = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
            start.press(forDuration: 0.05, thenDragTo: end)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertLessThanOrEqual(optionD.frame.maxY, bottomBarTop + 1,
                                 "末选项滚不到底栏上方，被底栏盖住")
        XCTAssertTrue(optionD.isHittable, "末选项滚出后仍不可点")
        attachScreenshot("顺序练答题页-末选项滚出-特大字号")
    }

    /// 章节答题页（模式/范围双分段信息栏 + 底栏）：特大字号下
    /// 信息栏不盖题干、底栏单行、题干与选项 A 不被盖。
    func testQuizChapterLayoutExtraLargeFont() {
        relaunchExtraLarge()
        openQuizHome()
        tapEntryWhenHittable("quiz.category.ch-edu-1", "教基第一章")
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10),
                      "章节答题页没有打开")

        let modePicker = app.segmentedControls["quiz.modePicker"].firstMatch
        let filterPicker = app.segmentedControls["quiz.filterPicker"].firstMatch
        XCTAssertTrue(modePicker.waitForExistence(timeout: 5), "没有模式分段")
        XCTAssertTrue(filterPicker.waitForExistence(timeout: 5), "没有范围分段")
        XCTAssertLessThanOrEqual(modePicker.frame.height, 60,
                                 "模式分段高度异常，信息栏被撑高")
        XCTAssertLessThanOrEqual(filterPicker.frame.height, 60,
                                 "范围分段高度异常，信息栏被撑高")
        let stem = element("quiz.stem")
        XCTAssertLessThanOrEqual(filterPicker.frame.maxY, stem.frame.minY + 1,
                                 "信息栏盖住题干")

        let bottomBarTop = assertBottomBarLayout()
        assertStemAndOptionAClearOfBottomBar(bottomBarTop: bottomBarTop)
        attachScreenshot("章节答题页-特大字号")
    }
}
