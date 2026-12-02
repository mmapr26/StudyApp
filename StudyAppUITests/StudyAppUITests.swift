import XCTest

/// StudyApp UI 测试（v2.4.3 起：每次 push main 先在云端 iPad 模拟器里真点真画，过了才发版；
/// 之前三版“写不上”都是发到用户手里才发现——以后这类问题在发版前就拦住）。
///
/// 覆盖：
///  1. 启动 + 教基列表加载（内容在包里、首页不闪退）
///  2. 标注落笔出墨（进一张卡 → 编辑 → 标注 → 落一笔，笔画数 ≥ 1）
///  3. 工具条拖到边上不消失、吸附到边上
/// 注意：标注只在 iPad 上，所以测试必须跑在 iPad 模拟器上（workflow 里找 iPad 设备）。
final class StudyAppUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
        dismissUpdateAlertIfNeeded()
    }

    /// 启动自动检查新版的弹窗（如果弹了）点“稍后”，别挡住后面的操作
    private func dismissUpdateAlertIfNeeded() {
        let alert = app.alerts.firstMatch
        guard alert.waitForExistence(timeout: 3) else { return }
        if alert.buttons["稍后"].exists {
            alert.buttons["稍后"].tap()
        } else {
            alert.buttons.firstMatch.tap()
        }
    }

    /// 第一章标题 / 第一张卡标题（content.json 里真实的第一条；行里还带进度数字，
    /// 所以用 CONTAINS 而不用精确匹配）
    private var firstChapter: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "第1章 教育与教育学")).firstMatch
    }
    private var firstCard: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "教育的本质与属性")).firstMatch
    }

    /// 打开教基第一章第一张卡的详情页
    private func openFirstBeisongCard() {
        let tab = app.tabBars.buttons["教基"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "教基 tab 没出现")
        tab.tap()
        XCTAssertTrue(firstChapter.waitForExistence(timeout: 15), "第一章没加载出来")
        firstChapter.tap()
        XCTAssertTrue(firstCard.waitForExistence(timeout: 15), "第一张卡没加载出来")
        firstCard.tap()
        // 详情页顶栏“上一张 / 下一张”出现 = 进了详情页
        XCTAssertTrue(app.buttons["下一张 >"].waitForExistence(timeout: 10), "没进到卡片详情页")
    }

    /// 进入标注模式（详情页 → 编辑 → 标注分段），工具条出现才算进去了
    private func enterAnnotationMode() {
        let edit = app.buttons["编辑"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "编辑按钮没出现")
        edit.tap()
        let annotate = app.buttons["标注"]
        XCTAssertTrue(annotate.waitForExistence(timeout: 10), "标注分段没出现")
        annotate.tap()
        XCTAssertTrue(app.buttons["插入"].waitForExistence(timeout: 10), "标注工具条没出现")
    }

    /// 1. 启动 + 教基列表加载
    func testLaunchLoadsBeisongList() throws {
        let tab = app.tabBars.buttons["教基"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "教基 tab 没出现")
        tab.tap()
        XCTAssertTrue(firstChapter.waitForExistence(timeout: 15), "第一章没加载出来（内容或启动有问题）")
    }

    /// 2. 标注落笔出墨（v2.4.3 之前三版都写不上）
    func testAnnotationDrawingProducesInk() throws {
        openFirstBeisongCard()
        enterAnnotationMode()
        // 在卡片中部落一笔（模拟器里是手指触摸；画布 drawingPolicy 是 anyInput，手指也出墨）
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.58))
        start.press(forDuration: 0.1, thenDragTo: end)
        // 笔画数钩子（工具条里的隐藏文本，收笔后 refresh() 时更新；轮询等它，别读到旧值）
        let strokeCount = app.staticTexts["annotation.strokeCount"]
        XCTAssertTrue(strokeCount.waitForExistence(timeout: 10), "笔画数钩子没出现")
        var count = 0
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            count = Int(strokeCount.label) ?? 0
            if count >= 1 { break }
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertGreaterThanOrEqual(count, 1, "落了一笔，画布笔画数还是 0——写不上")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// 3. 工具条拖到边上不消失、吸附到边上（v2.4.3 修的 bug）
    func testToolbarDragStaysOnScreenAndSnaps() throws {
        openFirstBeisongCard()
        enterAnnotationMode()
        let insert = app.buttons["插入"]
        let before = insert.frame
        let screen = app.windows.firstMatch.frame
        // 从工具条往左上角拖一大段（会冲出屏外——旧写法就消失）
        let start = insert.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let corner = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.02))
        start.press(forDuration: 0.2, thenDragTo: corner)
        XCTAssertTrue(insert.exists, "工具条拖动后消失了")
        let after = insert.frame
        XCTAssertTrue(screen.contains(after), "工具条拖动后跑出屏外：\(after)")
        XCTAssertLessThan(after.minX, before.minX, "拖到左上角，工具条应该贴到左边（吸附）")
    }
}
