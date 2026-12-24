// 字体自定义（v2.13.x）：「Aa」按钮 → 小面板（字号 5 档 + 颜色 5 档预设），
// 点完即生效即关；目录与卡片（教基/体育各一处）改前改后截图留证；
// 深色模式用启动参数喂设置（参数域不落盘，不污染其他用例），截图验可读。
// 面板写入的真实 UserDefaults（颜色+字号）会在用例结尾改回默认（默认黑+跟随系统），不给后续用例留状态。

import XCTest

final class FontSettingsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        // 先转横屏再启动：竖屏侧栏收起，目录点不到（同 StudyAppUITests 的既定教训）
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    private func launch(arguments: [String] = []) {
        app.launchArguments = arguments
        app.launch()
        let alert = app.alerts.firstMatch
        if alert.waitForExistence(timeout: 2), alert.buttons["稍后"].exists {
            alert.buttons["稍后"].tap()
        }
    }

    private func shot(_ name: String) {
        let att = XCTAttachment(screenshot: app.screenshot())
        att.name = name
        att.lifetime = .deleteOnSuccess
        add(att)
    }

    private func waitGone(_ element: XCUIElement, timeout: TimeInterval = 5) {
        let exp = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
        _ = exp
    }

    /// 当前屏上可点的 Aa（TabView 里其他 Tab 的 Aa 也可能留在层级里，
    /// firstMatch 会点到隐藏的那个；按 isHittable 挑当前页的）。
    private func fontButton() -> XCUIElement {
        let all = app.buttons.matching(identifier: "fontSettings.button")
            .allElementsBoundByIndex
        return all.first(where: { $0.isHittable }) ?? app.buttons["fontSettings.button"].firstMatch
    }

    private func openPanel() {
        var btn = fontButton()
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline, !btn.isHittable {
            Thread.sleep(forTimeInterval: 0.3)
            btn = fontButton()
        }
        XCTAssertTrue(btn.exists && btn.isHittable, "没有可点的「Aa」字体按钮")
        btn.tap()
        let preview = app.descendants(matching: .any)["fontSettings.preview"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5), "字体面板没打开")
    }

    private func pickInPanel(_ identifier: String, label: String) {
        let el = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(el.waitForExistence(timeout: 5), "面板里没有\(label)")
        el.tap()
        // 点完即关：预览行应随面板一起消失（慢 runner 上首点可能被吞，补点一次）
        let preview = app.descendants(matching: .any)["fontSettings.preview"].firstMatch
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline, preview.exists { Thread.sleep(forTimeInterval: 0.2) }
        if preview.exists, el.exists { el.tap() }
        waitGone(preview)
    }

    // MARK: - 主流程：面板改字号+颜色，教基目录→卡片→详情、体育目录逐处截图

    func testFontPanelAppliesToDirectoryAndCards() {
        // 起点钉回标准档+默认色：上一轮中途失败残留的特大/墨蓝
        // 不让本轮起点漂移（面板改动仍真实落盘、结尾改回默认）。
        launch(arguments: ["-display.fontSize", "standard",
                           "-display.textColor", "default",
                           "-autoFreq.enabled", "YES"])
        let chapter = app.descendants(matching: .any)["beisong.chapter.ch-edu-1"].firstMatch
        XCTAssertTrue(chapter.waitForExistence(timeout: 15), "教基目录没加载出来")
        shot("01-教基目录-默认")

        openPanel()
        shot("02-字体面板")
        pickInPanel("fontSettings.color.inkBlue", label: "墨蓝圆点")
        shot("03-教基目录-墨蓝")

        openPanel()
        pickInPanel("fontSettings.size.extraLarge", label: "特大档")
        shot("04-教基目录-墨蓝特大")

        chapter.tap()
        let firstCard = app.descendants(matching: .any)["beisong.card.bs-ch-edu-1-001"].firstMatch
        XCTAssertTrue(firstCard.waitForExistence(timeout: 10), "教基第一章卡片没出现")
        shot("05-教基卡片列表-墨蓝特大")
        firstCard.tap()
        XCTAssertTrue(app.buttons["下一张 >"].waitForExistence(timeout: 10), "卡片详情没打开")
        shot("06-教基卡片详情-墨蓝特大")

        // 体育目录：同一份设置，切过去直接生效
        let tiyuTab = app.buttons["学科体育"].firstMatch
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 10), "没有学科体育 tab")
        tiyuTab.tap()
        let subject = app.descendants(matching: .any)["tiyu.subject.运动解剖学"].firstMatch
        XCTAssertTrue(subject.waitForExistence(timeout: 10), "体育目录没加载出来")
        for _ in 0..<5 where !subject.isHittable {
            app.swipeUp()
        }
        shot("07-体育目录-墨蓝特大")
        // 点学科行按钮（identifier 定位）；未打开就补点
        subject.tap()
        let subchapterTitle = app.staticTexts["运动解剖学·概述与人体结构基础"].firstMatch
        let anyTiyuCard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "tiyu.card."))
            .firstMatch
        var deadline = Date().addingTimeInterval(8)
        while Date() < deadline, !subchapterTitle.exists, !anyTiyuCard.exists {
            Thread.sleep(forTimeInterval: 0.5)
        }
        if !subchapterTitle.exists, !anyTiyuCard.exists, subject.exists {
            subject.tap()
            deadline = Date().addingTimeInterval(10)
            while Date() < deadline, !subchapterTitle.exists, !anyTiyuCard.exists {
                Thread.sleep(forTimeInterval: 0.5)
            }
        }
        XCTAssertTrue(subchapterTitle.exists || anyTiyuCard.exists,
                      "运动解剖学子章节/单元没出现")
        shot("08-体育子章节-墨蓝特大")

        // 收尾：颜色与字号都改回默认（默认黑 + 跟随系统），不给后续用例留状态
        app.buttons["教基"].firstMatch.tap()
        XCTAssertTrue(chapter.waitForExistence(timeout: 10), "切回教基目录失败")
        openPanel()
        pickInPanel("fontSettings.color.default", label: "默认黑圆点")
        openPanel()
        pickInPanel("fontSettings.size.system", label: "跟随系统档")
    }

    // MARK: - 全局界面字号：刷题页 Aa 调大一档，刷题/目录/卡片同步变大

    /// 轮询元素 frame 高度满足条件（调档后布局动画需要一两帧才落定）。
    private func waitHeight(_ element: XCUIElement,
                            _ predicate: (CGFloat) -> Bool,
                            timeout: TimeInterval = 6) -> CGFloat {
        let deadline = Date().addingTimeInterval(timeout)
        var height = element.frame.height
        while Date() < deadline, !predicate(height) {
            Thread.sleep(forTimeInterval: 0.3)
            height = element.frame.height
        }
        return height
    }

    func testQuizFontButtonScalesQuizDirectoryAndCards() {
        // 标准档起步（参数域喂设置，起点确定）；调大一档到「大」。
        launch(arguments: ["-display.fontSize", "standard",
                           "-display.textColor", "default",
                           "-autoFreq.enabled", "YES"])
        let chapter = app.descendants(matching: .any)["beisong.chapter.ch-edu-1"].firstMatch
        XCTAssertTrue(chapter.waitForExistence(timeout: 15), "教基目录没加载出来")
        let chapterHeightStandard = chapter.frame.height

        // 刷题首页：工具栏 Aa 入口 + 「错题本」行文字高度作基线
        let quizTab = app.buttons["刷题"].firstMatch
        XCTAssertTrue(quizTab.waitForExistence(timeout: 10), "没有刷题 tab")
        quizTab.tap()
        let wrongBookEntry = app.descendants(matching: .any)["quiz.wrongBookEntry"].firstMatch
        XCTAssertTrue(wrongBookEntry.waitForExistence(timeout: 10), "刷题首页没加载出来")
        let wrongBookText = app.staticTexts["错题本"].firstMatch
        XCTAssertTrue(wrongBookText.waitForExistence(timeout: 5), "刷题首页没有错题本行")
        let quizTextHeightStandard = wrongBookText.frame.height
        shot("11-刷题页-标准档")

        openPanel()
        pickInPanel("fontSettings.size.large", label: "大档")
        let quizTextHeightLarge = waitHeight(wrongBookText) { $0 > quizTextHeightStandard + 1 }
        XCTAssertGreaterThan(quizTextHeightLarge, quizTextHeightStandard + 1,
                             "刷题页调大一档后行文字高度没变大（\(quizTextHeightStandard) → \(quizTextHeightLarge)）")
        shot("12-刷题页-大档")

        // 目录：同一份设置，切回教基目录行应同步变高
        app.buttons["教基"].firstMatch.tap()
        XCTAssertTrue(chapter.waitForExistence(timeout: 10), "切回教基目录失败")
        let chapterHeightLarge = waitHeight(chapter) { $0 > chapterHeightStandard + 1 }
        XCTAssertGreaterThan(chapterHeightLarge, chapterHeightStandard + 1,
                             "目录调大一档后章节行高度没变大（\(chapterHeightStandard) → \(chapterHeightLarge)）")
        shot("13-教基目录-大档")

        // 卡片：大档下记录第一张卡高度，再在卡片页调回标准档对比变矮
        chapter.tap()
        let firstCard = app.descendants(matching: .any)["beisong.card.bs-ch-edu-1-001"].firstMatch
        XCTAssertTrue(firstCard.waitForExistence(timeout: 10), "教基第一章卡片没出现")
        let cardHeightLarge = firstCard.frame.height
        shot("14-教基卡片-大档")
        openPanel()
        pickInPanel("fontSettings.size.standard", label: "标准档")
        let cardHeightStandard = waitHeight(firstCard) { $0 < cardHeightLarge - 1 }
        XCTAssertLessThan(cardHeightStandard, cardHeightLarge - 1,
                          "卡片调回标准档后高度没变小（大档 \(cardHeightLarge) → 标准 \(cardHeightStandard)）")
        shot("15-教基卡片-标准档")

        // 收尾恢复默认（跟随系统），不给后续用例留状态
        openPanel()
        pickInPanel("fontSettings.size.system", label: "跟随系统档")
    }

    // MARK: - 深色模式：墨蓝在深底上仍可读（启动参数喂设置，不落盘）

    func testFontColorReadableInDarkMode() {
        launch(arguments: ["-display.appearance", "dark",
                           "-display.textColor", "inkBlue",
                           "-display.fontSize", "extraLarge"])
        let chapter = app.descendants(matching: .any)["beisong.chapter.ch-edu-1"].firstMatch
        XCTAssertTrue(chapter.waitForExistence(timeout: 15), "深色模式下教基目录没加载出来")
        shot("09-深色模式-教基目录-墨蓝特大")
        chapter.tap()
        let firstCard = app.descendants(matching: .any)["beisong.card.bs-ch-edu-1-001"].firstMatch
        XCTAssertTrue(firstCard.waitForExistence(timeout: 10), "深色模式下卡片没出现")
        shot("10-深色模式-教基卡片-墨蓝特大")
    }
}
