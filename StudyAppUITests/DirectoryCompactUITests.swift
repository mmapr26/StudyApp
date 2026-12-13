import XCTest
import UIKit

/// 目录连续紧凑布局（2026-12-13 用户 iPad 截图反馈：左侧目录是分开的几块、
/// 块与块/行与行之间空白明显）。改造：目录 List 改 plain 连续行 + 细分隔线、
/// 全目录同底色、顶部搜索/对比/chips 按统一间距（左右 12、块间 6）融入排布。
/// 本类断言三件事，教基/体育、iPad/iPhone 都验：
/// 1. 元素全保留且同框：搜索框（iPad 内嵌框）、对比条、筛选 chips（教基）、
///    Aa 字体按钮、编辑目录、第一章/第一学科行都在首屏；
/// 2. 同屏可见章节/学科行数达标（连续紧凑后首屏应能看到更多行）；
/// 3. 相邻行间隙与顶部块间间隙有上限（不再有大块留白）。
/// 实测数值打进日志（DIRECTORY-COMPACT 前缀），截图留证。
final class DirectoryCompactUITests: XCTestCase {
    private var app: XCUIApplication!

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        // iPad 横屏侧栏才并排显示；iPhone 竖屏看全宽列表
        XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
        app = XCUIApplication()
        app.launchArguments = ["-display.fontSize", "standard", "-display.textColor", "default"]
        app.launch()
        dismissUpdateAlertIfNeeded()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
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

    private func shot(_ name: String) {
        let att = XCTAttachment(screenshot: app.screenshot())
        att.name = name
        att.lifetime = .keepAlways
        add(att)
    }

    /// 首屏完全可见的目录行（identifier 前缀匹配）：frame 落在窗口内才算同屏。
    /// 按 identifier 去重（List 选择态偶尔让同一行在无障碍树里出现两次）。
    /// 注意 iPhone 上 App 无启动屏、跑 320×480 兼容模式：app.frame 是
    /// 兼容坐标（高 480），元素 frame 是设备坐标（高 874），两者不能混用——
    /// 可见性与比例一律用窗口 frame（2026-12-13 CI 实测）。
    private func visibleRows(prefix: String) -> [XCUIElement] {
        let query = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
        let window = app.windows.firstMatch.frame
        var seen = Set<String>()
        var rows: [XCUIElement] = []
        for i in 0..<query.count {
            let el = query.element(boundBy: i)
            let f = el.frame
            if f.height > 0, f.minY >= window.minY, f.maxY <= window.maxY,
               f.minX >= window.minX, f.maxX <= window.maxX,
               seen.insert(el.identifier).inserted {
                rows.append(el)
            }
        }
        return rows.sorted { $0.frame.minY < $1.frame.minY }
    }

    /// 相邻行纵向间隙（下一行顶 − 上一行底）的中位数与最大值。
    /// 中位数代表常规行距；最大值通常落在分组标题处（标题本身占一行）。
    private func gaps(of rows: [XCUIElement]) -> (median: CGFloat, max: CGFloat) {
        guard rows.count > 1 else { return (0, 0) }
        let values = zip(rows, rows.dropFirst()).map { $1.frame.minY - $0.frame.maxY }.sorted()
        return (values[values.count / 2], values.last ?? 0)
    }

    /// 教基目录：元素同框 + 同屏章行数 + 间隙上限（iPad 侧栏 / iPhone 列表共用）。
    func testBeisongDirectoryIsContinuous() {
        let firstChapter = element("beisong.chapter.ch-edu-1")
        XCTAssertTrue(firstChapter.waitForExistence(timeout: 15), "教基第一章没出现")

        // 元素全保留：对比条、筛选 chips、Aa、编辑目录（iPad 还有内嵌搜索框）
        let compare = element("compare.savedEntry")
        XCTAssertTrue(compare.waitForExistence(timeout: 5), "目录「对比」条不见了")
        for chip in ["全部", "教育学", "心理学", "教育心理学", "小四门"] {
            XCTAssertTrue(app.buttons[chip].firstMatch.exists, "筛选 chip「\(chip)」不见了")
        }
        XCTAssertTrue(element("fontSettings.button").exists, "Aa 字体按钮不见了")
        XCTAssertTrue(app.buttons[isPad ? "教基编辑目录" : "编辑目录"].firstMatch.exists, "「编辑目录」不见了")
        if isPad {
            XCTAssertTrue(app.textFields["beisong.sidebarSearch"].exists, "侧栏搜索框不见了")
        }

        let rows = visibleRows(prefix: "beisong.chapter.")
        let g = gaps(of: rows)
        NSLog("DIRECTORY-COMPACT beisong %@ visibleChapters=%d medianGap=%.1f maxGap=%.1f firstChapterMinY=%.1f windowH=%.1f rows=%@",
              isPad ? "iPad" : "iPhone", rows.count, g.median, g.max,
              firstChapter.frame.minY, app.windows.firstMatch.frame.height,
              rows.map { "\($0.identifier)@\(Int($0.frame.minY))" }.joined(separator: ","))
        shot(isPad ? "directory-compact-beisong-ipad" : "directory-compact-beisong-iphone")

        // 连续紧凑后首屏章行数：iPad ≥10（教育学共 14 章）；iPhone 兼容模式
        // 逻辑高只有 480、顶部导航+搜索+chips 占大半，实测 3 行、标题改
        // inline 后应 ≥4。实测行数打日志留证。
        XCTAssertGreaterThanOrEqual(rows.count, isPad ? 10 : 4,
                                    "首屏可见章行只有 \(rows.count)，目录仍不够连续紧凑")
        // 常规行间隙中位数 ≤14pt（行内容高约 38 + 上下内边距 2+2，分隔线在间隙里）
        XCTAssertLessThanOrEqual(g.median, isPad ? 14 : 16, "章行之间间隙中位数 \(g.median)pt，仍有大块留白")
        // 最大间隙（分组标题处）≤56pt：标题行约 26 + 上 8 下 2 + 行内边距
        XCTAssertLessThanOrEqual(g.max, isPad ? 56 : 80, "章行最大间隙 \(g.max)pt，分组之间仍是分块大空档")
        // 第一章不被顶部块顶下去。比例按窗口帧算且扣掉窗口原点：
        // iPhone 兼容模式窗口居中留黑边（原点 y≈135、高 603，CI 实测），
        // 直接拿元素 y 除窗口高会虚高。
        let win = app.windows.firstMatch.frame
        // iPad 实测 338.8/768≈0.44（顶部行+搜索+对比+两行 chips+分组标题），门槛 0.46
        XCTAssertLessThan((firstChapter.frame.minY - win.minY) / win.height,
                          isPad ? 0.46 : 0.65,
                          "第一章被顶部区域顶到屏幕下部")
    }

    /// 体育目录：同口径验学科行（无 chips，顶部只有搜索+对比，首屏应更多）。
    func testTiyuDirectoryIsContinuous() {
        let tiyuTab = app.buttons["学科体育"].firstMatch
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 15), "没有「学科体育」入口")
        tiyuTab.tap()

        let firstSubject = element("tiyu.subject.运动解剖学")
        XCTAssertTrue(firstSubject.waitForExistence(timeout: 15), "体育第一学科没出现")
        XCTAssertTrue(element("compare.savedEntry").waitForExistence(timeout: 5), "目录「对比」条不见了")
        XCTAssertTrue(element("fontSettings.button").exists, "Aa 字体按钮不见了")
        XCTAssertTrue(app.buttons[isPad ? "体育编辑目录" : "编辑目录"].firstMatch.exists, "「编辑目录」不见了")
        if isPad {
            XCTAssertTrue(app.textFields["tiyu.sidebarSearch"].exists, "侧栏搜索框不见了")
        }

        let rows = visibleRows(prefix: "tiyu.subject.")
        let g = gaps(of: rows)
        NSLog("DIRECTORY-COMPACT tiyu %@ visibleSubjects=%d medianGap=%.1f maxGap=%.1f firstSubjectMinY=%.1f windowH=%.1f rows=%@",
              isPad ? "iPad" : "iPhone", rows.count, g.median, g.max,
              firstSubject.frame.minY, app.windows.firstMatch.frame.height,
              rows.map { "\($0.identifier)@\(Int($0.frame.minY))" }.joined(separator: ","))
        shot(isPad ? "directory-compact-tiyu-ipad" : "directory-compact-tiyu-iphone")

        // iPhone 兼容模式实测 6 行（标题 inline 后应更多），iPad ≥10
        XCTAssertGreaterThanOrEqual(rows.count, isPad ? 10 : 6,
                                    "首屏可见学科行只有 \(rows.count)，目录仍不够连续紧凑")
        XCTAssertLessThanOrEqual(g.median, isPad ? 14 : 16, "学科行之间间隙中位数 \(g.median)pt，仍有大块留白")
        XCTAssertLessThanOrEqual(g.max, isPad ? 56 : 80, "学科行最大间隙 \(g.max)pt，分组之间仍是分块大空档")
        let win = app.windows.firstMatch.frame
        XCTAssertLessThan((firstSubject.frame.minY - win.minY) / win.height,
                          isPad ? 0.42 : 0.42,
                          "第一学科被顶部区域顶到屏幕下部")
    }
}
