// StudyAppUITests.swift
//
// v2.4.3 起的云端自测：每次 push 先在云端 iPad 模拟器里把 App 真点一遍，
// 过了才编译发版——之前三版“写不上”都是发到用户手里才发现，以后这类问题在发版前拦住。
//
// 模拟器验的是手指触摸路径与功能逻辑（落笔真的出墨、工具条拖动不消失），
// 验不了真 Pencil 的手感和压感粗细，那仍是用户在 iPad Pro 12.9（第 6 代）上最后点一下确认。
//
// 注意（2026-12-02 第二轮失败教训，写死在测试里）：
// 1. iPadOS 18 的 TabView 标签栏在顶部，XCTest 里不是 tabBars——别用
//    app.tabBars.buttons["教基"]，它永远找不到。App 默认就是教基 tab，
//    直接等章列表出现就是“教基页已加载”。
// 2. 模拟器默认竖屏时 NavigationSplitView 的侧栏是收起的（只剩“请在左侧选择章节”），
//    章列表根本不在屏幕上。测试一律先转横屏，侧栏才会并排显示出来。

import XCTest

final class StudyAppUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        // 先转横屏再启动：竖屏侧栏收起，章列表点不到
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launch()
        dismissUpdateAlertIfNeeded()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    // MARK: - 小工具

    /// 新版提示弹窗（有新版时才弹）：点“稍后”。没有就不等太久。
    private func dismissUpdateAlertIfNeeded() {
        let alert = app.alerts.firstMatch
        if alert.waitForExistence(timeout: 3),
           alert.buttons["稍后"].exists {
            alert.buttons["稍后"].tap()
        }
    }

    /// 等教基章列表加载出来（横屏侧栏里的第一章）。这是“App 已启动、教基页已加载”的信号。
    private func waitForChapterList(timeout: TimeInterval = 15) -> XCUIElement {
        let chapter = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "第1章 教育与教育学")).firstMatch
        XCTAssertTrue(chapter.waitForExistence(timeout: timeout), "教基章列表没出现（第一章没加载出来）")
        return chapter
    }

    /// 进第一章、点第一张卡（教育的本质与属性），等详情页出来。
    private func openFirstBeisongCard() {
        waitForChapterList().tap()
        let firstCard = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "教育的本质与属性")).firstMatch
        XCTAssertTrue(firstCard.waitForExistence(timeout: 10), "第一张卡没出现")
        firstCard.tap()
    }

    /// 点「编辑」→ 切到「标注」分段，等工具条的「插入」按钮出现（标注模式已开）。
    private func enterAnnotationMode() {
        let edit = app.buttons["编辑"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "「编辑」按钮没出现")
        edit.tap()
        let annotate = app.buttons["标注"]
        XCTAssertTrue(annotate.waitForExistence(timeout: 5), "「标注」分段没出现")
        annotate.tap()
        let insert = app.buttons["插入"]
        XCTAssertTrue(insert.waitForExistence(timeout: 5), "标注工具条没出现")
    }

    /// 读笔画数钩子（工具条里的隐藏 Text，label 是 annotation.strokeCount 的值）。
    private func strokeCount() -> Int {
        Int(app.staticTexts["annotation.strokeCount"].label) ?? 0
    }

    // MARK: - 测试

    /// ① 启动后教基章列表能加载（第一章出现）。
    func testLaunchLoadsBeisongList() {
        let chapter = waitForChapterList()
        XCTAssertTrue(chapter.exists)
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// ② 标注模式下落一笔，笔画数 ≥ 1（v2.4.3 的头号验证：画布移出 ScrollView 后真的能写上）。
    func testAnnotationDrawingProducesInk() {
        openFirstBeisongCard()
        enterAnnotationMode()
        XCTAssertEqual(strokeCount(), 0, "落笔前应为 0 笔")

        // 在卡片中部落一笔（横屏：侧栏在左，x 0.45–0.58 落在详情区，不碰工具条）
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.58))
        start.press(forDuration: 0.1, thenDragTo: end)

        // 收笔后 refresh() 才更新笔画数，轮询等它
        var count = 0
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            count = strokeCount()
            if count >= 1 { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        add(XCTAttachment(screenshot: app.screenshot()))
        XCTAssertGreaterThanOrEqual(count, 1, "落笔后笔画数仍为 0：写不上")
    }

    /// ③ 工具条拖到左上角也不消失、且贴到左边（吸附）。
    func testToolbarDragStaysOnScreenAndSnaps() {
        openFirstBeisongCard()
        enterAnnotationMode()

        let insert = app.buttons["插入"]
        let before = insert.frame
        let window = app.windows.firstMatch
        // press(forDuration:thenDragTo:) 在 XCUIElement 上只接受元素作终点；
        // 拖到屏幕坐标要用 XCUICoordinate 版（起点取工具条中心）
        let start = insert.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.02))
        start.press(forDuration: 0.3, thenDragTo: corner)

        // 松手后工具条仍在屏内（clampedCenter 保证不出屏）
        XCTAssertTrue(insert.waitForExistence(timeout: 3), "工具条拖动后消失了")
        let after = insert.frame
        XCTAssertTrue(after.minX >= 0 && after.minY >= 0 &&
                      after.maxX <= window.frame.width && after.maxY <= window.frame.height,
                      "工具条拖出屏幕外：\(after)")
        // 吸附：拖到左上角后应贴到左边（minX 比拖动前小，且靠近左边缘）
        XCTAssertLessThan(after.minX, before.minX, "工具条没吸附到左边")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// ④ 钢笔：点工具条上的「钢笔」切到钢笔，再落一笔，笔画数 ≥ 1
    /// （v2.4.4：照 OwlLuna 的办法接，PKInkingTool(.fountainPen)；验的是钢笔接线通、能出墨。
    /// 压感粗细变化只能真 Pencil 上验，模拟器手指拖不出来。）
    func testFountainPenDrawingProducesInk() {
        openFirstBeisongCard()
        enterAnnotationMode()
        let fountainPen = app.buttons["钢笔"]
        XCTAssertTrue(fountainPen.waitForExistence(timeout: 5), "工具条上没有「钢笔」")
        fountainPen.tap()
        XCTAssertEqual(strokeCount(), 0, "落笔前应为 0 笔")

        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.58))
        start.press(forDuration: 0.1, thenDragTo: end)

        var count = 0
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            count = strokeCount()
            if count >= 1 { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        add(XCTAttachment(screenshot: app.screenshot()))
        XCTAssertGreaterThanOrEqual(count, 1, "钢笔落笔后笔画数仍为 0：钢笔没接上")
    }
}
