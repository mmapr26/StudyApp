import XCTest

/// 肖像显示回归（v2.13.1）：人物总表里有图人物的卡必须出现真实肖像
/// （portrait.image），不能只剩首字占位（portrait.placeholder）。
/// 背景：v2.13.0 真机侧载后 137 张肖像全灭只剩占位，而模拟器与包内计数
/// 核验都正常——这条用例把「图真的显示出来」钉成发版门禁。
final class PortraitUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        // 字号/颜色/autoFreq 钉回默认：字体用例中途失败留下的
        // 特大/墨蓝/关徽标状态不污染本类首屏与肖像断言。
        app.launchArguments = ["-display.fontSize", "standard",
                               "-display.textColor", "default",
                               "-autoFreq.enabled", "YES"]
        app.launch()
        dismissUpdateAlertIfNeeded()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    private func dismissUpdateAlertIfNeeded() {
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

    private func portraitImages() -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "portrait.image")
    }

    /// 教基 → 人物总表（入口在左栏「附录」段、32 章之后，先滚左栏到底）。
    private func openFigures() {
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "人物总表")).firstMatch
        let list = app.descendants(matching: .any)["beisong.chapterList"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 15), "教基左栏列表没出现")
        for _ in 0..<25 where !entry.exists {
            list.swipeUp()
            _ = entry.waitForExistence(timeout: 0.5)
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "滚到底也没找到人物总表入口")
        entry.tap()
    }

    func testFigurePortraitsRenderAsImages() {
        openFigures()
        // 时间线首屏（老子/孔子/普罗泰哥拉/墨子）全员有肖像：真实图元素必须出现
        let images = portraitImages()
        let deadline = Date().addingTimeInterval(20)
        while images.count == 0, Date() < deadline {
            _ = app.staticTexts["老子"].waitForExistence(timeout: 2)
        }
        XCTAssertGreaterThan(images.count, 0, "人物总表首屏一张真实肖像都没渲染出来（全是占位？）")
        shot("人物肖像-时间线首屏")
    }

    func testBehavioristPortraitsRender() {
        openFigures()
        // 切到流派视图
        let school = app.segmentedControls.buttons["流派"].firstMatch
        XCTAssertTrue(school.waitForExistence(timeout: 10), "没有「流派」分段按钮")
        school.tap()
        // 行为主义组（巴甫洛夫/桑代克/华生/托尔曼/斯金纳，全员有肖像）滚进屏幕
        let pavlov = app.staticTexts["巴甫洛夫"].firstMatch
        let rightSide = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.75))
        let rightUp = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.35))
        for _ in 0..<12 where !pavlov.exists {
            rightSide.press(forDuration: 0.05, thenDragTo: rightUp)
            _ = pavlov.waitForExistence(timeout: 0.5)
        }
        XCTAssertTrue(pavlov.waitForExistence(timeout: 10), "流派视图里找不到巴甫洛夫卡片")
        // 等肖像异步解码上屏：这一屏的卡（行为主义 5 人）应有多张真实图
        let images = portraitImages()
        let deadline = Date().addingTimeInterval(15)
        while images.count < 3, Date() < deadline {
            _ = pavlov.waitForExistence(timeout: 0.5)
        }
        XCTAssertGreaterThanOrEqual(images.count, 3,
                                    "行为主义组应有多张真实肖像，实际只有 \(images.count) 张（其余是占位？）")
        shot("人物肖像-流派行为主义")
    }
}
