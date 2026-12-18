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
        if alert.waitForExistence(timeout: 3), alert.buttons["稍后"].exists {
            alert.buttons["稍后"].tap()
        }
    }

    private func shot(_ name: String) {
        let att = XCTAttachment(screenshot: app.screenshot())
        att.name = name
        att.lifetime = .keepAlways
        add(att)
    }

    private func waitGone(_ element: XCUIElement, timeout: TimeInterval = 5) {
        let exp = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
        _ = exp
    }

    private func fontButton() -> XCUIElement {
        app.buttons["fontSettings.button"].firstMatch
    }

    private func openPanel() {
        let btn = fontButton()
        XCTAssertTrue(btn.waitForExistence(timeout: 10), "没有「Aa」字体按钮")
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
        launch()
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
        // 点行右部避开左侧展开箭头；特大字号下首点偶尔被吞，未打开就补点
        subject.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
        let subchapterTitle = app.staticTexts["运动解剖学·概述与人体结构基础"].firstMatch
        let anyTiyuCard = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "tiyu.card."))
            .firstMatch
        var deadline = Date().addingTimeInterval(8)
        while Date() < deadline, !subchapterTitle.exists, !anyTiyuCard.exists {
            Thread.sleep(forTimeInterval: 0.5)
        }
        if !subchapterTitle.exists, !anyTiyuCard.exists, subject.exists {
            subject.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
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
