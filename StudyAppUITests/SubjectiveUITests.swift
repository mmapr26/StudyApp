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

    private func launch(seed: Bool, reset: Bool,
                        fontSize: String = "standard") {
        // 迁移标记必须带：全新安装首启时 DisplaySettings.init 会把
        // 字号改写（iPhone 强制标准 / 存量特大降标准），不带标记时
        // -display.fontSize extraLarge 可能被迁移吃掉、特大没真生效。
        var arguments = ["-uitest-disable-update-check", "-display.fontSize", fontSize,
                         "-display.textColor", "default",
                         "-autoFreq.enabled", "YES",
                         "-display.phoneFontShrinkMigrated", "YES",
                         "-display.fontMaxMigrated", "YES",
                         "-uitest-clear-compare-basket"]
        if seed { arguments.append("-uitest-subjective-seed") }
        if reset { arguments.append("-uitest-subjective-reset") }
        app.launchArguments = arguments
        app.launch()
        dismissUpdateAlertIfNeeded()
    }

    private func dismissUpdateAlertIfNeeded() {
        // 启动参数已禁用更新检查，弹窗不可能出现；即时检查即可，不白等 2 秒。
        let alert = app.alerts.firstMatch
        if alert.exists, alert.buttons["稍后"].exists {
            alert.buttons["稍后"].tap()
        }
    }

    private func shot() {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .deleteOnSuccess
        add(attachment)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func staticText(containing text: String) -> XCUIElement {
        app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// 滚到元素可点为止（刷题首页较长，主观题入口可能在首屏下方）。
    /// 小步拖动 + 过冲反向拖回：整屏 swipeUp 带惯性，特大字号下
    /// 首页更长、入口更深，一甩把入口甩过屏顶后越滚越远（双端
    /// 共同失败嫌疑）；按目标 frame 相对窗口的位置决定拖向。
    private func scrollToHittable(_ target: XCUIElement) {
        let win = app.windows.firstMatch
        for _ in 0..<10 where !target.isHittable {
            // 目标中心在窗口上半（被导航栏盖/已过冲）就反向拖回；
            // 旧判据 maxY<60 时目标停在导航栏下沿会越滚越远。
            let overshot = target.exists
                && target.frame.midY < win.frame.midY
            let start = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.5, dy: overshot ? 0.40 : 0.72))
            let end = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.5, dy: overshot ? 0.62 : 0.50))
            start.press(forDuration: 0.05, thenDragTo: end)
            _ = target.waitForExistence(timeout: 0.25)
        }
    }

    private func openSubjectiveHome() {
        let quizTab = app.buttons["刷题"].firstMatch
        XCTAssertTrue(quizTab.waitForExistence(timeout: 15), "没有「刷题」入口")
        quizTab.tap()
        let entry = element("quiz.subjectiveEntry")
        // 入口在刷题首页首屏下方，List 懒加载行不在无障碍树里，
        // 小步拖动找它（实测 iPhone 首屏只有头部/科目/错题收藏；
        // 整屏 swipeUp 易过冲，见 scrollToHittable）。
        scrollToHittable(entry)
        XCTAssertTrue(entry.waitForExistence(timeout: 5),
                      "刷题页没有主观题入口")
        XCTAssertTrue(entry.isHittable, "主观题入口不可点")
        shot()
        entry.tap()
    }

    func testSubjectiveFlowMaskRevealRateAndPersistence() {
        launch(seed: true, reset: true)
        openSubjectiveHome()

        // 章节列表：头部统计 + 体育章节 + 未分类区。
        XCTAssertTrue(element("subjective.headerMeta").waitForExistence(timeout: 10),
                      "主观题首页没有头部统计")
        XCTAssertTrue(staticText(containing: "共 8 题").waitForExistence(timeout: 5),
                      "头部题量应为种子 8 题")
        XCTAssertTrue(staticText(containing: "体育章节").waitForExistence(timeout: 5),
                      "没有体育章节分区")
        XCTAssertTrue(staticText(containing: "未分类").waitForExistence(timeout: 5),
                      "没有未分类区")
        let schoolGroup = element("subjective.group.chapter-学校体育学")
        XCTAssertTrue(schoolGroup.waitForExistence(timeout: 5),
                      "没有学校体育学章节行")
        XCTAssertTrue(staticText(containing: "已背 0/4").waitForExistence(timeout: 5),
                      "学校体育学已背进度应为 0/4")
        shot()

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
        shot()

        // 详情：答案默认遮挡，看不到答案文字；点「看答案」展开。
        scrollToHittable(fillQuestion)
        fillQuestion.tap()
        XCTAssertTrue(element("subjective.detail").waitForExistence(timeout: 10),
                      "没进主观题详情")
        XCTAssertTrue(staticText(containing: "学校体育的本质功能")
                        .waitForExistence(timeout: 5),
                      "详情没有题干")
        XCTAssertTrue(element("subjective.answerMasked").waitForExistence(timeout: 5),
                      "答案应默认遮挡")
        XCTAssertFalse(staticText(containing: "增强学生体质").exists,
                       "遮挡状态下不应露出答案")
        shot()

        let reveal = element("subjective.revealAnswer")
        XCTAssertTrue(reveal.waitForExistence(timeout: 5), "没有看答案按钮")
        scrollToHittable(reveal)
        reveal.tap()
        XCTAssertTrue(element("subjective.answer").waitForExistence(timeout: 5),
                      "点看答案后没有展开答案卡")
        XCTAssertTrue(staticText(containing: "增强学生体质").waitForExistence(timeout: 5),
                      "展开后没有第一空答案")
        XCTAssertTrue(staticText(containing: "体育课").waitForExistence(timeout: 5),
                      "展开后没有第二空答案（填空按段对应）")
        XCTAssertTrue(element("subjective.source").waitForExistence(timeout: 5),
                      "展开后没有来源标注")
        shot()

        // 自评已背 + 收藏（答案展开后自评行可能在首屏下方，先滚到可点）。
        let memorizedButton = element("subjective.rate.memorized")
        scrollToHittable(memorizedButton)
        memorizedButton.tap()
        let favoriteButton = element("subjective.favorite")
        scrollToHittable(favoriteButton)
        XCTAssertTrue(favoriteButton.isHittable, "收藏按钮滚不到可点位置")
        favoriteButton.tap()

        // 回列表：只看未背·模糊时已背题被过滤掉；切回全部能看到已背标记。
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("subjective.list").waitForExistence(timeout: 10),
                      "返回后不在题目列表")
        let statusFilter1 = element("subjective.statusFilter.1")
        XCTAssertTrue(statusFilter1.waitForExistence(timeout: 5), "没有状态筛选")
        scrollToHittable(statusFilter1)
        statusFilter1.tap()
        XCTAssertFalse(element("subjective.question.subj-seed-001")
                        .waitForExistence(timeout: 2),
                       "只看未背·模糊时已背题应被过滤")
        let statusFilter0 = element("subjective.statusFilter.0")
        scrollToHittable(statusFilter0)
        statusFilter0.tap()
        XCTAssertTrue(element("subjective.question.subj-seed-001")
                        .waitForExistence(timeout: 5),
                      "切回全部后已背题应回来")
        XCTAssertTrue(staticText(containing: "已背").waitForExistence(timeout: 5),
                      "列表行没有已背标记")
        shot()

        // 重启（不清自评）：已背标记仍在，证明本地持久化。
        app.terminate()
        launch(seed: true, reset: false)
        openSubjectiveHome()
        XCTAssertTrue(element("subjective.headerMeta").waitForExistence(timeout: 10),
                      "重启后主观题首页没有头部统计")
        XCTAssertTrue(staticText(containing: "已背 1").waitForExistence(timeout: 5),
                      "重启后已背计数应仍为 1（自评持久化）")
        shot()
    }

    func testSubjectiveEmptyStateWithoutBundledData() {
        // 公开包无 subjective-bank.json：入口照常显示，进去是空状态不崩。
        launch(seed: false, reset: false)
        openSubjectiveHome()
        XCTAssertTrue(element("subjective.empty").waitForExistence(timeout: 10),
                      "无数据时应显示主观题空状态")
        XCTAssertTrue(staticText(containing: "暂无主观题").waitForExistence(timeout: 5),
                      "空状态文案不对")
        shot()
    }

    /// 主观题详情页特大字号布局：题干不被导航栏盖、自评三档与
    /// 上下题按钮单行（宽>高）高度合理、同排不重叠、在窗口内。
    func testSubjectiveDetailLayoutExtraLargeFont() {
        launch(seed: true, reset: true, fontSize: "extraLarge")
        openSubjectiveHome()

        let schoolGroup = element("subjective.group.chapter-学校体育学")
        XCTAssertTrue(schoolGroup.waitForExistence(timeout: 10),
                      "没有学校体育学章节行")
        scrollToHittable(schoolGroup)
        XCTAssertTrue(schoolGroup.isHittable, "章节行不可点")
        schoolGroup.tap()
        XCTAssertTrue(element("subjective.list").waitForExistence(timeout: 10),
                      "没进题目列表")

        let firstQuestion = element("subjective.question.subj-seed-001")
        scrollToHittable(firstQuestion)
        XCTAssertTrue(firstQuestion.waitForExistence(timeout: 10),
                      "列表没有种子题")
        XCTAssertTrue(firstQuestion.isHittable, "种子题行不可点")
        firstQuestion.tap()
        XCTAssertTrue(element("subjective.detail").waitForExistence(timeout: 10),
                      "没进主观题详情")

        let window = app.windows.firstMatch.frame
        let stem = element("subjective.stem")
        XCTAssertTrue(stem.waitForExistence(timeout: 10), "详情没有题干")
        // 等导航转场结束再量 frame（连续两次采样一致视为稳定，
        // 上限 3 秒；旧固定 sleep 0.6 在慢 runner 上量到中间态）。
        var lastStemFrame = stem.frame
        let stemDeadline = Date().addingTimeInterval(3)
        while Date() < stemDeadline {
            Thread.sleep(forTimeInterval: 0.15)
            let current = stem.frame
            if current == lastStemFrame { break }
            lastStemFrame = current
        }
        let navBar = app.navigationBars.firstMatch
        XCTAssertTrue(navBar.waitForExistence(timeout: 5), "详情没有导航栏")
        XCTAssertGreaterThanOrEqual(stem.frame.minY, navBar.frame.maxY - 1,
                                    "题干被导航栏盖住")
        XCTAssertLessThanOrEqual(stem.frame.maxX, window.maxX + 1,
                                 "题干右边溢出窗口")
        XCTAssertGreaterThan(stem.frame.width, stem.frame.height,
                             "题干 frame 宽≤高，疑似被横向挤压")
        let stemShot = XCTAttachment(screenshot: app.screenshot())
        stemShot.name = "主观题详情-特大字号"
        stemShot.lifetime = .deleteOnSuccess
        add(stemShot)

        // 滚到自评/上下题区（下一题可用，以它可点为滚到位标志；
        // 小步拖动，内容短时不把自评区甩出屏顶）。
        let next = element("subjective.next")
        scrollToHittable(next)
        XCTAssertTrue(next.waitForExistence(timeout: 10), "详情没有下一题按钮")
        XCTAssertTrue(next.isHittable, "下一题滚不到可点位置（被盖住）")

        // 自评三档 + 上下题：单行、高度合理、窗口内。
        let buttonIds = ["subjective.rate.memorized", "subjective.rate.fuzzy",
                         "subjective.rate.unmemorized",
                         "subjective.prev", "subjective.next"]
        var frames: [String: CGRect] = [:]
        for id in buttonIds {
            let button = element(id)
            XCTAssertTrue(button.waitForExistence(timeout: 10),
                          "详情没有 \(id) 按钮")
            let frame = button.frame
            frames[id] = frame
            XCTAssertGreaterThan(frame.width, frame.height,
                                 "\(id) 宽 \(frame.width) ≤ 高 \(frame.height)，疑似文字竖排")
            XCTAssertLessThanOrEqual(frame.height,
                                     UIDevice.current.userInterfaceIdiom == .pad ? 88 : 64,
                                     "\(id) 高度 \(frame.height) 过高")
            XCTAssertGreaterThanOrEqual(frame.height, 36,
                                        "\(id) 高度 \(frame.height) 过矮，不好点")
            XCTAssertGreaterThanOrEqual(frame.minX, window.minX - 1,
                                        "\(id) 左边溢出窗口")
            XCTAssertLessThanOrEqual(frame.maxX, window.maxX + 1,
                                     "\(id) 右边溢出窗口")
            XCTAssertLessThanOrEqual(frame.maxY, window.maxY + 1,
                                     "\(id) 底部溢出窗口")
        }
        // 上下题同排不重叠；自评三档同排不重叠。
        if let prev = frames["subjective.prev"],
           let nextFrame = frames["subjective.next"] {
            XCTAssertLessThanOrEqual(abs(prev.midY - nextFrame.midY), 2,
                                     "上下题不在同一排")
            XCTAssertLessThanOrEqual(prev.maxX, nextFrame.minX + 1,
                                     "上下题横向重叠")
        }
        let rateFrames = ["subjective.rate.memorized", "subjective.rate.fuzzy",
                          "subjective.rate.unmemorized"]
            .compactMap { frames[$0] }
        XCTAssertEqual(rateFrames.count, 3, "自评三档 frame 不全")
        for (left, right) in zip(rateFrames, rateFrames.dropFirst()) {
            XCTAssertLessThanOrEqual(abs(left.midY - right.midY), 2,
                                     "自评三档不在同一排")
            XCTAssertLessThanOrEqual(left.maxX, right.minX + 1,
                                     "自评三档横向重叠")
        }
        let bottomShot = XCTAttachment(screenshot: app.screenshot())
        bottomShot.name = "主观题详情自评区-特大字号"
        bottomShot.lifetime = .deleteOnSuccess
        add(bottomShot)
    }
}
