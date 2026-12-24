import XCTest

/// autoFreq 自动高频标识层 UI 测试。
///
/// 用 -uitest-autofreq-seed 合成映射（见 AutoFreqStore.seedMappings）：
/// - 知识点边界：bs-ch-edu-1-001 题次 3（达阈值，出徽标），
///   bs-ch-edu-1-002 题次 2（未达阈值，不出徽标）；
/// - 章节边界：第 2–6 章频次 50/40/30/20/10 进 Top 5（第 6 章压线），
///   第 1 章合计 5 为第 6 名（不出高频章徽标）。
/// 种子模式强制开关为开，不受上次测试留下的关闭状态影响。
final class AutoFreqUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        // iPad 横屏侧栏才并排显示章列表（与 StudyAppUITests 同款教训）。
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["-uitest-autofreq-seed", "-display.fontSize", "standard",
                               "-display.textColor", "default"]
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

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// 在指定横坐标处小步拖拽，直到元素出现。app.swipeUp/Down 从
    /// 屏幕中心滑，iPad 上滚的是详情区不是侧栏（CI 实测章行滚不回）；
    /// 侧栏拖拽点取 x=0.14（侧栏 340pt / 横屏宽约 1180pt），
    /// 详情区取 0.65，全宽页取 0.5。
    private func scrollUntilExists(_ element: XCUIElement,
                                   dragX: CGFloat = 0.5,
                                   timeout: TimeInterval = 1) -> Bool {
        for _ in 0..<10 where !element.exists {
            drag(dragX: dragX, up: true)
            _ = element.waitForExistence(timeout: timeout)
        }
        return element.exists
    }

    private func drag(dragX: CGFloat, up: Bool) {
        let start = app.coordinate(withNormalizedOffset:
            CGVector(dx: dragX, dy: up ? 0.70 : 0.30))
        let end = app.coordinate(withNormalizedOffset:
            CGVector(dx: dragX, dy: up ? 0.40 : 0.60))
        start.press(forDuration: 0.01, thenDragTo: end,
                    withVelocity: XCUIGestureVelocity(rawValue: 600),
                    thenHoldForDuration: 0.01)
    }

    func testAutoFreqBadgesThresholdsAndToggleKeepsManualStars() {
        // 目录：第 1 章是第 6 名，不出高频章徽标；先确认章列表已加载。
        // 用稳定 identifier 找章行：List(selection:) 行的无障碍元素类型
        // 会在 Button / Other 间漂移，按类型 + label 查滚动后会失配。
        let chapter1 = element("beisong.chapter.ch-edu-1")
        XCTAssertTrue(chapter1.waitForExistence(timeout: 15), "教基章列表没出现")
        XCTAssertFalse(element("autofreq.chapter.ch-edu-1").exists,
                       "第 1 章频次第 6 名，不应有高频章徽标")

        // 目录：第 6 章压线进 Top 5，出高频章徽标（可能要滚一下侧栏/列表）。
        let chapter6Badge = element("autofreq.chapter.ch-edu-6")
        let chapterList = element("beisong.chapterList")
        for _ in 0..<10 where !chapter6Badge.exists {
            chapterList.swipeUp()
            _ = chapter6Badge.waitForExistence(timeout: 0.5)
        }
        if !chapter6Badge.exists {
            let att = XCTAttachment(screenshot: app.screenshot())
            att.name = "diag-autofreq-noChapter6Badge"
            att.lifetime = .deleteOnSuccess
            add(att)
        }
        XCTAssertTrue(chapter6Badge.waitForExistence(timeout: 5),
                      "第 6 章压线进 Top 5，应有高频章徽标")

        // 进第 1 章：题次 3 的卡出高频徽标，题次 2 的卡不出；人工 ★★★ 在。
        // 滚过头时第 1 章可能已不在屏上，先滚回顶部再点。
        // 对目录 List 本身 swipeDown 滚回顶部：坐标 press-drag 起手
        // 落在章行按钮上会被行选择吃掉，十次也滚不回（CI 实测）。
        for _ in 0..<10 where !chapter1.isHittable {
            chapterList.swipeDown()
            _ = chapter1.waitForExistence(timeout: 0.5)
        }
        XCTAssertTrue(chapter1.isHittable, "第 1 章行滚回后仍不可点")
        chapter1.tap()

        let knowledgeBadge = element("autofreq.knowledge.bs-ch-edu-1-001")
        XCTAssertTrue(scrollUntilExists(knowledgeBadge, dragX: 0.65),
                      "题次 3 达阈值，应有自动高频徽标")
        XCTAssertFalse(element("autofreq.knowledge.bs-ch-edu-1-002").exists,
                       "题次 2 未达阈值，不应有自动高频徽标")
        let manualStars = app.staticTexts
            .matching(NSPredicate(format: "label == %@", "★★★"))
            .firstMatch
        XCTAssertTrue(manualStars.waitForExistence(timeout: 5), "人工 ★★★ 徽标应与自动高频徽标并存")

        // 关开关：「我的 → 显示与布局 → 自动高频标识」。
        let myTab = app.buttons["我的"].firstMatch
        XCTAssertTrue(myTab.waitForExistence(timeout: 10), "没有「我的」入口")
        myTab.tap()
        let toggle = app.switches["autofreq.toggle"].firstMatch
        XCTAssertTrue(scrollUntilExists(toggle), "显示与布局里没有自动高频标识开关")
        // 种子模式强制开关为开，这里点一下即关。
        toggle.tap()

        // 回教基：自动高频徽标消失，人工 ★★★ 完整保留。
        let beisongTab = app.buttons["教基"].firstMatch
        XCTAssertTrue(beisongTab.waitForExistence(timeout: 10), "没有「教基」入口")
        beisongTab.tap()
        XCTAssertTrue(manualStars.waitForExistence(timeout: 10),
                      "关掉自动高频后人工 ★★★ 应完整保留")
        XCTAssertFalse(element("autofreq.knowledge.bs-ch-edu-1-001").exists,
                       "关掉开关后自动高频徽标应消失")
        add(XCTAttachment(screenshot: app.screenshot()))
    }
}
