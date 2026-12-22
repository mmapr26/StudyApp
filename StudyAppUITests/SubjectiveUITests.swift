import XCTest

/// 主观题入口 UI 测试（v2.13.8，iPad + iPhone 双端跑）：
/// -uitest-subjective-seed 注入 8 道自写样例主观题（不提交真实数据），
/// 验刷题页主观题入口可见 → 章节列表（体育章节 + 未分类区、题量/已背）
/// → 题型筛选 → 题目列表 → 详情答案默认遮挡 → 点「看答案」展开
/// （填空按段对应 + 来源标注）→ 自评已背 + 收藏 → 只看未背·模糊过滤
/// → 重启 App 后自评标记仍在（本地持久化）。
/// 另验公开包无数据时入口进空状态不崩。
final class SubjectiveUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    private func launch(seed: Bool, reset: Bool) {
        var arguments = ["-display.fontSize", "standard",
                         "-uitest-clear-compare-basket"]
        if seed { arguments.append("-uitest-subjective-seed") }
        if reset { arguments.append("-uitest-subjective-reset") }
        app.launchArguments = arguments
        app.launch()
        dismissUpdateAlertIfNeeded()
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
        app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// 滚到元素可点为止（刷题首页较长，主观题入口可能在首屏下方）。
    private func scrollToHittable(_ target: XCUIElement) {
        var attempts = 0
        while !target.isHittable, attempts < 6 {
            app.swipeUp()
            attempts += 1
        }
    }

    private func openSubjectiveHome() {
        let quizTab = app.buttons["刷题"].firstMatch
        XCTAssertTrue(quizTab.waitForExistence(timeout: 15), "没有「刷题」入口")
        quizTab.tap()
        let entry = element("quiz.subjectiveEntry")
        // 入口在刷题首页首屏下方，List 懒加载行不在无障碍树里，
        // 先逐屏上滑找它（实测 iPhone 首屏只有头部/科目/错题收藏）。
        var attempts = 0
        while !entry.exists, attempts < 8 {
            app.swipeUp()
            attempts += 1
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 5),
                      "刷题页没有主观题入口")
        scrollToHittable(entry)
        XCTAssertTrue(entry.isHittable, "主观题入口不可点")
        add(XCTAttachment(screenshot: app.screenshot()))
        entry.tap()
    }

    func testSubjectiveFlowMaskRevealRateAndPersistence() {
        launch(seed: true, reset: true)
        openSubjectiveHome()

        // 章节列表：头部统计 + 体育章节 + 未分类区。
        XCTAssertTrue(element("subjective.headerMeta").waitForExistence(timeout: 10),
                      "主观题首页没有头部统计")
        XCTAssertTrue(staticText(containing: "共 8 题").exists,
                      "头部题量应为种子 8 题")
        XCTAssertTrue(staticText(containing: "体育章节").exists,
                      "没有体育章节分区")
        XCTAssertTrue(staticText(containing: "未分类").exists,
                      "没有未分类区")
        let schoolGroup = element("subjective.group.chapter-学校体育学")
        XCTAssertTrue(schoolGroup.waitForExistence(timeout: 5),
                      "没有学校体育学章节行")
        XCTAssertTrue(staticText(containing: "已背 0/4").exists,
                      "学校体育学已背进度应为 0/4")
        add(XCTAttachment(screenshot: app.screenshot()))

        // 进章节 → 题型筛选（填空）→ 只剩填空题。
        scrollToHittable(schoolGroup)
        schoolGroup.tap()
        XCTAssertTrue(element("subjective.list").waitForExistence(timeout: 10),
                      "没进题目列表")
        let fillChip = element("subjective.typeFilter.1")
        XCTAssertTrue(fillChip.waitForExistence(timeout: 5), "没有填空筛选")
        fillChip.tap()
        let fillQuestion = element("subjective.question.subj-seed-001")
        XCTAssertTrue(fillQuestion.waitForExistence(timeout: 5),
                      "填空筛选后没有种子填空题")
        XCTAssertFalse(element("subjective.question.subj-seed-002").exists,
                       "填空筛选后不应有名词题")
        add(XCTAttachment(screenshot: app.screenshot()))

        // 详情：答案默认遮挡，看不到答案文字；点「看答案」展开。
        scrollToHittable(fillQuestion)
        fillQuestion.tap()
        XCTAssertTrue(element("subjective.detail").waitForExistence(timeout: 10),
                      "没进主观题详情")
        XCTAssertTrue(staticText(containing: "学校体育的本质功能")
                        .waitForExistence(timeout: 5),
                      "详情没有题干")
        XCTAssertTrue(element("subjective.answerMasked").exists,
                      "答案应默认遮挡")
        XCTAssertFalse(staticText(containing: "增强学生体质").exists,
                       "遮挡状态下不应露出答案")
        add(XCTAttachment(screenshot: app.screenshot()))

        element("subjective.revealAnswer").tap()
        XCTAssertTrue(element("subjective.answer").waitForExistence(timeout: 5),
                      "点看答案后没有展开答案卡")
        XCTAssertTrue(staticText(containing: "增强学生体质").exists,
                      "展开后没有第一空答案")
        XCTAssertTrue(staticText(containing: "体育课").exists,
                      "展开后没有第二空答案（填空按段对应）")
        XCTAssertTrue(element("subjective.source").exists,
                      "展开后没有来源标注")
        add(XCTAttachment(screenshot: app.screenshot()))

        // 自评已背 + 收藏（答案展开后自评行可能在首屏下方，先滚到可点）。
        let memorizedButton = element("subjective.rate.memorized")
        scrollToHittable(memorizedButton)
        memorizedButton.tap()
        let favoriteButton = element("subjective.favorite")
        var favoriteAttempts = 0
        while !favoriteButton.isHittable, favoriteAttempts < 6 {
            app.swipeDown()
            favoriteAttempts += 1
        }
        favoriteButton.tap()

        // 回列表：只看未背·模糊时已背题被过滤掉；切回全部能看到已背标记。
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("subjective.list").waitForExistence(timeout: 10),
                      "返回后不在题目列表")
        element("subjective.statusFilter.1").tap()
        XCTAssertFalse(element("subjective.question.subj-seed-001")
                        .waitForExistence(timeout: 3),
                       "只看未背·模糊时已背题应被过滤")
        element("subjective.statusFilter.0").tap()
        XCTAssertTrue(element("subjective.question.subj-seed-001")
                        .waitForExistence(timeout: 5),
                      "切回全部后已背题应回来")
        XCTAssertTrue(staticText(containing: "已背").exists,
                      "列表行没有已背标记")
        add(XCTAttachment(screenshot: app.screenshot()))

        // 重启（不清自评）：已背标记仍在，证明本地持久化。
        app.terminate()
        launch(seed: true, reset: false)
        openSubjectiveHome()
        XCTAssertTrue(element("subjective.headerMeta").waitForExistence(timeout: 10),
                      "重启后主观题首页没有头部统计")
        XCTAssertTrue(staticText(containing: "已背 1").exists,
                      "重启后已背计数应仍为 1（自评持久化）")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    func testSubjectiveEmptyStateWithoutBundledData() {
        // 公开包无 subjective-bank.json：入口照常显示，进去是空状态不崩。
        launch(seed: false, reset: false)
        openSubjectiveHome()
        XCTAssertTrue(element("subjective.empty").waitForExistence(timeout: 10),
                      "无数据时应显示主观题空状态")
        XCTAssertTrue(staticText(containing: "暂无主观题").exists,
                      "空状态文案不对")
        add(XCTAttachment(screenshot: app.screenshot()))
    }
}
