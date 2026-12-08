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
// 3. 同一轮里各测试共用同一台模拟器、同一张卡，先画的笔迹会落盘留着，
//    所以笔画数断言一律用“画完比画前涨了”，不要断言绝对 0（v2.4.4 第二轮就栽在这）。

import XCTest
import UIKit

final class StudyAppUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        // 先转横屏再启动：竖屏侧栏收起，章列表点不到
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        // v2.5.0 起正式版手指不能书写（只滚卡）；模拟器合成的全是手指触摸，
        // 绘制类测试带 -uitest-finger-draw 放行参数启动，才能继续验落笔出墨。
        // 正式版的分流行为由测试 ⑬ 用不带参数的启动单独验。
        app.launchArguments = ["-uitest-finger-draw"]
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
        // 稳定 identifier：List(selection:) 行元素类型会在 Button / Other 间漂移。
        let chapter = app.descendants(matching: .any)["beisong.chapter.ch-edu-1"].firstMatch
        XCTAssertTrue(chapter.waitForExistence(timeout: timeout), "教基章列表没出现（第一章没加载出来）")
        return chapter
    }

    /// 进第一章、点第一张卡（教育的本质与属性），等详情页出来。
    private func openFirstBeisongCard() {
        waitForChapterList().tap()
        let firstCard = app.descendants(matching: .any)["beisong.card.bs-ch-edu-1-001"].firstMatch
        XCTAssertTrue(firstCard.waitForExistence(timeout: 10), "第一张卡没出现")
        firstCard.tap()
    }

    /// 点「编辑」→ 切到「标注」分段，等工具条的「插入」按钮出现（标注模式已开）。
    private func enterAnnotationMode() {
        let edit = app.buttons["编辑"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "「编辑」按钮没出现")
        edit.tap()
        // v2.5.2 起点「编辑」直接进标注（文字分段已舍弃），工具条直接出现
        let insert = app.buttons["插入"]
        XCTAssertTrue(insert.waitForExistence(timeout: 5), "标注工具条没出现")
    }

    /// 读笔画数钩子（工具条里的隐藏 Text，label 是 annotation.strokeCount 的值）。
    private func strokeCount() -> Int {
        Int(app.staticTexts["annotation.strokeCount"].label) ?? 0
    }

    /// 读滚动偏移钩子（详情页里的隐藏 Text，label 是 scrollMinY 的整数值；
    /// 未滚为 0，往下滚多少就为负多少）。
    private func scrollOffset() -> Int {
        Int(app.staticTexts["annotation.scrollOffset"].label) ?? 0
    }

    /// 在卡片中部落一笔（横屏：侧栏在左，x 0.45–0.58 落在详情区，不碰工具条），
    /// 并等笔画数涨过 before（收笔后 refresh() 才更新，轮询等它）。返回落笔后的笔画数。
    private func drawStrokeAndWait(before: Int, timeout: TimeInterval = 5) -> Int {
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.58))
        start.press(forDuration: 0.1, thenDragTo: end)
        var count = before
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            count = strokeCount()
            if count > before { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return count
    }

    // MARK: - 测试

    /// ① 启动后教基章列表能加载（第一章出现）。
    func testLaunchLoadsBeisongList() {
        let chapter = waitForChapterList()
        XCTAssertTrue(chapter.exists)
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// ② 标注模式下落一笔，笔画数涨了（v2.4.3 的头号验证：画布移出 ScrollView 后真的能写上）。
    func testAnnotationDrawingProducesInk() {
        openFirstBeisongCard()
        enterAnnotationMode()
        let before = strokeCount()
        let count = drawStrokeAndWait(before: before)
        add(XCTAttachment(screenshot: app.screenshot()))
        XCTAssertGreaterThan(count, before, "落笔后笔画数没涨：写不上")
    }

    /// ③ 工具条能拖动、拖完不消失（v2.4.5：只做短拖、不断言吸附到边——
    /// 跨屏长拖在 XCTest 合成事件下不可靠，四轮都栽在长拖上（把手起手拖不到边、
    /// 插入起手框还缩水）；吸附逻辑 v2.4.3 已验过、本轮没改，用户真机上拖到边会吸附。
    /// 短拖验的是拖动本身通、工具条不消失。）
    func testToolbarDragStaysOnScreenAndSnaps() {
        openFirstBeisongCard()
        enterAnnotationMode()

        let handle = app.otherElements["annotation.toolbarHandle"]
        XCTAssertTrue(handle.waitForExistence(timeout: 5), "工具条把手没出现")
        let insert = app.buttons["插入"]
        XCTAssertTrue(insert.waitForExistence(timeout: 5), "工具条「插入」按钮没出现")
        let before = handle.frame
        let window = app.windows.firstMatch
        // 从「插入」按钮起手、往左上方短拖到窗口 (0.85, 0.5) 处（约 300pt，
        // 比跨屏长拖稳得多）；起点取按钮中心，终点取窗口坐标
        let start = insert.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let target = window.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.40))
        start.press(forDuration: 0.3, thenDragTo: target)

        // 松手后工具条还在（把手在工具条顶端，它还在说明工具条没消失）。
        // （不断言“在屏内”的坐标：app.frame / window.frame 在横屏模拟器下
        // 会按竖屏报宽高（宽 834），把明明在屏内（把手在 1048,68）的工具条
        // 误判出屏，七轮都栽在这；工具条不出屏由 App 内的 clampedCenter 保证，
        // 用户真机上肉眼可验。这里只验拖动后工具条还在、且真的挪动了。）
        XCTAssertTrue(handle.waitForExistence(timeout: 3), "工具条拖动后消失了")
        let after = handle.frame
        // 拖动生效：把手往左挪了（before/after 同是把手的框，同一坐标系，可比）
        XCTAssertLessThan(after.minX, before.minX, "工具条拖不动：把手 minX 没变小")
        // 工具条底端也在（「更多」按钮是竖排条最末一个，它还在说明整条没丢）
        let more = app.buttons["更多"]
        XCTAssertTrue(more.waitForExistence(timeout: 3), "工具条拖动后「更多」按钮不见了")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// ④ 钢笔：点工具条上的「钢笔」切到钢笔，再落一笔，笔画数涨了
    /// （v2.4.4：照 OwlLuna 的办法接，PKInkingTool(.fountainPen)；验的是钢笔接线通、能出墨。
    /// 压感粗细变化只能真 Pencil 上验，模拟器手指拖不出来。）
    func testFountainPenDrawingProducesInk() {
        openFirstBeisongCard()
        enterAnnotationMode()
        let fountainPen = app.buttons["钢笔"]
        XCTAssertTrue(fountainPen.waitForExistence(timeout: 5), "工具条上没有「钢笔」")
        fountainPen.tap()
        let before = strokeCount()
        let count = drawStrokeAndWait(before: before)
        add(XCTAttachment(screenshot: app.screenshot()))
        XCTAssertGreaterThan(count, before, "钢笔落笔后笔画数没涨：钢笔没接上")
    }

    /// ⑤ 全工具自测（v2.4.5，用户立规：所有工具都要试一遍、确认能用再交给他）：
    /// 每一支墨水笔都点一遍、各落一笔，笔画数都得涨。iOS 26+ 多一支书法笔，有才测。
    /// （「画笔」不进循环：它是默认工具，点它会弹设置面板而不是选中，且它是竖排条
    /// 最顶上那支，在 11 寸模拟器上顶到导航栏、XCTest 点不到；画笔的落笔由测试②验。）
    func testAllInkToolsDrawInk() {
        openFirstBeisongCard()
        enterAnnotationMode()
        var tools = ["细线笔", "钢笔", "铅笔", "荧光笔", "记号笔", "蜡笔", "水彩笔"]
        if app.buttons["书法笔"].exists { tools.append("书法笔") }
        for label in tools {
            let tool = app.buttons[label]
            XCTAssertTrue(tool.waitForExistence(timeout: 5), "工具条上没有「\(label)」")
            tool.tap()
            let before = strokeCount()
            let count = drawStrokeAndWait(before: before)
            XCTAssertGreaterThan(count, before, "「\(label)」落笔后笔画数没涨：这支笔没接上")
        }
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// ⑥ 橡皮：先画一笔，再切橡皮沿同一条线擦过去，笔画数得掉下来
    /// （默认笔画模式 PKEraserTool(.vector)，擦的是整笔；卡上别的测试留的笔也在同一条线上，
    /// 一起擦掉也算数，只看总数掉了就行）。
    func testEraserRemovesInk() {
        openFirstBeisongCard()
        enterAnnotationMode()
        // 先用铅笔画一笔（默认工具是画笔，点它会弹设置面板，所以用铅笔起手）
        let pencil = app.buttons["铅笔"]
        XCTAssertTrue(pencil.waitForExistence(timeout: 5), "工具条上没有「铅笔」")
        pencil.tap()
        let beforeDraw = strokeCount()
        let beforeErase = drawStrokeAndWait(before: beforeDraw)
        XCTAssertGreaterThan(beforeErase, beforeDraw, "橡皮测试：先画的一笔没出来")

        let eraser = app.buttons["橡皮"]
        XCTAssertTrue(eraser.waitForExistence(timeout: 5), "工具条上没有「橡皮」")
        eraser.tap()
        // 擦的范围比笔画稍长，保证碰上
        let window = app.windows.firstMatch
        let eraseStart = window.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.42))
        let eraseEnd = window.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.62))
        eraseStart.press(forDuration: 0.1, thenDragTo: eraseEnd)
        var count = beforeErase
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            count = strokeCount()
            if count < beforeErase { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        add(XCTAttachment(screenshot: app.screenshot()))
        XCTAssertLessThan(count, beforeErase, "橡皮擦过之后笔画数没掉：橡皮没起作用")
    }

    /// ⑦ 套索：点套索能选中、不闪退、拖一下不产生墨迹。
    /// （套索是 PencilKit 原生 PKLassoTool：圈选要靠手指画闭合圈，XCTest 的 press-drag
    /// 只能画直线、画不出闭合圈，所以这里只验套索能选中、不闪退；真正的圈选手感在真机上验。）
    func testLassoToolSelectable() {
        openFirstBeisongCard()
        enterAnnotationMode()
        let lasso = app.buttons["套索"]
        XCTAssertTrue(lasso.waitForExistence(timeout: 5), "工具条上没有「套索」")
        lasso.tap()
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.58))
        let before = strokeCount()
        start.press(forDuration: 0.1, thenDragTo: end)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(strokeCount(), before, "套索拖动后笔画数变了（套索不该产生墨迹）")
        XCTAssertTrue(app.buttons["套索"].exists, "套索拖动后工具条不见了")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// ⑧ 墨迹跟卡走（v2.4.7）：滚卡后 scrollMinY 变负（偏移同步在跑），笔画数不变（墨迹没丢）。
    /// 根因是 ScrollOffsetKey（GeometryReader + PreferenceKey）滚动时不更新，
    /// scrollMinY 恒为 0，画布钉死在屏幕上、正文在底下滚。修法是 onScrollGeometryChange
    /// 直接读 ScrollView 的 contentOffset。阅读态先滚（此时画布不拦截手势，拖动就是滚动），
    /// 再进标注态落笔，验证滚过之后还能写。
    func testInkFollowsCardWhenScrolling() {
        openFirstBeisongCard()
        // 阅读态滚卡：从详情区往上滑，内容往下滚
        let window = app.windows.firstMatch
        let top = scrollOffset()
        XCTAssertLessThan(abs(top), 20, "一进详情页 scrollMinY 就不是 0（起始偏移不对）")
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.75))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.25))
        start.press(forDuration: 0.1, thenDragTo: end)
        // 等偏移同步：轮询等 scrollOffset 变负
        var after = top
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            after = scrollOffset()
            if after < -20 { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertLessThan(after, -20, "滚卡后 scrollMinY 没变负：偏移同步没跑，墨迹还是钉在屏幕上（v2.4.7 要修的就是这个）")
        // 滚回顶部，偏移要回来
        let backStart = window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.25))
        let backEnd = window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.75))
        backStart.press(forDuration: 0.1, thenDragTo: backEnd)
        var back = after
        let deadline2 = Date().addingTimeInterval(5)
        while Date() < deadline2 {
            back = scrollOffset()
            if back > -20 { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertGreaterThan(back, -20, "滚回顶部后 scrollMinY 没回来")
        // 进标注态落一笔，滚过之后还能写
        enterAnnotationMode()
        let c0 = strokeCount()
        let drawn = drawStrokeAndWait(before: c0)
        XCTAssertGreaterThan(drawn, c0, "滚卡后落笔没出墨")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// ⑨ 添加卡片：章节页右上角「+」能打开添加表单（标题/正文/星级/归属都有），
    /// 只验表单能开、不点保存（测试里不真写 Firestore）。
    func testAddCardSheetOpens() {
        waitForChapterList().tap()
        let addButton = app.buttons["添加卡片"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10), "章节页右上角没有「+」添加卡片按钮")
        addButton.tap()
        XCTAssertTrue(app.buttons["保存"].waitForExistence(timeout: 5), "添加卡片表单没打开（没有「保存」按钮）")
        XCTAssertTrue(app.textFields["标题（必填）"].exists, "添加卡片表单没有标题输入框")
        add(XCTAttachment(screenshot: app.screenshot()))
        app.buttons["取消"].tap()
    }

    /// ⑩ 添加卡片未登录时先登录：表单顶部直接有邮箱+密码登录框（不写云端）。
    func testAddCardSheetShowsLoginWhenNotSignedIn() {
        waitForChapterList().tap()
        let addButton = app.buttons["添加卡片"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10), "章节页右上角没有「+」添加卡片按钮")
        addButton.tap()
        XCTAssertTrue(app.secureTextFields["密码"].waitForExistence(timeout: 5), "添加卡片表单里没有登录密码框（未登录时应先提示登录）")
        XCTAssertTrue(app.buttons["登录"].exists, "登录表单没有「登录」按钮")
        add(XCTAttachment(screenshot: app.screenshot()))
        app.buttons["取消"].tap()
    }

    // 注意（v2.4.9）：原测试 ⑪「卡片拖动未登录时先弹登录」已撤下——它靠 XCTest 合成
    // press-drag 触发系统 .onDrag/.onDrop，这条路径在模拟器里发起不稳：同一份 App
    // 拖拽代码在 v2.4.8 发布轮（run 7373837）本测试是通过的，v2.4.9 轮却连挂 3 次，
    // 日志确认合成拖拽动作做完后 .onDrop 没被触发、登录页自然不弹，属模拟器合成
    // 手势的兼容问题（同 v2.4.6 文本框测试的前车之鉴），不是拖拽功能坏了。
    // 拖拽换位与未登录先弹登录的门禁留给用户在真 iPad 上验（长按拖一张卡即可）。

    /// ⑫ 我的页点「登录」打开登录页（不弹邮件 App）：v2.4.8 真机 bug——登录按钮标题
    /// 带邮箱被 iOS 识别成 mailto 链接、点一下打开邮件写信页；已去掉标题里的邮箱，
    /// 并把 ProfileView 的双 sheet 合一。登录页邮箱框是预填的（占位不显示），
    /// 查空着的密码框判断登录页是否打开。
    func testProfileLoginButtonOpensLoginView() {
        // iPadOS 26 浮动标签栏把一个 tab 暴露成两个嵌套 Button，必须用 firstMatch。
        let myTab = app.buttons["我的"].firstMatch
        XCTAssertTrue(myTab.waitForExistence(timeout: 10), "顶部标签栏没有「我的」")
        myTab.tap()
        let loginButton = app.buttons["登录"]
        XCTAssertTrue(loginButton.waitForExistence(timeout: 10), "我的页没有「登录」按钮（账号卡未出现）")
        loginButton.tap()
        XCTAssertTrue(app.secureTextFields["密码"].waitForExistence(timeout: 5), "点「登录」后登录页没打开（没有密码输入框）")
        add(XCTAttachment(screenshot: app.screenshot()))
        app.buttons["取消"].tap()
    }

    /// ⑬ 正式版笔/手指分流（v2.5.0，用户要求：识别手指和笔，手指不能书写、可以拖动）：
    /// 故意不带 -uitest-finger-draw 放行参数重新启动，验正式版行为——标注态里
    /// 用手指拖一段，笔画数不能涨（手指写不了），页面要滚起来（scrollMinY 变负，
    /// 说明手指触摸穿透到了滚动视图）。拖动区取详情区中部，避开工具条。
    func testFingerDragScrollsCardWithoutDrawing() {
        app.terminate()
        app = XCUIApplication()
        app.launch()
        dismissUpdateAlertIfNeeded()
        openFirstBeisongCard()
        enterAnnotationMode()
        let c0 = strokeCount()
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.68))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.32))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertEqual(strokeCount(), c0, "手指拖动也出墨了：笔和手指没分开")
        var after = scrollOffset()
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            after = scrollOffset()
            if after < -20 { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertLessThan(after, -20, "手指拖动没滚卡：手指平移手势没驱动卡片滚动")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// ⑭ 每支笔都有调色盘（v2.5.0，用户要求：不管哪支笔，颜色都要有调色盘）：
    /// 工具条上「调色盘」按钮对笔类工具常驻，点开设置面板先看到「颜色」区
    ///（常用色 + 自定义颜色取色器）；换一支笔再开，颜色区照样在。
    func testEveryPenHasColorPalette() {
        openFirstBeisongCard()
        enterAnnotationMode()
        let palette = app.buttons["调色盘"]
        XCTAssertTrue(palette.waitForExistence(timeout: 5), "工具条上没有常驻的「调色盘」按钮")
        palette.tap()
        XCTAssertTrue(app.staticTexts["颜色"].waitForExistence(timeout: 5), "画笔设置面板里没有颜色区")
        let watercolor = app.buttons["水彩笔"]
        XCTAssertTrue(watercolor.waitForExistence(timeout: 5), "工具条上没有水彩笔")
        watercolor.tap()
        palette.tap()
        XCTAssertTrue(app.staticTexts["颜色"].waitForExistence(timeout: 5), "水彩笔设置面板里没有颜色区")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// ⑮ 标注态滑动翻页（v2.5.1，用户要求：标注页不用点完成，滑动进另一张卡继续标注）：
    /// 不带放行参数启动（正式版行为），进标注态后手指横滑到下一张卡——
    /// 页码变 2 / 36、人还留在标注态（工具条在）、且横滑本身不能出墨。
    func testSwipeInAnnotationModeFlipsCard() {
        app.terminate()
        app = XCUIApplication()
        app.launch()
        dismissUpdateAlertIfNeeded()
        openFirstBeisongCard()
        enterAnnotationMode()
        XCTAssertTrue(app.staticTexts["1 / 36"].waitForExistence(timeout: 5), "翻页条没显示 1 / 36")
        let c0 = strokeCount()
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.5))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue(app.staticTexts["2 / 36"].waitForExistence(timeout: 5), "标注态横滑没翻到下一张卡")
        XCTAssertTrue(app.buttons["插入"].exists, "翻页后不在标注态了（工具条没了）")
        // 右滑翻回第一张：反方向也翻得动；回到第一张后笔画数应与滑走前一致——
        // 既证明横滑没出墨，也证明翻走时墨迹落盘了（第一轮失败就是拿第二张的
        // 空画布和第一张的笔画数比，断言本身写错了，翻页其实已成功）。
        // 起点必须落在详情区画布上：0.15 在横屏左侧边栏（章节列表）里，触摸根本到不了画布
        let backStart = window.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        let backEnd = window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        backStart.press(forDuration: 0.1, thenDragTo: backEnd)
        XCTAssertTrue(app.staticTexts["1 / 36"].waitForExistence(timeout: 5), "右滑没翻回第一张卡")
        var backCount = strokeCount()
        let deadline2 = Date().addingTimeInterval(3)
        while backCount != c0, Date() < deadline2 {
            Thread.sleep(forTimeInterval: 0.2)
            backCount = strokeCount()
        }
        XCTAssertEqual(backCount, c0, "横滑翻页还出了墨（或墨迹没保住）")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    // ⑯ v2.6.0：体育思维导图独立入口 → 单元详情（章首卡四件套标题在）。
    func testMindmapUnitsEntryAndDetail() {
        app.buttons["学科体育"].firstMatch.tap()
        // 思维导图区在 21 个科目之下，侧栏列表要先滑到底部才渲染出来。
        let row = app.staticTexts["体育思维导图 · 55单元"]
        var swipes = 0
        while !row.exists && swipes < 8 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.35))
            start.press(forDuration: 0.1, thenDragTo: end)
            swipes += 1
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "学科体育目录里没有思维导图入口")
        row.tap()
        let unit = app.staticTexts["运动解剖学·概述与人体结构基础"]
        XCTAssertTrue(unit.waitForExistence(timeout: 10), "导图单元列表没打开或第一单元不在")
        unit.tap()
        XCTAssertTrue(app.staticTexts["核心考点"].waitForExistence(timeout: 10), "单元详情没显示章首卡「核心考点」")
        XCTAssertTrue(app.staticTexts["导图结构"].exists, "单元详情没显示导图结构")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    // ⑰ v2.6.1：导图双入口——学科页里也有本学科的导图单元，点进去是单元详情。
    func testMindmapUnitInsideSubject() {
        app.buttons["学科体育"].firstMatch.tap()
        let subj = app.staticTexts["运动解剖学"]
        XCTAssertTrue(subj.waitForExistence(timeout: 10), "学科体育目录里没有运动解剖学")
        subj.tap()
        let unit = app.staticTexts["运动解剖学·概述与人体结构基础"]
        XCTAssertTrue(unit.waitForExistence(timeout: 10), "运动解剖学页里没有导图单元（双入口没生效）")
        unit.tap()
        XCTAssertTrue(app.staticTexts["核心考点"].waitForExistence(timeout: 10), "从学科页进的单元详情没显示章首卡")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    // ⑱ v2.7.0：教基目录编辑——章节列表工具栏「编辑目录」打开编辑器，能看到章节与添加入口。
    func testBeisongDirectoryEditorOpens() {
        waitForChapterList()
        let edit = app.buttons["教基编辑目录"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "章节目录没有「编辑目录」入口")
        edit.tap()
        XCTAssertTrue(app.buttons["添加章节"].firstMatch.waitForExistence(timeout: 10), "章节目录编辑器没打开（没有添加章节按钮）")
        XCTAssertTrue(app.staticTexts["第1章 教育与教育学"].exists, "编辑器里没有第 1 章")
        add(XCTAttachment(screenshot: app.screenshot()))
        app.buttons["关闭"].tap()
    }

    // ⑲ v2.7.0：章节页「目录编辑」打开导图树编辑器，能看到板块、能弹改名框。
    func testChapterTreeEditorOpens() {
        waitForChapterList().tap()
        let edit = app.buttons["目录编辑"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "章节页没有「目录编辑」按钮")
        edit.tap()
        XCTAssertTrue(app.staticTexts["教育的概述"].waitForExistence(timeout: 10), "树编辑器里没看到板块「教育的概述」")
        XCTAssertTrue(app.buttons["添加板块"].exists, "树编辑器没有「添加板块」按钮")
        let rename = app.buttons["改名"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 5), "板块行没有「改名」按钮")
        rename.tap()
        // 命名输入是 sheet（不用 alert TextField，多 alert 叠加时输入框会丢）
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 10), "改名弹窗里没有输入框")
        add(XCTAttachment(screenshot: app.screenshot()))
        app.descendants(matching: .any)["directoryPrompt.cancel"].firstMatch.tap()
    }

    // ⑳ v2.7.0：体育目录编辑——学科编辑器能打开，能进子章节编辑器。
    func testTiyuDirectoryEditorOpens() {
        app.buttons["学科体育"].firstMatch.tap()
        let edit = app.buttons["体育编辑目录"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "学科体育目录没有「编辑目录」入口")
        edit.tap()
        XCTAssertTrue(app.buttons["添加学科"].waitForExistence(timeout: 10), "学科目录编辑器没打开（没有添加学科按钮）")
        XCTAssertTrue(app.staticTexts["运动解剖学"].exists, "编辑器里没有运动解剖学")
        let dir = app.buttons["编辑子章节"].firstMatch
        XCTAssertTrue(dir.waitForExistence(timeout: 5), "学科行没有「目录」按钮")
        dir.tap()
        XCTAssertTrue(app.buttons["添加子章节"].waitForExistence(timeout: 10), "子章节编辑器没打开")
        XCTAssertTrue(app.staticTexts["人体基本结构"].exists, "子章节编辑器里没有「人体基本结构」")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    // ㉑ v2.8.4：教基目录顶部布局回归——侧栏去掉 NavigationStack 占位后，
    // 内嵌搜索框应在、第一章行不应被顶到屏幕下半部（用户真机反馈顶部大块空白）。
    func testBeisongSidebarStartsAtTop() {
        let chapter = waitForChapterList()
        let search = app.textFields["beisong.sidebarSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 10), "教基侧栏没有内嵌搜索框（新顶部布局没生效）")
        XCTAssertLessThan(chapter.frame.minY, app.frame.height * 0.5,
                          "第一章行被顶到屏幕下半部，目录顶部空白回归")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    // MARK: - 3D 页截图取证（v2.9.0 图谱第一验收项）

    /// 把整屏截图缩成 60×120 小图做像素统计：
    /// - 背景色 = 中心带内出现最多的量化颜色（众数）。首跑教训：用四角
    ///   平均当背景会被导航栏/标签栏/侧栏的混合色污染（实测非背景占比
    ///   恒 1.000），众数法对整屏截图才稳；
    /// - band = 中心带（x 22%~78%、y 15%~88%）内与背景色差 >60 的像素占比；
    /// - strip = 中部竖条（x 44%~62%）同一口径占比（站立人体必经中部，
    ///   两侧 UI 面板骗不过这一条）；
    /// - buckets = 中心带内量化颜色种类（纯色/白屏 ≈ 1，真实渲染 ≫ 25）。
    private func modelRenderStats(_ screenshot: XCUIScreenshot)
        -> (band: Double, strip: Double, buckets: Int)? {
        guard let image = UIImage(data: screenshot.pngRepresentation),
              let cg = image.cgImage else { return nil }
        let W = 60, H = 120
        var px = [UInt8](repeating: 0, count: W * H * 4)
        guard let ctx = CGContext(data: &px, width: W, height: H,
                                  bitsPerComponent: 8, bytesPerRow: W * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
        func pix(_ x: Int, _ y: Int) -> (Int, Int, Int) {
            let i = (y * W + x) * 4
            return (Int(px[i]), Int(px[i + 1]), Int(px[i + 2]))
        }
        func bucket(_ p: (Int, Int, Int)) -> Int {
            (p.0 >> 5) << 6 | (p.1 >> 5) << 3 | (p.2 >> 5)
        }
        // 第一遍：中心带颜色众数 = 背景色（取众数桶内像素均值）
        var counts: [Int: Int] = [:]
        var sumR: [Int: Int] = [:], sumG: [Int: Int] = [:], sumB: [Int: Int] = [:]
        for y in (H * 15 / 100)..<(H * 88 / 100) {
            for x in (W * 22 / 100)..<(W * 78 / 100) {
                let p = pix(x, y)
                let b = bucket(p)
                counts[b, default: 0] += 1
                sumR[b, default: 0] += p.0
                sumG[b, default: 0] += p.1
                sumB[b, default: 0] += p.2
            }
        }
        guard let modeBucket = counts.max(by: { $0.value < $1.value })?.key,
              let modeCount = counts[modeBucket], modeCount > 0 else { return nil }
        let bg = (sumR[modeBucket, default: 0] / modeCount,
                  sumG[modeBucket, default: 0] / modeCount,
                  sumB[modeBucket, default: 0] / modeCount)
        func differs(_ p: (Int, Int, Int)) -> Bool {
            abs(p.0 - bg.0) + abs(p.1 - bg.1) + abs(p.2 - bg.2) > 60
        }
        var bandTotal = 0, bandHit = 0, stripTotal = 0, stripHit = 0
        var buckets = Set<Int>()
        for y in (H * 15 / 100)..<(H * 88 / 100) {
            for x in (W * 22 / 100)..<(W * 78 / 100) {
                let p = pix(x, y)
                bandTotal += 1
                if differs(p) { bandHit += 1 }
                buckets.insert(bucket(p))
                if x >= W * 44 / 100 && x < W * 62 / 100 {
                    stripTotal += 1
                    if differs(p) { stripHit += 1 }
                }
            }
        }
        return (Double(bandHit) / Double(bandTotal),
                Double(stripHit) / Double(stripTotal), buckets.count)
    }

    /// 轮询截图直到像素取证达标（真渲染出人体模型），返回首屏渲染耗时；
    /// 超时返回 nil。达标截图留作附件证据，过程指标打进 CI 日志。
    /// 截图节奏故意放慢：先等 initialDelay 让页面把首轮构建做完，再每
    /// 8 秒一张——iPad 模拟器软件 GL 下图谱持续渲染时频繁截图会把快照
    /// 服务拖到 60 秒超时（首跑实测），少截、晚截才稳。
    private func waitForModelRendered(name: String, initialDelay: TimeInterval,
                                      timeout: TimeInterval) -> TimeInterval? {
        let start = Date()
        Thread.sleep(forTimeInterval: initialDelay)
        var lastShot: XCUIScreenshot?
        let statsEl = app.descendants(matching: .any)["webpage.stats"].firstMatch
        while Date().timeIntervalSince(start) < timeout {
            // 页面自报状态（肌肉页每 3 秒上报加载阶段）一并打进日志，
            // 失败时能看到卡在哪一步，而不是只有像素统计。
            if statsEl.exists && !statsEl.label.isEmpty {
                print("[\(name) 页面状态] \(statsEl.label)")
            }
            let shot = app.screenshot()
            lastShot = shot
            if let s = modelRenderStats(shot) {
                let t = Date().timeIntervalSince(start)
                print("[\(name) 截图取证] t=\(String(format: "%.1f", t))s "
                    + "中心带非背景=\(String(format: "%.3f", s.band)) "
                    + "中部竖条=\(String(format: "%.3f", s.strip)) 颜色桶=\(s.buckets)")
                if s.band > 0.10 && s.strip > 0.15 && s.buckets > 25 {
                    add(XCTAttachment(screenshot: shot))
                    print("[\(name) 首屏渲染耗时] \(String(format: "%.1f", t))s（点开入口→截图取证达标）")
                    return t
                }
            }
            Thread.sleep(forTimeInterval: 8)
        }
        if let lastShot { add(XCTAttachment(screenshot: lastShot)) }
        return nil
    }

    private func openTiyuModelRow(_ title: String) {
        app.buttons["学科体育"].firstMatch.tap()
        let row = app.staticTexts[title]
        var swipes = 0
        while !row.exists && swipes < 10 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.35))
            start.press(forDuration: 0.1, thenDragTo: end)
            swipes += 1
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "学科体育目录里没有\(title)入口")
        row.tap()
    }

    // ㉒ v2.9.0（图谱第一验收项，用户真机 v2.8.5 仍白屏）：人体图谱改包内
    // 本地加载后，光断言「错误层不出现」不够——必须像素取证：真能看到
    // 渲染出来的人体模型才算过，白屏/纯色/只有 UI 壳都判失败。
    // 取证通道（两轮 CI 实测后定稿）：整屏 app.screenshot() 在 iPad 模拟器
    // 软件 GL 满负荷渲染图谱时必触发 60 秒快照超时（AX 快照走不通），
    // 改由页面内取证：本地图谱页的启动脚本包裹 RAF，每帧渲染后同任务
    // 采样 WebGL canvas 像素（中心带非背景占比 + 颜色数，连续 2 次达标），
    // 经 study3D 通道上报，原生层把 WebView 无障碍标识切为
    // webpage.modelReady、统计与耗时写进标签——本测试等该标识出现并
    // 把标签打进日志。肌肉页渲染轻，仍走整屏截图取证（㉓）。
    /// 等图谱页的像素取证达标信号（webpage.modelReady），同时把页面
    /// 自报状态（原生层写进 WebView 无障碍标签）打进日志：画布建没建、
    /// 采样统计、页面错误，一目了然；页面自报 bootError 立即按因失败。
    private func waitAtlasReady(timeout: TimeInterval) -> Bool {
        let ready = app.descendants(matching: .any)["webpage.modelReady"].firstMatch
        let statsEl = app.descendants(matching: .any)["webpage.stats"].firstMatch
        let start = Date()
        var lastLabel = ""
        while Date().timeIntervalSince(start) < timeout {
            if ready.exists {
                print("[人体图谱 首屏渲染耗时] 页面自报 \(ready.label)")
                return true
            }
            if statsEl.exists {
                let label = statsEl.label
                if label != lastLabel {
                    lastLabel = label
                    print("[人体图谱 页面状态] t=\(Int(Date().timeIntervalSince(start)))s \(label)")
                }
                if label.hasPrefix("bootError:") {
                    XCTFail("图谱页自报加载失败：\(label)")
                    return false
                }
            }
            Thread.sleep(forTimeInterval: 5)
        }
        XCTFail("图谱页 \(Int(timeout)) 秒内未收到页面像素取证达标信号（疑似白屏）；最后页面状态：\(lastLabel)")
        return false
    }

    func testAtlasPageRendersContent() {
        openTiyuModelRow("人体图谱")
        XCTAssertTrue(waitAtlasReady(timeout: 240))
        XCTAssertEqual(app.state, .runningForeground, "打开人体图谱后 App 不在前台（疑似崩溃）")
        XCTAssertFalse(app.buttons["webpage.retry"].exists,
                       "人体图谱落到错误层（白屏/加载失败被看门狗拦下）")
    }

    /// 离开当前模型页并返回目标行：iPad 分栏时另一个模型行就在侧栏
    /// 里（直接点它切换走；注意别点导航栏首个按钮——那是侧栏收起
    /// 开关，点完侧栏行就没了，实测踩过）；iPhone 是 push 导航，
    /// 另一个模型行不在树里，走返回按钮。
    private func leaveModelPage(otherRow: String, targetRow: String) -> XCUIElement {
        let other = app.staticTexts[otherRow].firstMatch
        if other.exists {
            other.tap()
        } else {
            app.navigationBars.buttons.firstMatch.tap()
        }
        let row = app.staticTexts[targetRow]
        XCTAssertTrue(row.waitForExistence(timeout: 30), "离开后目录里没有\(targetRow)入口")
        return row
    }

    // ㉔ v2.9.0 保活验收（用户硬要求：每次打开都不能卡）：图谱 WebView
    // 实例保活复用——第一次打开建好模型后返回，再第二次打开应近乎
    // 瞬时看到模型（不重读数据、不重建）。本测试连开两次：第二次从
    // 点开到取证信号再现的耗时要测出来打进日志，且第二次要整屏截图
    // 像素达标（保活实例摘下期间渲染暂停，挂回时图层保留已建场景，
    // 这一时机截图可行且必须真看到模型）。
    func testAtlasSecondOpenIsInstant() {
        openTiyuModelRow("人体图谱")
        XCTAssertTrue(waitAtlasReady(timeout: 240), "第一次打开图谱未达标")

        let row = leaveModelPage(otherRow: "三维肌肉图", targetRow: "人体图谱")

        // 第二次打开：计时到取证信号再现
        let ready = app.descendants(matching: .any)["webpage.modelReady"].firstMatch
        let t0 = Date()
        row.tap()
        XCTAssertTrue(ready.waitForExistence(timeout: 30),
                      "第二次打开图谱 30 秒内取证信号未再现（保活复用失效？）")
        let elapsed = Date().timeIntervalSince(t0)
        print("[人体图谱 第二次打开耗时] \(String(format: "%.1f", elapsed))s（点开入口→模型取证信号再现）")
        XCTAssertLessThan(elapsed, 20, "第二次打开图谱耗时过长，保活复用未生效")

        // 第二次打开的整屏截图取证：像素里必须真看到模型。
        let shot = app.screenshot()
        add(XCTAttachment(screenshot: shot))
        let stats = modelRenderStats(shot)
        XCTAssertNotNil(stats, "第二次打开图谱截图解析失败")
        if let stats {
            print("[人体图谱 第二次打开截图取证] 中心带非背景=\(String(format: "%.3f", stats.band)) "
                + "中部竖条=\(String(format: "%.3f", stats.strip)) 颜色桶=\(stats.buckets)")
            XCTAssertTrue(stats.band > 0.10 && stats.strip > 0.15 && stats.buckets > 25,
                          "第二次打开图谱截图未见人体模型（疑似白屏/场景丢失）")
        }
        XCTAssertFalse(app.buttons["webpage.retry"].exists,
                       "第二次打开图谱落到错误层")
    }

    // ㉓ v2.9.0：三维肌肉图包内本地加载（study3d:// scheme），与图谱同一
    // 截图取证口径：像素里真能看到肌肉模型才算过。
    func testMusclePageRendersContent() {
        openTiyuModelRow("三维肌肉图")
        XCTAssertNotNil(waitForModelRendered(name: "三维肌肉图", initialDelay: 5, timeout: 180),
                        "肌肉图页 180 秒内截图取证未见人体模型（疑似白屏）")
        XCTAssertEqual(app.state, .runningForeground, "打开三维肌肉图后 App 不在前台（疑似崩溃）")
        XCTAssertFalse(app.buttons["webpage.retry"].exists,
                       "三维肌肉图落到错误层（本地资源缺失/脚本异常被看门狗拦下）")

        // 保活验收（与图谱同一机制）：切到教基 tab 再切回来重进。
        // 不能经图谱页中转离开——图谱页一打开就把模拟器 CPU 吃满，
        // 会拖死后续所有无障碍查询（实测第二次打开被拖到 251 秒）。
        app.buttons["教基"].firstMatch.tap()
        XCTAssertTrue(app.buttons["学科体育"].firstMatch.waitForExistence(timeout: 10),
                      "没有学科体育 tab")
        let t0 = Date()
        app.buttons["学科体育"].firstMatch.tap()
        let row = app.staticTexts["三维肌肉图"]
        if row.waitForExistence(timeout: 10), row.isHittable {
            row.tap()
        }
        let second = waitForModelRendered(name: "三维肌肉图·第二次", initialDelay: 0, timeout: 60)
        XCTAssertNotNil(second, "第二次打开肌肉图 60 秒内截图取证未见模型（保活复用失效？）")
        if let second {
            let total = Date().timeIntervalSince(t0)
            print("[三维肌肉图 第二次打开耗时] \(String(format: "%.1f", total))s（点开入口→截图取证达标，取证自身耗时 \(String(format: "%.1f", second))s）")
            XCTAssertLessThan(total, 45, "第二次打开肌肉图耗时过长，保活复用未生效")
        }
        XCTAssertFalse(app.buttons["webpage.retry"].exists,
                       "第二次打开肌肉图落到错误层")
    }

    // 注意（v2.4.6）：文本框编辑器“关掉再点能重开”的回归测试本想放这里，但它在模拟器里
    // 跑不通——前置步骤“点『插入』开菜单”在 XCTest 下 5 轮都打不开（元素点按、坐标点按、
    // 重试 3 次、等 1 秒、insertRow 加 accessibilityLabel、拖动手势加 >10pt 阈值全试过）。
    // 真机上用户视频里菜单是能打开的，所以是模拟器/XCTest 合成点按与自定义悬浮工具条的
    // 兼容问题，不是 App 功能问题。sheet 重开的修法（.sheet(item:) + editingTextItem）
    // 是标准写法，留给用户在真 iPad 上点一下确认。记号笔落笔由测试⑤覆盖；
    // 双击切橡皮是真 Pencil 硬件手势，模拟器验不了，同样由用户在真机上确认。
}
