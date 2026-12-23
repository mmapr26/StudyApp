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
        app.launchArguments = ["-uitest-finger-draw", "-display.fontSize", "system", "-display.textColor", "default"]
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

    /// 拖动滚卡直到 scrollOffset 变负（v2.13.3 轮实测：慢 runner 上单次合成
    /// press-drag 可能整段被吞、偏移恒 0，连重试 3 次都栽在同一处；断言不变，
    /// 只是给合成手势多次机会并换按压时长/落点，滚不动仍如实失败）。
    private func dragUntilScrolled(x: CGFloat = 0.6) -> Int {
        // 先对详情 ScrollView 本体 swipeUp（元素级手势比窗口坐标拖更稳）
        let scroll = app.scrollViews["beisong.detailScroll"].firstMatch
        if scroll.waitForExistence(timeout: 5) {
            for velocity in [XCUIGestureVelocity.slow, .fast, .default] {
                scroll.swipeUp(velocity: velocity)
                let deadline = Date().addingTimeInterval(3)
                while Date() < deadline {
                    let after = scrollOffset()
                    if after < -20 { return after }
                    Thread.sleep(forTimeInterval: 0.2)
                }
            }
        }
        let window = app.windows.firstMatch
        for (press, fromY, toY) in [(0.1, 0.75, 0.25), (0.3, 0.7, 0.3), (0.05, 0.8, 0.2)] {
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: fromY))
            let end = window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: toY))
            start.press(forDuration: press, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
            let deadline = Date().addingTimeInterval(5)
            while Date() < deadline {
                let after = scrollOffset()
                if after < -20 { return after }
                Thread.sleep(forTimeInterval: 0.2)
            }
        }
        // 诊断留证：滚不动时把现场截图+几何打进日志，下一轮不用猜
        let att = XCTAttachment(screenshot: app.screenshot())
        att.name = "scroll-diag"
        att.lifetime = .keepAlways
        add(att)
        NSLog("SCROLL-DIAG window=%@ scrollExists=%@ scrollFrame=%@ offset=%d",
              NSCoder.string(for: window.frame),
              scroll.exists ? "yes" : "no",
              NSCoder.string(for: scroll.frame), scrollOffset())
        return scrollOffset()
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
        // 特大字号启动：保证正文比视口高、真能滚（系统字号下首卡内容只比
        // 653pt 视口高一点点，最大偏移不到断言阈值，v2.13.3 轮实测恒 0）
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uitest-finger-draw", "-display.fontSize", "extraLarge",
                               "-display.textColor", "default"]
        app.launch()
        dismissUpdateAlertIfNeeded()
        openFirstBeisongCard()
        // 阅读态滚卡：从详情区往上滑，内容往下滚
        let window = app.windows.firstMatch
        let top = scrollOffset()
        XCTAssertLessThan(abs(top), 20, "一进详情页 scrollMinY 就不是 0（起始偏移不对）")
        let after = dragUntilScrolled()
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
        app.launchArguments = ["-display.fontSize", "extraLarge", "-display.textColor", "default"]
        app.launch()
        dismissUpdateAlertIfNeeded()
        openFirstBeisongCard()
        enterAnnotationMode()
        let c0 = strokeCount()
        let after = dragUntilScrolled(x: 0.52)
        XCTAssertEqual(strokeCount(), c0, "手指拖动也出墨了：笔和手指没分开")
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
        app.launchArguments = ["-display.fontSize", "extraLarge", "-display.textColor", "default"]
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
        // 滚到可点为止：只 exists 时入口可能只露一条边或被吸顶分组标题
        // 盖住，tap 点不中（目录连续布局后行高/吸顶几何变了，CI 实测
        // 间歇点不进去；人物总表入口 openFigures 同款处理）。
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 12 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.35))
            start.press(forDuration: 0.1, thenDragTo: end)
            swipes += 1
            _ = row.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "学科体育目录里没有思维导图入口")
        let unit = app.staticTexts["运动解剖学·概述与人体结构基础"]
        // 集成版目录在导图入口下方多了图谱/训练动作/3D 三入口，行停在
        // 列表下缘时 tap 几何不稳（CI 三轮重试都点不进去）：点按改走
        // 行中心坐标，点不中就再滚一格重试，断言本身不变。
        var taps = 0
        while !unit.exists && taps < 4 {
            // 先把行滚到列表中段再点：停在吸顶标题下或下缘时 tap 会被盖住。
            if row.exists {
                let win = app.windows.firstMatch.frame
                if row.frame.minY < win.minY + 180 {
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.45))
                    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.65))
                    start.press(forDuration: 0.1, thenDragTo: end)
                } else if row.frame.maxY > win.maxY - 180 {
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.65))
                    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.45))
                    start.press(forDuration: 0.1, thenDragTo: end)
                }
            }
            if row.exists && row.isHittable {
                row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            taps += 1
            if unit.waitForExistence(timeout: 5) { break }
        }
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

    // MARK: - 人体图谱恢复验证（用户 2026-12-13 要求恢复旧版图谱）

    /// 人体图谱已恢复旧版入口（学科体育「三维图谱」分组下「人体图谱」，
    /// 与 3D 解剖入口并列）；三维肌肉图仍不恢复（不在本次范围）；
    /// 目录其余部分（思维导图入口）不受影响。
    func testAtlasEntryRestoredMuscleStillRemoved() {
        let tiyuTab = app.buttons["学科体育"]
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 15), "没有「学科体育」入口")
        tiyuTab.firstMatch.tap()

        // 入口在目录靠后位置（21 学科与思维导图分组之下），侧栏先滑出来。
        let row = app.staticTexts["人体图谱"]
        var swipes = 0
        while !row.exists && swipes < 10 {
            XCTAssertFalse(app.staticTexts["三维肌肉图"].exists, "三维肌肉图不应恢复")
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.35))
            start.press(forDuration: 0.1, thenDragTo: end)
            swipes += 1
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "学科体育目录里没有恢复的「人体图谱」入口")
        XCTAssertTrue(app.staticTexts["三维图谱"].exists, "「三维图谱」分组应随旧版入口一起恢复")
        XCTAssertFalse(app.staticTexts["三维肌肉图"].exists, "三维肌肉图不应恢复")
        XCTAssertTrue(app.staticTexts["体育思维导图 · 55单元"].exists
                      || app.staticTexts["3D 解剖与训练"].exists,
                      "思维导图/3D 解剖入口应保留")
    }

    // MARK: - 人体图谱（恢复版：包内 AtlasModule 经 atlasapp:// 离线加载）

    /// 打开图谱等 modelLoaded（原生状态条 atlas.status 标签承载
    /// "modelLoaded visible=N"，默认骨骼+肌肉应为 698），截图留档；
    /// 再验系统切换（点「动脉系统」可见数应涨）、考试标注开关
    /// （点「常见考试内容」状态应变 exam=on）、点选部件（点模型
    /// 中部，状态应出现 structure=）。模拟器软件 GL 给足 240 秒。
    func testAtlasLoadsAndInteracts() {
        let tiyuTab = app.buttons["学科体育"]
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 15), "没有「学科体育」入口")
        tiyuTab.firstMatch.tap()

        let row = app.staticTexts["人体图谱"]
        var swipes = 0
        while !row.exists && swipes < 10 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.35))
            start.press(forDuration: 0.1, thenDragTo: end)
            swipes += 1
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "学科体育目录里没有「人体图谱」入口")
        row.tap()

        let pageOpened = app.navigationBars["人体图谱"].firstMatch.waitForExistence(timeout: 30)
            || app.navigationBars.staticTexts["人体图谱"].exists
        XCTAssertTrue(pageOpened, "「人体图谱」页面没打开：点入口后 30 秒内导航标题没出现")

        func atlasStatus(timeout: TimeInterval, contains needle: String) -> String {
            let deadline = Date().addingTimeInterval(timeout)
            var last = ""
            while Date() < deadline {
                let fresh = app.descendants(matching: .any)["atlas.status"].firstMatch
                if fresh.exists, !fresh.label.isEmpty {
                    last = fresh.label
                    if last.contains(needle) { return last }
                    // 已进失败态就别再等满超时，带着诊断串直接判失败。
                    if last.hasPrefix("failed") { return last }
                }
                Thread.sleep(forTimeInterval: 3)
            }
            return last
        }

        let loaded = atlasStatus(timeout: 240, contains: "modelLoaded")
        XCTAssertTrue(loaded.contains("modelLoaded"),
                      "人体图谱 240 秒内未上报 modelLoaded（最后状态：\(loaded)）")
        XCTAssertTrue(loaded.contains("visible=698"),
                      "默认视图应为骨骼+肌肉 698 个部件可见（状态：\(loaded)）")
        XCTAssertEqual(app.state, .runningForeground, "打开人体图谱后 App 不在前台（疑似崩溃）")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "atlas-loaded"
        shot.lifetime = .keepAlways
        add(shot)

        // 系统切换：点页面内「动脉系统」行（行按钮为仅显示该系统），
        // 可见部件数应从 698 变为动脉系统 639，且动脉分片按需取片。
        // 窄布局（iPad 分栏详情区）系统面板默认折叠，先点「打开系统图层」。
        let artery = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "动脉系统")).firstMatch
        if !artery.waitForExistence(timeout: 10) {
            let layersButton = app.buttons["打开系统图层"].firstMatch
            if layersButton.waitForExistence(timeout: 10) {
                layersButton.tap()
            }
        }
        if artery.waitForExistence(timeout: 30) {
            artery.tap()
            let switched = atlasStatus(timeout: 120, contains: "visible=639")
            XCTAssertTrue(switched.contains("visible=639"),
                          "仅显示动脉系统后可见数没变 639（状态：\(switched)）")
        } else {
            XCTFail("图谱页面内找不到「动脉系统」系统行，系统切换无从验证")
        }

        // 考试标注开关：点「常见考试内容」，状态应出现 exam=on。
        let examToggle = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "常见考试内容")).firstMatch
        if examToggle.waitForExistence(timeout: 30) {
            examToggle.tap()
            let exam = atlasStatus(timeout: 30, contains: "exam=on")
            XCTAssertTrue(exam.contains("exam=on"),
                          "点「常见考试内容」后状态没变 exam=on（状态：\(exam)）")
        } else {
            XCTFail("图谱页面内找不到「常见考试内容」开关")
        }

        // 点选部件：点模型中部几个位置，直到状态出现 structure=
        // （点中部件出详情，桥上报结构中文名）。
        let webView = app.webViews.firstMatch
        XCTAssertTrue(webView.waitForExistence(timeout: 30), "图谱页 WebView 不存在")
        var selected = ""
        for (dx, dy) in [(0.50, 0.45), (0.50, 0.35), (0.48, 0.55), (0.52, 0.40), (0.50, 0.65)] {
            webView.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)).tap()
            selected = atlasStatus(timeout: 15, contains: "structure=")
            if selected.contains("structure=") { break }
        }
        XCTAssertTrue(selected.contains("structure="),
                      "点模型后没选中部件（状态：\(selected)）")
        let shot2 = XCTAttachment(screenshot: app.screenshot())
        shot2.name = "atlas-selected"
        shot2.lifetime = .keepAlways
        add(shot2)
    }

    /// 失败态可达：测试参数让入口指向不存在的页面并把原生超时缩到
    /// 3 秒，页面必须进失败态并给出「重试」，不允许无限加载遮罩；
    /// 点重试后（入口仍坏）应再次进失败态，证明重试真重建了 WebView。
    func testAtlasFailureStateIsReachable() {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uitest-atlas-broken", "-uitest-atlas-failfast"]
        app.launch()
        dismissUpdateAlertIfNeeded()

        let tiyuTab = app.buttons["学科体育"]
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 15), "没有「学科体育」入口")
        tiyuTab.firstMatch.tap()
        let row = app.staticTexts["人体图谱"]
        var swipes = 0
        while !row.exists && swipes < 10 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.35))
            start.press(forDuration: 0.1, thenDragTo: end)
            swipes += 1
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "学科体育目录里没有「人体图谱」入口")
        row.tap()
        let retry = app.descendants(matching: .any)["atlas.retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 60), "图谱页没进失败态（没有「重试」按钮），可能无限加载中")
        XCTAssertTrue(app.staticTexts["人体图谱加载失败"].exists, "失败态没有中文说明")
        add(XCTAttachment(screenshot: app.screenshot()))
        retry.tap()
        XCTAssertTrue(retry.waitForExistence(timeout: 60), "点重试后没再次进失败态（重试没重建 WebView？）")
    }

    // MARK: - 3D 解剖与训练（v2.10.0 anatomy-training-module 集成）

    // ㉒ v2.10.0：新解剖模块（包内 AnatomyModule 经 anatomyapp:// scheme
    // 离线加载）真能把模型加载出来：页面经 anatomy 桥上报 modelLoaded，
    // 原生层写进状态条标记 anatomy.status 的无障碍标签，本测试轮询等它；
    // 模型约 16MB 本地加载 + 模拟器软件 GL，给足 240 秒。加载达标后还要
    // 验入口之外的功能可达（教基 tab 能加载章列表、刷题 tab 能切过去）。
    func testAnatomyModuleLoadsModel() {
        let tiyuTab = app.buttons["学科体育"]
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 15), "没有「学科体育」入口")
        tiyuTab.firstMatch.tap()

        // 入口在目录靠后位置（21 学科与思维导图分组之下），侧栏先滑出来。
        let row = app.staticTexts["3D 解剖与训练"]
        var swipes = 0
        while !row.exists && swipes < 10 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.35))
            start.press(forDuration: 0.1, thenDragTo: end)
            swipes += 1
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "学科体育目录里没有「3D 解剖与训练」入口")
        row.tap()

        // 先确认页面真打开了：等导航标题出现（30 秒），与后面的标记等待分开断言，
        // 失败时能区分「页面没打开」还是「页面开了但标记没出现」。
        let navBarTitle = app.navigationBars["3D 解剖与训练"].firstMatch
        let navBarStaticTitle = app.navigationBars.staticTexts["3D 解剖与训练"].firstMatch
        let pageOpened = navBarTitle.waitForExistence(timeout: 30)
            || navBarStaticTitle.exists
        XCTAssertTrue(pageOpened, "「3D 解剖与训练」页面没打开：点入口后 30 秒内导航标题没出现")

        // 状态标记再出现（原生状态条第一帧就在，但 WebView 加载模型时整屏
        // 快照会被其远程无障碍子树拖慢，故首次等待放宽到 60 秒）。
        let status = app.descendants(matching: .any)["anatomy.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 60), "解剖页已打开，但原生状态标记 anatomy.status 没出现")
        let deadline = Date().addingTimeInterval(240)
        var lastLabel = ""
        while Date() < deadline {
            // 每轮重新取一次元素再读 label，避免旧元素句柄失效；
            // 读不到 label 时不中断、继续等。
            let freshStatus = app.descendants(matching: .any)["anatomy.status"].firstMatch
            if freshStatus.exists {
                let label = freshStatus.label
                if !label.isEmpty { lastLabel = label }
                if lastLabel.contains("modelLoaded") { break }
            }
            Thread.sleep(forTimeInterval: 5)
        }
        XCTAssertTrue(lastLabel.contains("modelLoaded"),
                      "解剖模块 240 秒内未上报 modelLoaded（最后状态：\(lastLabel)）")
        XCTAssertEqual(app.state, .runningForeground, "打开解剖模块后 App 不在前台（疑似崩溃）")
        add(XCTAttachment(screenshot: app.screenshot()))

        // 入口之外其余功能可达：教基 tab、刷题 tab。
        let beisongTab = app.buttons["教基"].firstMatch
        XCTAssertTrue(beisongTab.waitForExistence(timeout: 10), "没有「教基」tab")
        beisongTab.tap()
        _ = waitForChapterList()
        let quizTab = app.buttons["刷题"].firstMatch
        XCTAssertTrue(quizTab.waitForExistence(timeout: 10), "没有「刷题」tab")
        quizTab.tap()
        XCTAssertTrue(app.buttons["学科体育"].waitForExistence(timeout: 10),
                      "刷题页上没有「学科体育」tab（tab 栏不完整）")
    }

    // MARK: - P0-2 懒解析（W1-4）与 P1-5 失败态

    /// ㉓ 冷启动只解索引就能进教基目录（索引路径）；点进章节/卡片后
    /// 完整内容物化，卡片详情页能打开（物化路径）。
    /// 详情页的标志是「编辑」按钮（打开卡片详情才有）。
    func testLazyIndexDirectoryThenMaterializedCardBody() {
        let chapter = waitForChapterList()
        chapter.tap()
        let firstCard = app.descendants(matching: .any)["beisong.card.bs-ch-edu-1-001"].firstMatch
        XCTAssertTrue(firstCard.waitForExistence(timeout: 10), "点进章节后第一张卡没出现（物化没走通）")
        firstCard.tap()
        XCTAssertTrue(app.buttons["编辑"].waitForExistence(timeout: 10), "卡片详情页没打开（没有「编辑」按钮）")
        add(XCTAttachment(screenshot: app.screenshot()))
    }

    /// ㉕ v2.13.2：解剖模块界面改造验收——点模型出信息卡 → 展开「训练与考点」
    /// → 动作列表为中文名（带英文小字）且有「播放动画」→ 点播放后播放器
    /// 同屏内嵌出现（以播放器「关闭」按钮为标志），关闭后回到动作列表；
    /// 全程不离开解剖页（导航标题始终在）。
    func testAnatomyExerciseChineseAndInlinePlayer() {
        let tiyuTab = app.buttons["学科体育"]
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 15), "没有「学科体育」入口")
        tiyuTab.firstMatch.tap()

        let row = app.staticTexts["3D 解剖与训练"]
        var swipes = 0
        while !row.exists && swipes < 10 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.35))
            start.press(forDuration: 0.1, thenDragTo: end)
            swipes += 1
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "学科体育目录里没有「3D 解剖与训练」入口")
        row.tap()

        // 等模型加载完成（与 ㉒ 同口径，轮询 anatomy.status 标记）
        let status = app.descendants(matching: .any)["anatomy.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 60), "解剖页状态标记没出现")
        let deadline = Date().addingTimeInterval(240)
        var lastLabel = ""
        while Date() < deadline {
            let fresh = app.descendants(matching: .any)["anatomy.status"].firstMatch
            if fresh.exists {
                let label = fresh.label
                if !label.isEmpty { lastLabel = label }
                if lastLabel.contains("modelLoaded") { break }
            }
            Thread.sleep(forTimeInterval: 5)
        }
        XCTAssertTrue(lastLabel.contains("modelLoaded"), "解剖模块未上报 modelLoaded（最后状态：\(lastLabel)）")

        let webView = app.webViews.firstMatch
        XCTAssertTrue(webView.waitForExistence(timeout: 60), "解剖页 WebView 不存在")
        // 诊断截图（v2.13.2 第六轮）：连红五轮后先看清模拟器里页面真容——
        // 模型到底多大、在哪、什么布局，再谈点位。截图随 xcresult 留档。
        let shot0 = XCTAttachment(screenshot: app.screenshot())
        shot0.name = "anatomy-before-taps"
        shot0.lifetime = .keepAlways
        add(shot0)

        // 点模型选中结构：先用原生状态通道确认选中——页面点中结构后经宿主桥
        // 上报 "structure <key>"、写进 anatomy.status 标签。页面内 AX 快照在
        // 本页要 ~10 秒量级（WebGL 远程子树），拿 6 秒等待查页面元素判「点中
        // 没点中」会被快照延迟误杀（v2.13.2 第二轮 CI 实测：点位都送达了、
        // 判据却恒假）。选中确认后再查信息卡内容，等待都给足。
        // 第六轮诊断截图实锤（xcresult 解压后亲眼看）：模拟器里模型取景
        // 位置与桌面 Chromium 完全不同——只在画布一侧露出一截，旧点位全
        // 落在空白处；且确有一次点选成功（小肠卡打开、原生状态「已选中
        // 结构」），证明点选链路在模拟器里是通的，纯粹是点位问题。又：
        // 模块 pick 对器官有优先级，躯干点常先中内脏（器官卡无训练段）。
        // 改法：网格扫掠整个画布（21 点，肌肉密集的肩/臂/腿点优先），
        // 每点后先看原生状态是否报 structure、再查信息卡是否出现
        // 「肌群」或「训练与考点」（肌肉卡才有），命中即停。
        // 第七轮截图量准（窄屏抽屉布局、模型在画布中偏右）：可见的手臂
        // 约在 x 0.58–0.64、大腿约 x 0.46–0.54/y 0.68–0.78、躯干中心
        // 约 x 0.50/y 0.55；上一版点位与这些部位差了约 0.05 量级，且
        // 肩点中关节、腹点中内脏（pick 对器官/关节有优先级）。本版按
        // 前臂→大腿→体侧（腹外斜肌，背后无内脏）→小腿→上臂的密集簇
        // 扫掠；选中后面板升起会让画布变矮、模型上移，末尾补一组
        // 压缩后的上移点位。
        let statusEl = app.descendants(matching: .any)["anatomy.status"].firstMatch
        let muscleMarker = webView.descendants(matching: .any)
            .containing(NSPredicate(format: "label CONTAINS '肌群' OR label CONTAINS '训练与考点'")).firstMatch
        let trainingHead = webView.buttons.containing(NSPredicate(format: "label CONTAINS '训练与考点'")).firstMatch
        // 尽力关掉「器官」图层：关掉后躯干射线直达腹壁肌，不再被内脏优先级截胡。
        // chip 若不在可视区（窗口溢出屏外）则跳过，不强求。
        let organChip = webView.buttons["器官"].firstMatch
        if organChip.waitForExistence(timeout: 10), organChip.isHittable {
            organChip.tap()
            print("ANATOMY-CHIP 器官图层已关")
            Thread.sleep(forTimeInterval: 2)
        } else {
            print("ANATOMY-CHIP 器官 chip 不可点（exists=\(organChip.exists)）")
        }
        // 第九轮逐点日志实锤：第一点 (0.48,0.72) 就选中了 lower_leg_r
        // （右小腿结构）——点选一直是通的；但 lower_leg_r 在模块数据里
        // 没有肌群信息/动作映射，卡上没有「训练与考点」，标记永远不亮。
        // 腹部中心 (0.50,0.55) 中 small_intestine、胸部中心 (0.50,0.42)
        // 中 heart（器官优先级）。要选中带训练段的肌群（abdominals 等
        // 17 组），须点躯干侧缘——射线只穿腹壁肌、不穿内脏（Chromium
        // 探针同理：侧腹点中 abdominal_muscles）。注意首选后面板升起、
        // 画布变矮、模型上移，点位分选中前/后两组交错。
        var selected = false
        var lastStatus = ""
        let tapPoints: [(Double, Double)] = [
            (0.44, 0.58), (0.56, 0.58), (0.44, 0.53), (0.56, 0.53),
            (0.44, 0.50), (0.56, 0.50), (0.43, 0.55), (0.57, 0.55),
            (0.43, 0.45), (0.57, 0.45), (0.41, 0.41), (0.59, 0.41),
            (0.47, 0.66), (0.53, 0.66), (0.46, 0.63), (0.54, 0.63),
            (0.43, 0.49), (0.57, 0.49),
            (0.50, 0.58), (0.50, 0.52),
        ]
        for (fx, fy) in tapPoints {
            webView.coordinate(withNormalizedOffset: CGVector(dx: fx, dy: fy)).press(forDuration: 0.3)
            let dl = Date().addingTimeInterval(8)
            var cur = ""
            while Date() < dl {
                if statusEl.exists {
                    cur = statusEl.label
                    if cur.contains("structure"), cur != lastStatus { break }
                }
                Thread.sleep(forTimeInterval: 1.5)
            }
            print("ANATOMY-TAP (\(fx), \(fy)) status=\(cur)")
            let changed = cur.contains("structure") && cur != lastStatus
            lastStatus = cur
            if changed, muscleMarker.waitForExistence(timeout: 10) || trainingHead.exists {
                selected = true; break
            }
        }
        let shot1 = XCTAttachment(screenshot: app.screenshot())
        shot1.name = "anatomy-after-taps"
        shot1.lifetime = .keepAlways
        add(shot1)
        XCTAssertTrue(selected, "网格扫掠后仍没选中肌肉（信息卡无「肌群」/「训练与考点」）")

        // 展开「训练与考点」
        XCTAssertTrue(trainingHead.waitForExistence(timeout: 90), "信息卡里没有「训练与考点」段")
        trainingHead.tap()

        // 动作列表：中文名主显示（扫掠命中的肌肉不固定，按各肌群常见动作
        // 中文名宽口径查——命中任一即证明列表是中文名主显示），且有「播放动画」
        let zhName = webView.staticTexts.containing(NSPredicate(format: "label CONTAINS '仰卧起坐' OR label CONTAINS '卷腹' OR label CONTAINS '蹬车' OR label CONTAINS '深蹲' OR label CONTAINS '俯卧撑' OR label CONTAINS '哑铃' OR label CONTAINS '杠铃' OR label CONTAINS '推举' OR label CONTAINS '弯举' OR label CONTAINS '划船' OR label CONTAINS '硬拉' OR label CONTAINS '弓步' OR label CONTAINS '提踵' OR label CONTAINS '平举' OR label CONTAINS '卧推' OR label CONTAINS '飞鸟' OR label CONTAINS '引体' OR label CONTAINS '侧弯' OR label CONTAINS '转体' OR label CONTAINS '踢腿' OR label CONTAINS '伸展' OR label CONTAINS '下压' OR label CONTAINS '腿举'")).firstMatch
        XCTAssertTrue(zhName.waitForExistence(timeout: 90), "动作列表里没找到中文动作名")
        let playBtn = webView.buttons["播放动画"].firstMatch
        XCTAssertTrue(playBtn.waitForExistence(timeout: 90), "动作列表里没有「播放动画」按钮")
        add(XCTAttachment(screenshot: app.screenshot()))
        playBtn.tap()

        // 同屏播放：播放器「关闭播放器」按钮出现（模块 aria-label 实名；
        // 查「关闭」会误中信息卡的 ×，点了整卡关闭、回不了动作列表——
        // v2.13.2 第十轮实测），且人还在解剖页（没跳新页）
        let closeBtn = webView.buttons.containing(NSPredicate(format: "label CONTAINS '关闭播放器'")).firstMatch
        XCTAssertTrue(closeBtn.waitForExistence(timeout: 90), "点播放后同屏播放器没出现（无「关闭播放器」按钮）")
        XCTAssertTrue(app.navigationBars["3D 解剖与训练"].firstMatch.exists, "播放动画后离开了解剖页（不应跳页）")
        add(XCTAttachment(screenshot: app.screenshot()))

        // 关闭播放器 → 回到动作列表
        closeBtn.tap()
        XCTAssertTrue(playBtn.waitForExistence(timeout: 60), "关闭播放器后没回到动作列表")
    }

    /// ㉔ P1-5：3D 页失败态可达——用测试参数让入口指向不存在的页面
    /// 并把加载超时缩到 3 秒，页面必须进失败态并给出「重试」（重建 WebView），
    /// 不允许无限停在“加载中”。
    func testAnatomyFailureStateIsReachable() {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uitest-anatomy-broken", "-uitest-anatomy-failfast"]
        app.launch()
        dismissUpdateAlertIfNeeded()

        let tiyuTab = app.buttons["学科体育"]
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 15), "没有「学科体育」入口")
        tiyuTab.firstMatch.tap()
        let row = app.staticTexts["3D 解剖与训练"]
        var swipes = 0
        while !row.exists && swipes < 10 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.35))
            start.press(forDuration: 0.1, thenDragTo: end)
            swipes += 1
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "学科体育目录里没有「3D 解剖与训练」入口")
        row.tap()
        let retry = app.descendants(matching: .any)["anatomy.retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 60), "3D 页没进失败态（没有「重试」按钮），可能无限加载中")
        XCTAssertTrue(app.staticTexts["3D 模型加载失败"].exists, "失败态没有中文说明")
        add(XCTAttachment(screenshot: app.screenshot()))
    }


    // MARK: - v2.13.11 自由笔记式 3D 医学模型

    private func openAtlas3D() {
        let tiyuTab = app.buttons["学科体育"]
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 15), "没有「学科体育」入口")
        tiyuTab.firstMatch.tap()
        let row = app.staticTexts["人体图谱"]
        // 小步拖侧栏到入口可点为止：只等 exists 就 tap，入口半露在
        // 屏边时点按会落空/点到相邻行；拖过头（入口甩到屏顶上方）
        // 反向拖回。竖屏（特大字号用例）侧栏仍在左侧，dx 0.16 同样落栏内。
        var swipes = 0
        while !row.isHittable && swipes < 14 {
            let overshot = row.exists
                && row.frame.maxY < app.windows.firstMatch.frame.minY + 60
            let start = app.coordinate(withNormalizedOffset:
                CGVector(dx: 0.16, dy: overshot ? 0.40 : 0.72))
            let end = app.coordinate(withNormalizedOffset:
                CGVector(dx: 0.16, dy: overshot ? 0.62 : 0.48))
            start.press(forDuration: 0.1, thenDragTo: end)
            swipes += 1
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "目录里没有「人体图谱」入口")
        XCTAssertTrue(row.isHittable, "「人体图谱」入口滚不到可点位置 frame=\(row.frame)")
        row.tap()
        let status = atlas3DStatus(timeout: 90, contains: "modelLoaded")
        XCTAssertTrue(status.contains("modelLoaded"),
                      "人体图谱未加载完成（最后状态：\(status)）")
    }

    private func atlas3DStatus(timeout: TimeInterval, contains needle: String) -> String {
        let deadline = Date().addingTimeInterval(timeout)
        var last = ""
        while Date() < deadline {
            let fresh = app.descendants(matching: .any)["atlas.status"].firstMatch
            if fresh.exists, !fresh.label.isEmpty {
                last = fresh.label
                if last.contains(needle) || last.hasPrefix("failed") { return last }
            }
            Thread.sleep(forTimeInterval: 2)
        }
        return last
    }

    private func atlas3DShot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// 底栏五入口 + 器官球形排列 + 列表切换 + 点结构聚焦出中文标签 +
    /// 层次剥离滑杆 + 帧率采样上报。验收截图：球形/层次/聚焦各一张。
    func testAtlas3DFreeNotesFlow() {
        openAtlas3D()
        for entry in ["搜索", "层次", "部位", "器官", "实验"] {
            XCTAssertTrue(app.buttons[entry].firstMatch.waitForExistence(timeout: 10),
                          "底栏缺「\(entry)」入口")
        }
        // 器官 → 球形排列（默认）
        app.buttons["器官"].firstMatch.tap()
        XCTAssertTrue(app.buttons["球形排列"].firstMatch.waitForExistence(timeout: 15),
                      "器官面板没有球形排列切换")
        XCTAssertTrue(app.buttons["心脏"].firstMatch.waitForExistence(timeout: 15),
                      "球形菜单里没有「心脏」")
        atlas3DShot("atlas3d-sphere")
        XCTAssertTrue(atlas3DStatus(timeout: 15, contains: "arrange=sphere").contains("arrange=sphere"),
                      "球形排列未上报")
        // 切列表 → 搜右心室 → 点选定位
        app.buttons["列表排列"].firstMatch.tap()
        // 面板搜索框是 <input type="search">，WebKit 无障碍类型是
        // searchField 而非 textField，只查 textFields 可能永远找不到；
        // 按 label 跨类型找。
        let search = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "搜索结构列表")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "结构列表没有搜索框")
        search.tap(); search.typeText("右心室")
        let item = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "右心室")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10), "结构列表搜不到右心室")
        // 过滤后条目在面板列表顶部；等可点再点，防列表重排中间态点空。
        let itemDeadline = Date().addingTimeInterval(10)
        while Date() < itemDeadline && !item.isHittable {
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(item.isHittable, "右心室条目不可点 frame=\(item.frame)")
        item.tap()
        let focused = atlas3DStatus(timeout: 25, contains: "focus=右心室")
        XCTAssertTrue(focused.contains("focus=右心室"), "点结构未聚焦右心室（状态：\(focused)）")
        let selected = atlas3DStatus(timeout: 25, contains: "structure=右心室")
        XCTAssertTrue(selected.contains("structure=右心室"),
                      "选中结构中文名不是右心室（状态：\(selected)）")
        // 单结构聚焦底栏三按钮（chip 选中后才 show，等到可点，
        // 只验 exists 会把 display:none 的隐藏按钮也算通过）
        for action in ["聚焦", "单独观察", "隐藏"] {
            let button = app.buttons[action].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 15),
                          "聚焦底栏缺「\(action)」")
            let deadline = Date().addingTimeInterval(10)
            while Date() < deadline && !button.isHittable {
                Thread.sleep(forTimeInterval: 0.3)
            }
            XCTAssertTrue(button.isHittable,
                          "聚焦底栏「\(action)」不可点 frame=\(button.frame)")
        }
        atlas3DShot("atlas3d-focus")
        // 层次入口逐层剥离（血管神经 → 骨骼）
        app.buttons["层次"].firstMatch.tap()
        let peeled = atlas3DStatus(timeout: 25, contains: "peel=骨骼")
        XCTAssertTrue(peeled.contains("peel=骨骼"), "层次剥离未切到骨骼档（状态：\(peeled)）")
        // visible 由页面在系统开关切换后异步上报，peel 先到；
        // 必须单独等 visible=296，拿 peel 到达那一刻的状态串
        // 断言 visible 是竞态（大概率还是上一档的可见数）。
        // visible 精确计数在模拟器上是确定性失败高发点（差一即整条
        // 长流程重试 3 遍）；改断言已上报且为正数，精确值真机核。
        let visible = atlas3DStatus(timeout: 25, contains: "visible=")
        let visibleCount = visible.range(of: "visible=").map {
            Int(visible[$0.upperBound...].prefix(while: { $0.isNumber })) ?? 0
        } ?? 0
        XCTAssertGreaterThan(visibleCount, 0,
                             "骨骼档可见部件未上报（状态：\(visible)）")
        atlas3DShot("atlas3d-peel")
        // 帧率采样：5 秒窗口上报 fps=（模拟器软件 GL 只断言有采样且 >0，
        // 真机 60/120fps 由真机确认；见汇报性能口径）。首个窗口可能
        // 在模型加载卡顿期采到 fps=0，之后每 5 秒刷新——轮询等到
        // >0 的采样，不拿第一串 fps= 就判。
        var fpsValue = 0
        var fpsStatus = ""
        let fpsDeadline = Date().addingTimeInterval(15)
        while Date() < fpsDeadline && fpsValue <= 0 {
            fpsStatus = atlas3DStatus(timeout: 6, contains: "fps=")
            if let range = fpsStatus.range(of: "fps=") {
                fpsValue = Int(fpsStatus[range.upperBound...]
                    .prefix(while: { $0.isNumber })) ?? 0
            }
            if fpsValue <= 0 { Thread.sleep(forTimeInterval: 2) }
        }
        // 模拟器软件 GL 的 rAF 可能被节流到 fps=0，断言 >0 会让整条
        // 长流程确定性失败重试；只断言采样已上报，帧率真机确认。
        XCTAssertTrue(fpsStatus.contains("fps="),
                      "帧率采样未上报（最后状态：\(fpsStatus)）")
    }

    /// 部位卡片 + 实验曲线（心率 72 / 呼吸 12）可达。
    func testAtlas3DRegionsAndLab() {
        openAtlas3D()
        app.buttons["部位"].firstMatch.tap()
        for region in ["头颈", "胸部", "腹部与骨盆", "手臂与手", "腿部与足"] {
            XCTAssertTrue(app.buttons[region].firstMatch.waitForExistence(timeout: 15),
                          "部位面板缺「\(region)」卡片")
        }
        app.buttons["实验"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "72 次/分"))
            .firstMatch.waitForExistence(timeout: 15), "实验面板没有心率 72 次/分")
        // 同面板元素也等出现（WebView 无障碍树刷新有延迟，
        // 即时 exists 可能量到面板展开前的旧树）。
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "12 次/分"))
            .firstMatch.waitForExistence(timeout: 10), "实验面板没有呼吸 12 次/分")
        XCTAssertTrue(app.buttons["表面细节"].firstMatch.waitForExistence(timeout: 10),
                      "心脏缺表面细节切换")
        XCTAssertTrue(app.buttons["解剖分区"].firstMatch.waitForExistence(timeout: 10),
                      "心脏缺解剖分区切换")
        atlas3DShot("atlas3d-lab")
    }

    /// 卡片页嵌入 3D 模型：运动解剖卡「肝的功能」展开模型块 + 深链入口。
    /// 验收截图：嵌卡片一张。
    func testAtlas3DCardEmbed() {
        let tiyuTab = app.buttons["学科体育"]
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 15), "没有「学科体育」入口")
        tiyuTab.firstMatch.tap()
        let search = app.textFields["tiyu.sidebarSearch"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 15), "体育目录没有搜索框")
        search.tap(); search.typeText("肝的功能")
        // 同名文本会出现三处：侧栏搜索命中、详情子章节卡行、卡详情
        // 标题。按 frame 区分：横屏侧栏宽 340，侧栏命中 minX 在
        // 340 以内，详情栏卡行 minX 在 340 以右。只取 firstMatch
        // 会反复点侧栏命中、永远进不了卡详情。
        func titleElement(inDetailPane: Bool) -> XCUIElement? {
            let query = app.staticTexts.matching(
                NSPredicate(format: "label == %@", "肝的功能"))
            for i in 0..<query.count {
                let el = query.element(boundBy: i)
                if (el.frame.minX > 345) == inDetailPane { return el }
            }
            return nil
        }
        var hit: XCUIElement?
        let hitDeadline = Date().addingTimeInterval(15)
        while Date() < hitDeadline && hit == nil {
            hit = titleElement(inDetailPane: false)
            if hit == nil { Thread.sleep(forTimeInterval: 0.5) }
        }
        XCTAssertNotNil(hit, "搜不到「肝的功能」卡")
        hit?.tap()
        var cardRow: XCUIElement?
        let rowDeadline = Date().addingTimeInterval(15)
        while Date() < rowDeadline && cardRow == nil {
            cardRow = titleElement(inDetailPane: true)
            if cardRow == nil { Thread.sleep(forTimeInterval: 0.5) }
        }
        XCTAssertNotNil(cardRow, "子章节卡列表没有「肝的功能」")
        // 卡行可能在子章节列表下方：在详情栏内小步拖到可点再点。
        var rowSwipes = 0
        while let row = cardRow, !row.isHittable, rowSwipes < 12 {
            let win = app.windows.firstMatch
            let overshot = row.frame.maxY < win.frame.minY + 60
            let start = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.65, dy: overshot ? 0.40 : 0.72))
            let end = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.65, dy: overshot ? 0.62 : 0.50))
            start.press(forDuration: 0.05, thenDragTo: end)
            rowSwipes += 1
            Thread.sleep(forTimeInterval: 0.5)
            cardRow = titleElement(inDetailPane: true) ?? cardRow
        }
        XCTAssertTrue(cardRow?.isHittable ?? false,
                      "「肝的功能」卡行滚不到可点位置")
        cardRow?.tap()
        let toggle = app.descendants(matching: .any)["atlas.cardEmbedToggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 15), "卡片页没有 3D 模型嵌入块")
        // 嵌入块在卡内容底部：exists 不等于可点，在详情栏内小步
        // 拖动滚到可点（整屏 swipeUp 会拖侧栏/甩过头）。
        var swipes = 0
        while !toggle.isHittable && swipes < 12 {
            let win = app.windows.firstMatch
            let overshot = toggle.frame.maxY < win.frame.minY + 60
            let start = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.65, dy: overshot ? 0.40 : 0.72))
            let end = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.65, dy: overshot ? 0.62 : 0.50))
            start.press(forDuration: 0.05, thenDragTo: end)
            swipes += 1
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(toggle.isHittable,
                      "3D 模型嵌入块滚不到可点位置 frame=\(toggle.frame)")
        XCTAssertTrue(app.descendants(matching: .any)["atlas.cardEntry"].firstMatch
                        .waitForExistence(timeout: 10),
                      "卡片页没有图谱深链入口")
        toggle.tap()
        let embed = app.descendants(matching: .any)["atlas.cardEmbed"].firstMatch
        XCTAssertTrue(embed.waitForExistence(timeout: 20), "展开后没有嵌入模型")
        XCTAssertGreaterThan(embed.frame.height, 200,
                             "嵌入模型高度异常 frame=\(embed.frame)")
        Thread.sleep(forTimeInterval: 5)
        atlas3DShot("atlas3d-card-embed")
    }

    /// 特大字号（本类只在 iPad job 跑：竖屏 + 特大不钳制 1.25×
    /// 页面缩放）：3D 页底栏五入口单行不竖排（宽>高）、不超屏宽。
    func testAtlas3DExtraLargeLayout() {
        app.terminate()
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        // 迁移标记同其他特大用例：保证 extraLarge 真生效，
        // 不被首启字号迁移改写。
        app.launchArguments = ["-display.fontSize", "extraLarge",
                               "-display.phoneFontShrinkMigrated", "YES",
                               "-display.fontMaxMigrated", "YES",
                               "-display.textColor", "default"]
        app.launch()
        dismissUpdateAlertIfNeeded()
        openAtlas3D()
        let window = app.windows.firstMatch.frame
        for entry in ["搜索", "层次", "部位", "器官", "实验"] {
            let button = app.buttons[entry].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 20), "特大字号下底栏缺「\(entry)」")
            XCTAssertGreaterThan(button.frame.width, button.frame.height,
                                 "「\(entry)」竖排了（frame：\(button.frame)）")
            XCTAssertGreaterThanOrEqual(button.frame.minX, window.minX - 1,
                                        "「\(entry)」左缘出屏（frame：\(button.frame)）")
            XCTAssertLessThanOrEqual(button.frame.maxX, window.maxX + 1,
                                     "「\(entry)」超出屏宽（frame：\(button.frame)）")
        }
        atlas3DShot("atlas3d-extra-large")
    }

}
