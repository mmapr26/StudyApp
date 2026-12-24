import XCTest
import UIKit

/// v2.8.0 刷题 UI 测试：iPad 与 iPhone 都跑这一组。
/// 用 -uitest-quiz-reset 清空刷题进度并切回自写样例题，保证结果确定。
final class QuizUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = ["-uitest-disable-update-check", "-uitest-quiz-reset", "-display.fontSize", "standard", "-display.textColor", "default",
                               "-autoFreq.enabled", "YES", "-uitest-clear-compare-basket"]
        app.launch()
        dismissUpdateAlertIfNeeded()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    private func dismissUpdateAlertIfNeeded() {
        // 本文件每次启动都带 -uitest-disable-update-check，更新弹窗不可能出现；
        // 只做即时检查，不再每条用例白等 2 秒（18 条 × 重试 3 次 = 108 秒）。
        let alert = app.alerts.firstMatch
        if alert.exists, alert.buttons["稍后"].exists {
            alert.buttons["稍后"].tap()
        }
    }

    /// 截图附件成功即删（失败保留）：不删的话 xcresult 随用例数膨胀、上传变慢。
    private func shot() {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .deleteOnSuccess
        add(attachment)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func staticText(containing text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// 分页答题区同 identifier 每页一份，取当前页可点的那个。
    private func hittableButton(_ identifier: String) -> XCUIElement {
        let all = app.buttons.matching(
            NSPredicate(format: "identifier == %@", identifier))
        for i in 0..<all.count {
            let el = all.element(boundBy: i)
            if el.exists && el.isHittable { return el }
        }
        return all.firstMatch
    }

    private func openQuizFirstChapter() {
        let quizTab = app.buttons["刷题"].firstMatch
        XCTAssertTrue(quizTab.waitForExistence(timeout: 15), "没有「刷题」入口")
        quizTab.tap()

        let category = app.buttons["quiz.category.ch-edu-1"].firstMatch
        // iPhone 上头部卡片较长，第一章可能在首屏下方，List 未渲染时不在无障碍树里。
        // 启动屏补齐后真实分辨率下行 exists 时中心可能正落在底部 Tab 栏，
        // exists 就 tap 会点中 Tab 不导航；滚到可点再 tap。
        scrollUntilHittable(category, "教基第一章分类")
        category.tap()

        let stem = element("quiz.stem")
        XCTAssertTrue(stem.waitForExistence(timeout: 10), "答题页没有题干")
        XCTAssertTrue(staticText(containing: "样例").waitForExistence(timeout: 5), "样例题没有显示出来")
    }

    func testQuizPracticeWrongAnswerShowsExplanationAndAnswerCard() {
        openQuizFirstChapter()

        let optionB = hittableButton("quiz.option.B")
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
        shot()
    }

    func testQuizExamModeSubmitShowsResult() {
        openQuizFirstChapter()

        let examMode = app.segmentedControls["quiz.modePicker"].buttons["提交"].firstMatch
        XCTAssertTrue(examMode.waitForExistence(timeout: 5), "没有提交模式")
        examMode.tap()

        let optionA = hittableButton("quiz.option.A")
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

        let optionA = hittableButton("quiz.option.A")
        XCTAssertTrue(optionA.waitForExistence(timeout: 5), "提交模式没有 A 选项")
        optionA.tap()

        // 点选后应自动切到第 2 题：上一题变可用、下一题变禁用
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline && !(previous.isEnabled && !next.isEnabled) {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertTrue(previous.isEnabled, "提交模式选完没有自动切到下一题（上一题仍禁用）")
        XCTAssertFalse(next.isEnabled, "提交模式选完没有自动切到下一题（下一题仍可用）")
        XCTAssertTrue(staticText(containing: "第 2 / 2 题").waitForExistence(timeout: 5), "自动切题后题号没有变成第 2 题")

        // 最后一题点选不切：状态保持在第 2 题。
        // 必须重新取当前页可点实例：optionA 是第 1 页的 A，切题后已离屏，
        // 对离屏元素 tap 会触发滚回可见/点错页，长等甚至直接失败。
        hittableButton("quiz.option.A").tap()
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertTrue(previous.isEnabled, "最后一题点选后不应再切题")
        XCTAssertFalse(next.isEnabled, "最后一题点选后不应再切题")
        shot()
    }

    /// v2.8.5：练习模式点选选项后绝不自动切题（解析要留给用户看），
    /// 必须停留在本题、确认按钮可用。
    func testQuizPracticeModeDoesNotAutoAdvance() {
        openQuizFirstChapter()

        let previous = app.buttons["quiz.previous"].firstMatch
        let next = app.buttons["quiz.next"].firstMatch
        XCTAssertTrue(previous.waitForExistence(timeout: 5), "没有上一题按钮")
        XCTAssertFalse(previous.isEnabled, "第 1 题时上一题应禁用")

        let optionB = hittableButton("quiz.option.B")
        XCTAssertTrue(optionB.waitForExistence(timeout: 5), "没有 B 选项")
        optionB.tap()

        Thread.sleep(forTimeInterval: 1.0)
        XCTAssertFalse(previous.isEnabled, "练习模式选完自动切题了（应停留在本题）")
        XCTAssertTrue(next.isEnabled, "练习模式选完自动切题了（应停留在本题）")
        XCTAssertTrue(staticText(containing: "第 1 / 2 题").waitForExistence(timeout: 5), "练习模式选完题号变了")

        let confirm = app.buttons["quiz.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "练习模式没有确认按钮")
        XCTAssertTrue(confirm.isEnabled, "选了选项后确认按钮仍不可用")
        shot()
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

        // 左滑 → 第 2 题（题号文本相邻页也有，另用上一题可用性钉真实页）
        pager.swipeLeft()
        XCTAssertTrue(staticText(containing: "第 2 / 2 题").waitForExistence(timeout: 5), "左滑后没有切到第 2 题")
        let previous = app.buttons["quiz.previous"].firstMatch
        let prevDeadline = Date().addingTimeInterval(5)
        while Date() < prevDeadline && !previous.isEnabled {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertTrue(previous.isEnabled, "左滑后仍停在第 1 题（上一题仍禁用）")
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 5), "切题后没有题干")

        // 最后一题继续左滑不能越界：仍停在第 2 题
        pager.swipeLeft()
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertTrue(staticText(containing: "第 2 / 2 题").waitForExistence(timeout: 5), "最后一题左滑越界了")

        // 右滑 → 回到第 1 题
        pager.swipeRight()
        XCTAssertTrue(staticText(containing: "第 1 / 2 题").waitForExistence(timeout: 5), "右滑后没有回到第 1 题")
        let backDeadline = Date().addingTimeInterval(5)
        while Date() < backDeadline && previous.isEnabled {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertFalse(previous.isEnabled, "右滑后仍停在第 2 题（上一题仍可用）")
        shot()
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
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed,
                       "返回后答题页迟迟没有退出")
    }

    private func tapHomeEntry(_ identifier: String, _ name: String) {
        let entry = element(identifier)
        // 入口在首页上部（错题本/收藏在做题模式上方）。从章节返回时
        // 列表可能停在下方：小步拖动回顶部找，整屏 swipe 会越过入口。
        let win = app.windows.firstMatch
        for _ in 0..<10 where !entry.isHittable {
            let start = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            let end = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            start.press(forDuration: 0.05, thenDragTo: end)
            _ = entry.waitForExistence(timeout: 0.5)
        }
        for _ in 0..<6 where !entry.isHittable {
            let start = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            let end = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            start.press(forDuration: 0.05, thenDragTo: end)
            _ = entry.waitForExistence(timeout: 0.5)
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
        let optionB = hittableButton("quiz.option.B")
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
        shot()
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

        // 点行进答题页重练（行 identifier 点按，不点纯文本题干）
        row.tap()
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 15), "从收藏列表点行没有打开答题页")
        goBackFromSession()

        // 列表里取消收藏 → 移出、空状态
        let remove = app.buttons["quiz.favorites.remove.sample-beisong-001"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 15), "收藏列表里没有取消收藏按钮")
        remove.tap()
        XCTAssertTrue(element("quiz.favorites.empty").waitForExistence(timeout: 15), "取消收藏后没有显示空状态")
        XCTAssertFalse(element("quiz.favorites.row.sample-beisong-001").exists, "取消收藏后题目还留在列表里")
        shot()
    }

    // MARK: - v2.13.6 做题模式（顺序 / 随机 / 专项 / 模考 / 统计 / 导出）

    private func openQuizHome() {
        let quizTab = app.buttons["刷题"].firstMatch
        XCTAssertTrue(quizTab.waitForExistence(timeout: 15), "没有「刷题」入口")
        quizTab.tap()
    }

    private func tapModeEntry(_ identifier: String, _ name: String) {
        let entry = element(identifier)
        // 同 openQuizFirstChapter：真实分辨率下 exists≠可点，滚到可点再 tap。
        scrollUntilHittable(entry, "\(name)入口")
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
        shot()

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
        shot()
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
        // 整屏 swipeUp 带惯性会把目标甩过屏顶且越滚越远；小步方向感知滚动。
        scrollUntilExists(matchedButton, "符合 4 道")
        XCTAssertTrue(matchedButton.waitForExistence(timeout: 5),
                      "单选筛选数量不对（样例单选应为 4 道）")
        let start = app.buttons["quiz.special.start"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5), "专项练没有开始按钮")
        scrollUntilHittable(start, "专项练开始按钮")
        start.tap()
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10), "专项练没有打开答题页")
        XCTAssertTrue(staticText(containing: "第 1 / 4 题").waitForExistence(timeout: 5),
                      "专项练题量不对")
        let optionA = hittableButton("quiz.option.A")
        XCTAssertTrue(optionA.waitForExistence(timeout: 5), "专项练没有 A 选项")
        optionA.tap()
        let confirm = app.buttons["quiz.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "专项练没有确认按钮")
        confirm.tap()
        XCTAssertTrue(element("quiz.result").waitForExistence(timeout: 5),
                      "专项练确认后没有判题结果")
        shot()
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
        let optionA = hittableButton("quiz.option.A")
        XCTAssertTrue(optionA.waitForExistence(timeout: 5), "模考没有 A 选项")
        optionA.tap()
        let answerCard = app.buttons["quiz.answerCardButton"].firstMatch
        XCTAssertTrue(answerCard.waitForExistence(timeout: 5), "模考没有答题卡按钮")
        answerCard.tap()
        let fourth = app.buttons["quiz.answerCard.4"].firstMatch
        XCTAssertTrue(fourth.waitForExistence(timeout: 5), "答题卡没有第 4 题")
        shot()
        fourth.tap()
        XCTAssertTrue(staticText(containing: "第 4 / 4 题").waitForExistence(timeout: 5),
                      "答题卡没有跳到第 4 题")
        // 重新取第 4 题可点实例：optionA 是第 2 题的 A，已离屏（同上）。
        hittableButton("quiz.option.A").tap()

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
        shot()
        let review = app.buttons["quiz.mock.report.review"].firstMatch
        scrollUntilHittable(review, "逐题回顾")
        XCTAssertTrue(review.waitForExistence(timeout: 5), "成绩单没有逐题回顾")
        review.tap()
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10),
                      "逐题回顾没有打开")
        XCTAssertTrue(element("quiz.result").waitForExistence(timeout: 5),
                      "逐题回顾没有判题结果")
        shot()
    }

    /// 学习统计页可打开（总览/趋势/薄弱章节分区都在）。
    func testQuizStatsPageOpens() {
        openQuizHome()
        tapModeEntry("quiz.mode.stats", "学习统计")
        XCTAssertTrue(staticText(containing: "近 14 天趋势").waitForExistence(timeout: 10),
                      "统计页没有趋势区")
        let weak = staticText(containing: "薄弱章节")
        scrollUntilExists(weak, "薄弱章节")
        XCTAssertTrue(weak.waitForExistence(timeout: 5),
                      "统计页没有薄弱章节区")
        shot()
    }

    /// 错题本导出入口：答错一题后错题本工具栏出现导出菜单。
    func testQuizWrongBookExportEntry() {
        openQuizFirstChapter()
        let optionB = hittableButton("quiz.option.B")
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
        shot()
    }

    // MARK: - v2.13.10 章节随机刷题（抽 20/30 · 提交后错题分析）
    //
    // 样例教基第一章只有 2 题：选 20 或 30 都应明示实际抽 2 题。
    // 两题答案分别为 A（单选）与 ABC（多选），只选 B 必错，
    // 且与随机顺序无关，结果确定。

    private func openChapterRandomSetup() {
        openQuizFirstChapter()
        let entry = element("quiz.chapterRandom.entry")
        XCTAssertTrue(entry.waitForExistence(timeout: 10),
                      "章节答题页没有本章随机刷题入口")
        // 导航转场未结束时 isHittable 可能短暂为 false，轮询等。
        let entryDeadline = Date().addingTimeInterval(5)
        while Date() < entryDeadline && !entry.isHittable {
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(entry.isHittable, "本章随机刷题入口不可点")
        entry.tap()
        XCTAssertTrue(element("quiz.chapterRandom.actualCount")
            .waitForExistence(timeout: 10), "章节随机设置页没有实际题数")
    }

    /// 小步拖动把目标滚到可点（整屏 swipeUp 带惯性容易把目标甩过
    /// 屏顶、之后越滚越远；按目标 frame 相对窗口的位置决定拖向，
    /// 过冲了能拖回来）。目标不存在（List 懒加载未渲染）时向下找。
    private func scrollUntilHittable(_ target: XCUIElement, _ name: String) {
        let win = app.windows.firstMatch
        for _ in 0..<10 where !target.isHittable {
            let frame = target.exists ? target.frame : .zero
            // 目标已在屏顶上方：反向小步拖回；其余情况向下找。
            let overshot = target.exists && frame.midY < win.frame.minY + 120
            let start = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.5, dy: overshot ? 0.40 : 0.72))
            let end = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.5, dy: overshot ? 0.62 : 0.50))
            start.press(forDuration: 0.05, thenDragTo: end)
            _ = target.waitForExistence(timeout: 0.25)
        }
        XCTAssertTrue(target.waitForExistence(timeout: 5), "滚不到\(name)")
        XCTAssertTrue(target.isHittable, "\(name)滚不到可点位置 frame=\(target.frame)")
    }

    /// 纯文本滚到可见：staticText 非交互、isHittable 恒 false，
    /// 不能用 scrollUntilHittable（硬化时误改，章节随机报告页
    /// 「按题型归类」等文本滚到哪都不可点、必红）。
    /// 判据：exists 且 frame 与窗口中段（扣导航栏/底栏）相交。
    private func scrollUntilExists(_ target: XCUIElement, _ name: String) {
        let win = app.windows.firstMatch
        func visible() -> Bool {
            guard target.exists else { return false }
            let f = target.frame
            return f.maxY > win.frame.minY + 90 && f.minY < win.frame.maxY - 90
                && f.maxX > win.frame.minX && f.minX < win.frame.maxX
        }
        for _ in 0..<10 where !visible() {
            let overshot = target.exists
                && target.frame.maxY < win.frame.minY + 90
            let start = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.5, dy: overshot ? 0.40 : 0.72))
            let end = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.5, dy: overshot ? 0.62 : 0.50))
            start.press(forDuration: 0.05, thenDragTo: end)
            _ = target.waitForExistence(timeout: 0.25)
        }
        XCTAssertTrue(target.waitForExistence(timeout: 5), "滚不到\(name)")
        XCTAssertTrue(visible(), "\(name)滚不到可见位置 frame=\(target.frame)")
    }

    /// 全流程：选 20→改 30（实际仍 2 题并明示不足）→开始→标记/跳过→
    /// 答题不即时判→提交→成绩+错题分析（题型/知识点归类、错题明细）→
    /// 一键重练错题（逐题判分）。
    func testQuizChapterRandomSubmitReportAndRetryWrong() {
        openChapterRandomSetup()
        XCTAssertTrue(staticText(containing: "本章共 2 题，本次实际抽 2 题")
            .waitForExistence(timeout: 5), "默认 20 题时实际题数不对")

        let countPicker = app.segmentedControls["quiz.chapterRandom.count"]
        XCTAssertTrue(countPicker.waitForExistence(timeout: 5), "没有题量选择")
        countPicker.buttons["30 题"].firstMatch.tap()
        XCTAssertTrue(staticText(containing: "本章题量不足，按实际量抽")
            .waitForExistence(timeout: 5), "选 30 题时没有明示题量不足按实际量抽")
        XCTAssertTrue(staticText(containing: "本次实际抽 2 题").waitForExistence(timeout: 5),
                      "选 30 题时实际题数不是 2")

        let start = app.buttons["quiz.chapterRandom.start"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5), "没有开始随机刷题按钮")
        start.tap()
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10),
                      "章节随机没有打开答题页")
        XCTAssertTrue(staticText(containing: "第 1 / 2 题").waitForExistence(timeout: 5),
                      "章节随机题量不对（实际应为 2 题）")
        XCTAssertTrue(element("quiz.chapterRandom.elapsed").waitForExistence(timeout: 5),
                      "章节随机没有用时显示")

        // 标记待复查 + 跳过到下一题，再回上一题作答。
        let mark = app.buttons["quiz.markButton"].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 5), "章节随机没有标记按钮")
        mark.tap()
        let markDeadline = Date().addingTimeInterval(5)
        while Date() < markDeadline && mark.label != "取消标记" {
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertEqual(mark.label, "取消标记", "标记后按钮状态没有切换")
        let skip = app.buttons["quiz.skip"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 5), "章节随机没有跳过按钮")
        skip.tap()
        XCTAssertTrue(staticText(containing: "第 2 / 2 题").waitForExistence(timeout: 5),
                      "跳过后没有去下一题")
        let previous = app.buttons["quiz.previous"].firstMatch
        XCTAssertTrue(previous.waitForExistence(timeout: 5), "没有上一题按钮")
        // 等翻页动画落定（上一题可点）再点，不固定 sleep
        let prevDeadline = Date().addingTimeInterval(3)
        while Date() < prevDeadline && !previous.isHittable {
            Thread.sleep(forTimeInterval: 0.2)
        }
        previous.tap()
        XCTAssertTrue(staticText(containing: "第 1 / 2 题").waitForExistence(timeout: 5),
                      "没有回到第 1 题")

        // 只选 B 必错；提交前不即时判分（无结果、无解析）。
        // 分页 TabView 每页一份同 identifier，firstMatch 可能是相邻页；
        // 取可点的那个（当前页）。
        let optionB = hittableButton("quiz.option.B")
        XCTAssertTrue(optionB.waitForExistence(timeout: 5), "没有 B 选项")
        scrollUntilHittable(optionB, "B 选项")
        optionB.tap()
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertFalse(element("quiz.result").exists,
                       "提交前就即时判分了（出现了判题结果）")
        XCTAssertFalse(staticText(containing: "回答错误").exists,
                       "提交前就显示回答错误")
        XCTAssertFalse(staticText(containing: "回答正确").exists,
                       "提交前就显示回答正确")

        // 主动提交（还有 1 题未答，先确认）。
        let submit = app.buttons["quiz.submit"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 5), "没有提交按钮")
        submit.tap()
        let stillSubmit = app.buttons["仍要提交"].firstMatch
        if stillSubmit.waitForExistence(timeout: 3) {
            stillSubmit.tap()
        }

        // 成绩 + 错题分析：分数、正确率、用时、错题进错题本明示。
        XCTAssertTrue(element("quiz.chapterRandom.report.score")
            .waitForExistence(timeout: 10), "提交后没有成绩分数")
        XCTAssertTrue(staticText(containing: "正确率").waitForExistence(timeout: 5),
                      "成绩页没有正确率")
        XCTAssertTrue(staticText(containing: "错题已自动加入错题本")
            .waitForExistence(timeout: 5), "成绩页没有明示错题已进错题本")
        scrollUntilExists(staticText(containing: "按题型归类"), "按题型归类")
        scrollUntilExists(staticText(containing: "按知识点归类"), "按知识点归类")
        scrollUntilExists(staticText(containing: "错题分析（"), "错题分析区")
        scrollUntilExists(staticText(containing: "我的答案："), "错题的我的答案")
        scrollUntilExists(staticText(containing: "正确答案："), "错题的正确答案")
        scrollUntilExists(staticText(containing: "解析："), "错题解析")
        shot()

        // 一键重练错题：进错题重练会话，逐题确认判分。
        let retry = app.buttons["quiz.chapterRandom.retryWrong"].firstMatch
        scrollUntilHittable(retry, "一键重练错题按钮")
        retry.tap()
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10),
                      "重练错题没有打开答题页")
        XCTAssertTrue(staticText(containing: "错题重练").waitForExistence(timeout: 5),
                      "重练会话标题不对")
        let optionA = hittableButton("quiz.option.A")
        XCTAssertTrue(optionA.waitForExistence(timeout: 5), "重练会话没有 A 选项")
        scrollUntilHittable(optionA, "重练会话 A 选项")
        optionA.tap()
        let confirm = app.buttons["quiz.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "重练会话没有确认按钮")
        XCTAssertTrue(confirm.isEnabled, "重练选了选项后确认按钮仍不可用")
        confirm.tap()
        XCTAssertTrue(element("quiz.result").waitForExistence(timeout: 5),
                      "重练确认后没有判题结果")
        shot()
    }

    /// 记录回看 + 错题进错题本：提交后重启 App（不清数据），
    /// 错题本里有本组错题，章节设置页能回看本次成绩记录。
    func testQuizChapterRandomRecordAndWrongBookPersist() {
        openChapterRandomSetup()
        let start = app.buttons["quiz.chapterRandom.start"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5), "没有开始随机刷题按钮")
        start.tap()
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10),
                      "章节随机没有打开答题页")
        let submit = app.buttons["quiz.submit"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 5), "没有提交按钮")
        submit.tap()
        let stillSubmit = app.buttons["仍要提交"].firstMatch
        if stillSubmit.waitForExistence(timeout: 3) {
            stillSubmit.tap()
        }
        XCTAssertTrue(element("quiz.chapterRandom.report.score")
            .waitForExistence(timeout: 10), "提交后没有成绩分数")

        // 重启不清数据：记录与错题本都应还在。
        app.terminate()
        app.launchArguments = ["-uitest-disable-update-check", "-display.fontSize", "standard", "-display.textColor", "default",
                               "-autoFreq.enabled", "YES", "-uitest-clear-compare-basket"]
        app.launch()
        dismissUpdateAlertIfNeeded()
        openQuizHome()

        tapHomeEntry("quiz.wrongBookEntry", "错题本")
        XCTAssertTrue(element("quiz.wrongBook.row.sample-beisong-001")
            .waitForExistence(timeout: 15), "章节随机错题没有进错题本")
        XCTAssertTrue(element("quiz.wrongBook.row.sample-beisong-002")
            .waitForExistence(timeout: 5), "章节随机未答题没有进错题本")
        goBack()

        tapEntryWhenHittable("quiz.category.ch-edu-1", "教基第一章")
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10),
                      "章节答题页没有打开")
        let entry = element("quiz.chapterRandom.entry")
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "没有本章随机入口")
        let entryDeadline = Date().addingTimeInterval(5)
        while Date() < entryDeadline && !entry.isHittable {
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(entry.isHittable, "本章随机入口不可点")
        entry.tap()
        // 记录行文字在 NavigationLink label 内，子 staticText 不可点；
        // 按行 identifier 前缀查按钮滚到可点再 tap，文本断言保留。
        XCTAssertTrue(staticText(containing: "所选 20 题 · 实际 2 题")
            .waitForExistence(timeout: 10), "本章随机记录行文案不对")
        let recordRow = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@",
                        "quiz.chapterRandom.record.")).firstMatch
        scrollUntilHittable(recordRow, "本章随机记录行")
        recordRow.tap()
        XCTAssertTrue(element("quiz.chapterRandom.report.score")
            .waitForExistence(timeout: 10), "回看记录没有成绩分数")
        scrollUntilExists(staticText(containing: "错题分析（"), "回看的错题分析区")
        shot()
    }

    // MARK: - iPhone 布局（特大字号下底栏不竖排、题干/选项不被盖）
    //
    // 回归背景：iPhone 顺序练截图里底部四按钮文字竖排、按钮区过高，
    // 题干上下被裁、选项被底栏盖。本组用 App 内最大字号（特大
    // extraLarge）重开，断言真实 frame：按钮单行（宽>高）、高度合理、
    // 同排不重叠且在窗口内；题干与选项 A 完整落在底栏上方。
    // 本类同时在 iPhone job 与 iPad job 跑，两端都应成立。

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func relaunchExtraLarge() {
        app.terminate()
        // 迁移标记必须带：全新安装首启时 DisplaySettings.init 会把
        // 字号改写（iPhone 强制标准 / 存量特大降标准），不带标记时
        // -display.fontSize extraLarge 可能被迁移吃掉、特大没真生效，
        // 布局断言就测了个寂寞（且结果随用例执行顺序漂移）。
        app.launchArguments = ["-uitest-disable-update-check", "-uitest-quiz-reset", "-display.fontSize", "extraLarge",
                               "-display.phoneFontShrinkMigrated", "YES",
                               "-display.fontMaxMigrated", "YES",
                               "-display.textColor", "default",
                               "-autoFreq.enabled", "YES",
                               "-uitest-clear-compare-basket"]
        app.launch()
        dismissUpdateAlertIfNeeded()
    }

    /// 滚到入口可点为止（特大字号下刷题首页更长，入口可能在首屏下方）。
    /// 小步拖动 + 过冲反向拖回（见 scrollUntilHittable），整屏
    /// swipeUp 带惯性在特大字号下容易把入口甩过屏顶。
    private func tapEntryWhenHittable(_ identifier: String, _ name: String) {
        let entry = element(identifier)
        scrollUntilHittable(entry, "\(name)入口")
        entry.tap()
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .deleteOnSuccess
        add(attachment)
    }

    /// 等元素 frame 稳定（导航转场/布局动画未结束时 frame 还在变，
    /// 直接量会量到中间态）。连续两次采样一致即视为稳定，上限 3 秒。
    private func waitForStableFrame(_ element: XCUIElement) {
        var last = element.frame
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.15)
            let current = element.frame
            if current == last { return }
            last = current
        }
    }

    /// 断言底部四按钮布局，返回底栏顶边 y（按钮最小 minY）。
    @discardableResult
    private func assertBottomBarLayout(primaryId: String = "quiz.confirm") -> CGFloat {
        let window = app.windows.firstMatch.frame
        let ids = ["quiz.previous", primaryId, "quiz.skip", "quiz.next"]
        // 高度上限按设备分开：iPad 特大不钳制（1.25× 再叠 regular
        // 宽 1.07，底栏字约 20pt + 上下内边距 24 + bordered 样式
        // 自身内衬与 xxLarge 控件度量），72 的手机口径在 iPad 上
        // 是贴线值、量到样式内衬差异就红；88 仍能拦住三字竖排
        // （竖排高约 3×20+24+内衬 > 95）。iPhone 特大钳制 1.12×，
        // 维持 72。
        let heightCap: CGFloat = isPad ? 88 : 72
        var frames: [String: CGRect] = [:]
        for id in ids {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10), "底栏没有 \(id) 按钮")
            waitForStableFrame(button)
            let frame = button.frame
            frames[id] = frame
            if id == "quiz.skip" && !isPad {
                // compact 跳过是纯图标窄钮（固定 44 宽、无文字可竖排），
                // 宽>高不是它的防回归口径；验点按宽与不被撑成竖条。
                XCTAssertGreaterThanOrEqual(frame.width, 44,
                                            "跳过钮宽 \(frame.width) < 44，不好点")
                XCTAssertGreaterThan(frame.width, frame.height * 0.75,
                                     "跳过钮宽 \(frame.width) 远小于高 \(frame.height)，疑似被挤成竖条")
            } else {
                // 单行文字：横向按钮宽应大于高；竖排时宽窄高大，此断言会红。
                XCTAssertGreaterThan(frame.width, frame.height,
                                     "\(id) 宽 \(frame.width) ≤ 高 \(frame.height)，疑似文字竖排")
            }
            // 高度合理：不许被竖排文字撑高，也不许塌成不可点。
            XCTAssertLessThanOrEqual(frame.height, heightCap,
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

    /// 把题区内容小步滚动，直到目标完整落在底栏上方且可点。
    /// 内容本就全显时直接成立；小屏/特大字号下首屏放不下属正常，
    /// 防遮挡的核心是「能滚出来且不被底栏盖住滚不出来」，不是
    /// 「首屏必须全显」。过冲（目标被甩到屏顶上方）时反向拖回。
    private func scrollClearOfBottomBar(_ target: XCUIElement,
                                        bottomBarTop: CGFloat, _ name: String) {
        let win = app.windows.firstMatch
        for _ in 0..<10
        where !(target.frame.maxY <= bottomBarTop + 1 && target.isHittable) {
            let overshot = target.frame.maxY < win.frame.minY + 120
            let start = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.5, dy: overshot ? 0.40 : 0.58))
            let end = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.5, dy: overshot ? 0.55 : 0.44))
            start.press(forDuration: 0.05, thenDragTo: end)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertLessThanOrEqual(target.frame.maxY, bottomBarTop + 1,
                                 "\(name)滚不到底栏上方，被底栏盖住 frame=\(target.frame) 底栏顶=\(bottomBarTop)")
        XCTAssertTrue(target.isHittable, "\(name)滚出后仍不可点 frame=\(target.frame)")
    }

    /// 题干在导航栏下方不被盖、选项 A 能完整滚到底栏上方且可点。
    private func assertStemAndOptionAClearOfBottomBar(bottomBarTop: CGFloat) {
        let stem = element("quiz.stem")
        XCTAssertTrue(stem.waitForExistence(timeout: 10), "答题页没有题干")
        waitForStableFrame(stem)
        let navBar = app.navigationBars.firstMatch
        XCTAssertTrue(navBar.waitForExistence(timeout: 5), "答题页没有导航栏")
        XCTAssertGreaterThanOrEqual(stem.frame.minY, navBar.frame.maxY - 1,
                                    "题干被导航栏/信息栏盖住（题干顶 \(stem.frame.minY) < 导航栏底 \(navBar.frame.maxY)）")
        XCTAssertGreaterThan(stem.frame.width, stem.frame.height,
                             "题干 frame 宽≤高，疑似被横向挤压")

        let optionA = hittableButton("quiz.option.A")
        XCTAssertTrue(optionA.waitForExistence(timeout: 10), "答题页没有 A 选项")
        XCTAssertGreaterThanOrEqual(optionA.frame.minY, stem.frame.maxY - 1,
                                    "选项 A 与题干重叠")
        scrollClearOfBottomBar(optionA, bottomBarTop: bottomBarTop, "选项 A")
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
        // 题号不写死（续做位置/题库量变化时文案随之变），按前缀找。
        for label in [app.staticTexts["顺序练"].firstMatch,
                      staticText(containing: "全科第")] {
            XCTAssertTrue(label.waitForExistence(timeout: 5),
                          "信息栏缺标题/全科题号")
            XCTAssertGreaterThan(label.frame.width, label.frame.height,
                                 "信息栏「\(label.label)」疑似竖排/被挤压")
            // iPad 特大信息栏字约 20pt、单行高约 24；44 仍拦得住
            // 换行成两行（约 48），又不贴线量样式内衬。
            XCTAssertLessThanOrEqual(label.frame.height, isPad ? 44 : 40,
                                     "信息栏「\(label.label)」高度异常，疑似换行")
        }

        let bottomBarTop = assertBottomBarLayout()
        assertStemAndOptionAClearOfBottomBar(bottomBarTop: bottomBarTop)
        attachScreenshot("顺序练答题页-特大字号")

        // 末选项（D）应能完整滚到底栏上方（小步拖、过冲拖回，
        // 见 scrollClearOfBottomBar；被底栏盖住滚不出来则红）。
        let optionD = hittableButton("quiz.option.D")
        XCTAssertTrue(optionD.waitForExistence(timeout: 10), "答题页没有 D 选项")
        scrollClearOfBottomBar(optionD, bottomBarTop: bottomBarTop, "末选项")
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
        // 分段控件高度随 dynamicTypeSize 走（iPad 特大 xxLarge），
        // 60 是贴线值；64 仍拦得住信息栏被撑高一截。
        XCTAssertLessThanOrEqual(modePicker.frame.height, 64,
                                 "模式分段高度异常，信息栏被撑高")
        XCTAssertLessThanOrEqual(filterPicker.frame.height, 64,
                                 "范围分段高度异常，信息栏被撑高")
        let stem = element("quiz.stem")
        waitForStableFrame(stem)
        XCTAssertLessThanOrEqual(filterPicker.frame.maxY, stem.frame.minY + 2,
                                 "信息栏盖住题干")

        let bottomBarTop = assertBottomBarLayout()
        assertStemAndOptionAClearOfBottomBar(bottomBarTop: bottomBarTop)
        attachScreenshot("章节答题页-特大字号")
    }

    /// 章节随机新页面特大字号：入口行单行不竖排、设置页题量分段与
    /// 开始按钮不溢出窗口、答题页底栏（提交）单行、题干选项不被盖、
    /// 提交后成绩分数完整在窗口内。
    func testQuizChapterRandomLayoutExtraLargeFont() {
        relaunchExtraLarge()
        openQuizHome()
        tapEntryWhenHittable("quiz.category.ch-edu-1", "教基第一章")
        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10),
                      "章节答题页没有打开")

        let window = app.windows.firstMatch.frame
        let entry = element("quiz.chapterRandom.entry")
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "没有本章随机入口")
        waitForStableFrame(entry)
        XCTAssertGreaterThan(entry.frame.width, entry.frame.height,
                             "本章随机入口疑似竖排/被挤压")
        XCTAssertLessThanOrEqual(entry.frame.height, isPad ? 88 : 72,
                                 "本章随机入口高度异常，信息栏被撑高")
        XCTAssertTrue(entry.isHittable, "本章随机入口不可点（被遮挡）")
        entry.tap()

        let actual = element("quiz.chapterRandom.actualCount")
        XCTAssertTrue(actual.waitForExistence(timeout: 10), "设置页没有实际题数")
        XCTAssertGreaterThanOrEqual(actual.frame.minX, window.minX - 1,
                                    "实际题数左边溢出窗口")
        XCTAssertLessThanOrEqual(actual.frame.maxX, window.maxX + 1,
                                 "实际题数右边溢出窗口")
        let countPicker = app.segmentedControls["quiz.chapterRandom.count"]
            .firstMatch
        XCTAssertTrue(countPicker.waitForExistence(timeout: 5), "设置页没有题量分段")
        XCTAssertLessThanOrEqual(countPicker.frame.height, 64,
                                 "题量分段高度异常")
        XCTAssertLessThanOrEqual(countPicker.frame.maxX, window.maxX + 1,
                                 "题量分段右边溢出窗口")
        let start = app.buttons["quiz.chapterRandom.start"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5), "设置页没有开始按钮")
        XCTAssertGreaterThanOrEqual(start.frame.height, 36, "开始按钮过矮不好点")
        XCTAssertLessThanOrEqual(start.frame.maxX, window.maxX + 1,
                                 "开始按钮右边溢出窗口")
        attachScreenshot("章节随机设置页-特大字号")
        start.tap()

        XCTAssertTrue(element("quiz.stem").waitForExistence(timeout: 10),
                      "章节随机答题页没有打开")
        let bottomBarTop = assertBottomBarLayout(primaryId: "quiz.submit")
        assertStemAndOptionAClearOfBottomBar(bottomBarTop: bottomBarTop)
        attachScreenshot("章节随机答题页-特大字号")

        let submit = app.buttons["quiz.submit"].firstMatch
        submit.tap()
        let stillSubmit = app.buttons["仍要提交"].firstMatch
        if stillSubmit.waitForExistence(timeout: 3) {
            stillSubmit.tap()
        }
        let score = element("quiz.chapterRandom.report.score")
        XCTAssertTrue(score.waitForExistence(timeout: 10), "提交后没有成绩分数")
        XCTAssertGreaterThanOrEqual(score.frame.minX, window.minX - 1,
                                    "成绩分数左边溢出窗口")
        XCTAssertLessThanOrEqual(score.frame.maxX, window.maxX + 1,
                                 "成绩分数右边溢出窗口")
        // 「0 分」大字号下宽高比本就接近 1（iPad 特大字约 54pt），
        // 宽>高是贴线断言；竖排时宽约一字、高度数倍，0.9 倍率
        // 仍拦得住，又不跟字形度量较劲。
        XCTAssertGreaterThan(score.frame.width, score.frame.height * 0.9,
                             "成绩分数疑似竖排/被挤压")
        attachScreenshot("章节随机成绩页-特大字号")
    }
}
