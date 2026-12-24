import XCTest
import UIKit

/// 目录连续紧凑布局（2026-12-13 用户 iPad 截图反馈：左侧目录是分开的几块、
/// 块与块/行与行之间空白明显）。改造：目录 List 改 plain 连续行 + 细分隔线、
/// 全目录同底色、顶部搜索/对比/chips 按统一间距（左右 12、块间 6）融入排布。
/// 本类断言四件事，教基/体育、iPad/iPhone 都验：
/// 1. 元素全保留且同框：搜索框（iPad 内嵌框）、对比条、筛选 chips（教基）、
///    Aa 字体按钮、编辑目录、第一章/第一学科行都在首屏；
/// 2. 同屏可见章节/学科行数达标（连续紧凑后首屏应能看到更多行）；
/// 3. 相邻行间隙有上限——不只首屏未展开态，展开板块/小节、搜索态、
///    筛选态、滚到附录/图谱入口区都验（2026-12-18 真机仍见中间空格，
///    目录已换 spacing=0 连续栈，间隙只剩行内边距+分组标题本身）；
/// 4. 打开章节/卡片内容后目录栏与内容栏 frame 不重叠（iPad 分栏），
///    iPhone 推入详情后目录不再压在内容上；
/// 5. 教基顶部筛选 chips 左对齐紧凑流式排布（2026-12-20 用户截图
///    圈出横向大空档）：同排相邻间隙 ≤10pt、第二行左对齐。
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
        // 展开态持久化：残留展开时盲切换会把展开点成收起、重试救不回；
        // 用 reset 参数清持久化（参数域钉 @AppStorage 同键会覆盖 App 内写入）。
        app.launchArguments = ["-display.fontSize", "standard", "-display.textColor", "default",
                               "-autoFreq.enabled", "YES",
                               "-uitest-directory-reset", "-uitest-clear-compare-basket",
                               "-uitest-disable-update-check"]
        app.launch()
        dismissUpdateAlertIfNeeded()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    private func dismissUpdateAlertIfNeeded() {
        // 启动参数已禁用更新检查，弹窗不可能出现；即时检查即可，不白等 2 秒。
        let alert = app.alerts.firstMatch
        if alert.exists, alert.buttons["稍后"].exists {
            alert.buttons["稍后"].tap()
        }
    }

    /// 小步方向感知拖动把目标滚到可点：exists 不等于可点（可能只露一条边
    /// 或被底栏压住），直接 tap 会点空/点错行；整屏 swipeUp 又会甩过头。
    private func scrollToHittable(_ target: XCUIElement, _ name: String) {
        let win = app.windows.firstMatch
        for _ in 0..<10 where !(target.exists && target.isHittable) {
            let overshot = target.exists && target.frame.midY < win.frame.minY + 120
            let start = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.5, dy: overshot ? 0.40 : 0.72))
            let end = win.coordinate(withNormalizedOffset:
                CGVector(dx: 0.5, dy: overshot ? 0.62 : 0.50))
            start.press(forDuration: 0.05, thenDragTo: end)
            _ = target.waitForExistence(timeout: 0.25)
        }
        XCTAssertTrue(target.exists && target.isHittable,
                      "\(name)滚不到可点位置 frame=\(target.frame)")
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func shot(_ name: String) {
        let att = XCTAttachment(screenshot: app.screenshot())
        att.name = name
        att.lifetime = .deleteOnSuccess
        add(att)
    }

    /// 首屏完全可见的目录行（identifier 前缀匹配）：frame 落在窗口内才算同屏。
    /// 按 identifier 去重（List 选择态偶尔让同一行在无障碍树里出现两次）。
    /// 可见性与比例一律用窗口 frame，不用 app.frame（v2.13.9 已补
    /// 启动屏、iPhone 按真实分辨率渲染，不再有 320×480 兼容坐标）。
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


    /// iPad 分栏不重叠断言：目录栏右缘 ≤ 内容栏左缘（留 1pt 分隔线容差），
    /// 且两栏都有实际宽度。frame 取自两栏容器的 accessibilityIdentifier。
    private func assertPanesDoNotOverlap(sidebarId: String, detailId: String, _ context: String) {
        let sidebar = element(sidebarId)
        let detail = element(detailId)
        XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "\(context)：目录栏容器 \(sidebarId) 没出现")
        XCTAssertTrue(detail.waitForExistence(timeout: 10), "\(context)：内容栏容器 \(detailId) 没出现")
        NSLog("DIRECTORY-OVERLAP %@ sidebar=%@ detail=%@", context,
              "\(sidebar.frame)", "\(detail.frame)")
        XCTAssertGreaterThan(sidebar.frame.width, 40, "\(context)：目录栏宽度异常 \(sidebar.frame)")
        XCTAssertGreaterThan(detail.frame.width, 200, "\(context)：内容栏宽度异常 \(detail.frame)")
        XCTAssertLessThanOrEqual(sidebar.frame.maxX, detail.frame.minX + 1,
                                 "\(context)：目录栏与内容栏重叠 sidebar=\(sidebar.frame) detail=\(detail.frame)")
    }

    /// 一组可见行的间隙上限断言（展开/搜索/筛选/入口区共用）。
    private func assertGaps(_ rows: [XCUIElement], medianMax: CGFloat, maxMax: CGFloat, _ context: String) {
        XCTAssertGreaterThan(rows.count, 1, "\(context)：可见行只有 \(rows.count)，没法验连续性")
        let g = gaps(of: rows)
        NSLog("DIRECTORY-COMPACT %@ rows=%d medianGap=%.1f maxGap=%.1f", context, rows.count, g.median, g.max)
        XCTAssertLessThanOrEqual(g.median, medianMax, "\(context)：行间隙中位数 \(g.median)pt 仍有空格")
        XCTAssertLessThanOrEqual(g.max, maxMax, "\(context)：行最大间隙 \(g.max)pt 仍有空格")
    }

    /// 教基目录：元素同框 + 同屏章行数 + 间隙上限（iPad 侧栏 / iPhone 列表共用）。
    func testBeisongDirectoryIsContinuous() {
        let firstChapter = element("beisong.chapter.ch-edu-1")
        XCTAssertTrue(firstChapter.waitForExistence(timeout: 15), "教基第一章没出现")

        // 元素全保留：对比条、筛选 chips、Aa、编辑目录（iPad 还有内嵌搜索框）
        let compare = element("compare.savedEntry")
        XCTAssertTrue(compare.waitForExistence(timeout: 5), "目录「对比」条不见了")
        for chip in ["全部", "教育学", "心理学", "教育心理学", "小四门"] {
            XCTAssertTrue(app.buttons[chip].firstMatch.waitForExistence(timeout: 5), "筛选 chip「\(chip)」不见了")
        }
        XCTAssertTrue(element("fontSettings.button").waitForExistence(timeout: 5), "Aa 字体按钮不见了")
        XCTAssertTrue(app.buttons[isPad ? "教基编辑目录" : "编辑目录"].firstMatch.waitForExistence(timeout: 5), "「编辑目录」不见了")
        if isPad {
            XCTAssertTrue(app.textFields["beisong.sidebarSearch"].waitForExistence(timeout: 5), "侧栏搜索框不见了")
        }

        let rows = visibleRows(prefix: "beisong.chapter.")
        let g = gaps(of: rows)
        NSLog("DIRECTORY-COMPACT beisong %@ visibleChapters=%d medianGap=%.1f maxGap=%.1f firstChapterMinY=%.1f windowH=%.1f rows=%@",
              isPad ? "iPad" : "iPhone", rows.count, g.median, g.max,
              firstChapter.frame.minY, app.windows.firstMatch.frame.height,
              rows.map { "\($0.identifier)@\(Int($0.frame.minY))" }.joined(separator: ","))
        shot(isPad ? "directory-compact-beisong-ipad" : "directory-compact-beisong-iphone")

        // 连续紧凑后首屏章行数：iPad ≥10（教育学共 14 章）；iPhone
        // v2.13.9 补启动屏后按真实高度渲染、首屏行数只会比旧兼容
        // 模式更多，≥4 维持旧门槛（不贴线抬高，免得小屏机型误红）。
        // 实测行数打日志留证。
        XCTAssertGreaterThanOrEqual(rows.count, isPad ? 10 : 4,
                                    "首屏可见章行只有 \(rows.count)，目录仍不够连续紧凑")
        // 常规行间隙中位数 ≤8pt（连续栈里只剩上下行内边距 2+2 + 分隔线）
        XCTAssertLessThanOrEqual(g.median, 8, "章行之间间隙中位数 \(g.median)pt，仍有大块留白")
        // 最大间隙（分组标题处）≤40pt：标题行约 26（上 6 下 2）+ 行内边距
        XCTAssertLessThanOrEqual(g.max, isPad ? 40 : 44, "章行最大间隙 \(g.max)pt，分组之间仍是分块大空档")
        // 第一章不被顶部块顶下去。比例按窗口帧算且扣掉窗口原点。
        let win = app.windows.firstMatch.frame
        // iPad 实测 338.8/768≈0.44（顶部行+搜索+对比+两行 chips+分组标题），门槛 0.46
        XCTAssertLessThan((firstChapter.frame.minY - win.minY) / win.height,
                          isPad ? 0.46 : 0.65,
                          "第一章被顶部区域顶到屏幕下部")
    }

    /// 教基顶部筛选 chips 紧凑流式排布（2026-12-20 用户第三次报目录
    /// 空格，iPad 截图圈出 chips 横向大空档：原三列 flexible 网格把
    /// 列宽均分给短 chip，列内留白即空档）。iPad 侧栏与 iPhone 共用
    /// 同一份 partChips，两边都验：同排相邻 chip 横向间隙 ≤10pt
    /// （设计间距 8 + frame 容差 2）、第二行与首行左缘对齐（≤2pt）、
    /// 行距 ≤8pt（设计 6 + 容差 2）、全部 chip 可见可点不截断。
    func testBeisongPartChipsAreCompactFlow() {
        // id 与数据 parts 一致：全部 / edu 教育学 / psy 心理学 /
        // edpsy 教育心理学 / small4 小四门
        let chipIds = ["全部", "edu", "psy", "edpsy", "small4"]
        var chips: [XCUIElement] = []
        for id in chipIds {
            let chip = element("beisong.partChip.\(id)")
            XCTAssertTrue(chip.waitForExistence(timeout: 15),
                          "筛选 chip beisong.partChip.\(id) 没出现")
            chips.append(chip)
        }

        // 全部可见、不截断：frame 落在窗口内且可点；
        // 五字「教育心理学」必须宽于三字「教育学」（被压窄截断会等宽）
        let window = app.windows.firstMatch.frame
        for chip in chips {
            XCTAssertTrue(chip.isHittable, "chip \(chip.identifier) 不可点 frame=\(chip.frame)")
            XCTAssertGreaterThanOrEqual(chip.frame.minX, window.minX - 1,
                                        "chip \(chip.identifier) 左缘出窗口 frame=\(chip.frame)")
            XCTAssertLessThanOrEqual(chip.frame.maxX, window.maxX + 1,
                                     "chip \(chip.identifier) 右缘出窗口被切 frame=\(chip.frame)")
        }
        XCTAssertGreaterThan(chips[3].frame.width, chips[1].frame.width,
                             "「教育心理学」chip 宽 \(chips[3].frame.width) 不大于「教育学」\(chips[1].frame.width)，疑被截断")

        // 按 minY 分行（同排 minY 差 ≤2pt 容差），行内按 minX 排序
        var rows: [[XCUIElement]] = []
        for chip in chips.sorted(by: { $0.frame.minY < $1.frame.minY }) {
            if let first = rows.last?.first,
               abs(chip.frame.minY - first.frame.minY) <= 2 {
                rows[rows.count - 1].append(chip)
            } else {
                rows.append([chip])
            }
        }
        rows = rows.map { $0.sorted { $0.frame.minX < $1.frame.minX } }
        NSLog("DIRECTORY-COMPACT partChips %@ rows=%@",
              isPad ? "iPad" : "iPhone",
              rows.map { row in
                  row.map { "\($0.identifier)@\(Int($0.frame.minX)),\(Int($0.frame.minY))w\(Int($0.frame.width))" }
                      .joined(separator: " ")
              }.joined(separator: " | "))

        // chips 区特写截图留证（只截容器区，空档一眼可见）
        let chipsArea = element("beisong.partChips")
        XCTAssertTrue(chipsArea.waitForExistence(timeout: 5), "chips 容器 beisong.partChips 没出现")
        let att = XCTAttachment(screenshot: chipsArea.screenshot())
        att.name = isPad ? "directory-top-chips-closeup-ipad" : "directory-top-chips-closeup-iphone"
        att.lifetime = .deleteOnSuccess
        add(att)

        // 换行口径按实测推导，不写死容器宽阈值：v2.13.9 补启动屏后
        // iPhone 按真实宽度（≥375）渲染，五 chip 一行放得下属正常；
        // iPad 侧栏 300–340（容器 frame 含左右 padding 12）放不下
        // 必须换行。容器 frame 是否含 padding 在不同系统版本口径
        // 可能漂移，故可用宽按「容器宽 − 24」保守估：五 chip 实测
        // 总宽 + 间距超过可用宽时必须 ≥2 行，否则应恰好 1 行
        // （多出一行说明被无谓撑开）。iPad 另加硬断言 ≥2 行，
        // 保证侧栏换行这条防回归不被实测推导稀释。
        let containerWidth = chipsArea.frame.width
        let chipsTotalWidth = chips.reduce(CGFloat(0)) { $0 + $1.frame.width }
            + 7 * CGFloat(chips.count - 1)
        // 可用宽按 chips 实际所在容器推导：iPad chips 在 300–340pt
        // 侧栏里，可用宽是侧栏宽而非窗口宽（旧口径用窗宽推导，
        // iPad 上必然误判「放得进却排 2 行」与硬断言 ≥2 行自相
        // 矛盾、每轮必红）；iPhone 全宽即窗口宽。容器 frame 语义
        // 随系统版本漂移，只打日志不作判据。
        let sidebarWidth = element("beisong.sidebar").frame.width
        let availableWidth = (isPad && sidebarWidth > 0 ? sidebarWidth : window.width) - 24
        NSLog("DIRECTORY-COMPACT partChips container=%.1f chipsTotal=%.1f available=%.1f rows=%d",
              containerWidth, chipsTotalWidth, availableWidth, rows.count)
        if isPad {
            XCTAssertGreaterThanOrEqual(rows.count, 2,
                                        "iPad 侧栏 chips 只有 \(rows.count) 行，窄侧栏下没换行（疑被压窄或切掉）")
        }
        if chipsTotalWidth > availableWidth + 1 {
            XCTAssertGreaterThanOrEqual(rows.count, 2,
                                        "chips 总宽 \(chipsTotalWidth) 超过可用宽 \(availableWidth) 却只有 \(rows.count) 行（疑被压窄或切掉）")
        } else {
            XCTAssertEqual(rows.count, 1,
                           "chips 总宽 \(chipsTotalWidth) 放得进可用宽 \(availableWidth) 却排了 \(rows.count) 行（疑被撑开）")
        }
        // 每 chip 不许被压窄截断：字号 13（iPad regular 宽再 ×1.07），
        // 宽下限按字数×12 + 左右 padding 16 − 容差 2 估。
        for (chip, charCount) in zip(chips, [2, 3, 3, 5, 3]) {
            XCTAssertGreaterThanOrEqual(chip.frame.width,
                                        CGFloat(charCount) * 12 + 14,
                                        "chip \(chip.identifier) 宽 \(chip.frame.width) 过窄，疑被截断")
        }
        for (index, row) in rows.enumerated() {
            for (prev, next) in zip(row, row.dropFirst()) {
                let gap = next.frame.minX - prev.frame.maxX
                NSLog("DIRECTORY-COMPACT partChips row%d %@->%@ gap=%.1f",
                      index + 1, prev.identifier, next.identifier, gap)
                XCTAssertGreaterThanOrEqual(gap, -1,
                                            "第 \(index + 1) 行 chip 重叠：\(prev.identifier) 与 \(next.identifier) 间隙 \(gap)pt")
                XCTAssertLessThanOrEqual(gap, 10,
                                         "第 \(index + 1) 行相邻 chip 横向间隙 \(gap)pt，仍有大空档（设计 7pt）")
            }
        }
        // 第二行左对齐 + 行距紧凑
        if rows.count >= 2, let firstRowFirst = rows[0].first, let secondRowFirst = rows[1].first {
            XCTAssertLessThanOrEqual(abs(secondRowFirst.frame.minX - firstRowFirst.frame.minX), 2,
                                     "第二行没左对齐：首行左缘 \(firstRowFirst.frame.minX)，第二行左缘 \(secondRowFirst.frame.minX)")
            let rowGap = secondRowFirst.frame.minY - firstRowFirst.frame.maxY
            NSLog("DIRECTORY-COMPACT partChips rowGap=%.1f", rowGap)
            XCTAssertGreaterThanOrEqual(rowGap, -1, "chips 两行重叠，行距 \(rowGap)pt")
            XCTAssertLessThanOrEqual(rowGap, 8, "chips 行距 \(rowGap)pt 仍有空档（设计 6pt）")
        }
    }

    /// 体育目录：同口径验学科行（无 chips，顶部只有搜索+对比，首屏应更多）。
    func testTiyuDirectoryIsContinuous() {
        let tiyuTab = app.buttons["学科体育"].firstMatch
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 15), "没有「学科体育」入口")
        tiyuTab.tap()

        let firstSubject = element("tiyu.subject.运动解剖学")
        XCTAssertTrue(firstSubject.waitForExistence(timeout: 15), "体育第一学科没出现")
        XCTAssertTrue(element("compare.savedEntry").waitForExistence(timeout: 5), "目录「对比」条不见了")
        XCTAssertTrue(element("fontSettings.button").waitForExistence(timeout: 5), "Aa 字体按钮不见了")
        XCTAssertTrue(app.buttons[isPad ? "体育编辑目录" : "编辑目录"].firstMatch.waitForExistence(timeout: 5), "「编辑目录」不见了")
        if isPad {
            XCTAssertTrue(app.textFields["tiyu.sidebarSearch"].waitForExistence(timeout: 5), "侧栏搜索框不见了")
        }

        let rows = visibleRows(prefix: "tiyu.subject.")
        let g = gaps(of: rows)
        NSLog("DIRECTORY-COMPACT tiyu %@ visibleSubjects=%d medianGap=%.1f maxGap=%.1f firstSubjectMinY=%.1f windowH=%.1f rows=%@",
              isPad ? "iPad" : "iPhone", rows.count, g.median, g.max,
              firstSubject.frame.minY, app.windows.firstMatch.frame.height,
              rows.map { "\($0.identifier)@\(Int($0.frame.minY))" }.joined(separator: ","))
        shot(isPad ? "directory-compact-tiyu-ipad" : "directory-compact-tiyu-iphone")

        // iPhone 真实分辨率下首屏只会更多行，维持 ≥6 旧门槛；iPad ≥10
        XCTAssertGreaterThanOrEqual(rows.count, isPad ? 10 : 6,
                                    "首屏可见学科行只有 \(rows.count)，目录仍不够连续紧凑")
        XCTAssertLessThanOrEqual(g.median, 8, "学科行之间间隙中位数 \(g.median)pt，仍有大块留白")
        XCTAssertLessThanOrEqual(g.max, isPad ? 40 : 44, "学科行最大间隙 \(g.max)pt，分组之间仍是分块大空档")
        let win = app.windows.firstMatch.frame
        XCTAssertLessThan((firstSubject.frame.minY - win.minY) / win.height,
                          isPad ? 0.42 : 0.42,
                          "第一学科被顶部区域顶到屏幕下部")
    }

    /// 展开态连续性：教基第一章展开板块、体育第一学科展开小节后，
    /// 子行之间/子行与下一章之间不许出现空格。展开态是本机记忆，
    /// 验完必须收回去，免得污染同机其他用例的首屏行数断言。
    func testExpandedDirectoryIsContinuous() {
        let expand = element("beisong.chapterExpand.ch-edu-1")
        // iPhone 首屏顶部区占大半，第一章可能在屏下，LazyVStack 未渲染时不在无障碍树
        // 板块数据随完整内容异步物化，展开开关可能晚几秒出现；边等边滚
        for _ in 0..<10 where !expand.exists {
            _ = expand.waitForExistence(timeout: 0.25)
            if !expand.exists { app.swipeUp() }
        }
        XCTAssertTrue(expand.waitForExistence(timeout: 15), "教基第一章展开开关没出现")
        scrollToHittable(expand, "教基第一章展开开关")
        expand.tap()
        var beisongExpanded = true
        defer { if beisongExpanded, expand.isHittable { expand.tap() } }
        let sections = visibleRows(prefix: "beisong.section.")
        XCTAssertGreaterThanOrEqual(sections.count, 2, "展开后板块子行没出现（\(sections.count)）")
        shot(isPad ? "directory-expanded-beisong-ipad" : "directory-expanded-beisong-iphone")
        assertGaps(sections, medianMax: 8, maxMax: 12, "教基展开板块")
        // 第一板块紧贴章行：章行底 → 首板块顶只剩行内边距量级
        let chapter = element("beisong.chapter.ch-edu-1")
        if let first = sections.first {
            XCTAssertLessThanOrEqual(first.frame.minY - chapter.frame.maxY, 12,
                                     "首板块与章行之间有空格")
        }
        expand.tap()
        beisongExpanded = false

        let tiyuTab = app.buttons["学科体育"].firstMatch
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 10), "没有「学科体育」入口")
        tiyuTab.tap()
        let subjectExpand = element("tiyu.subjectExpand.运动解剖学")
        for _ in 0..<5 where !subjectExpand.exists {
            app.swipeUp()
            _ = subjectExpand.waitForExistence(timeout: 0.25)
        }
        XCTAssertTrue(subjectExpand.waitForExistence(timeout: 15), "体育第一学科展开开关没出现")
        scrollToHittable(subjectExpand, "体育第一学科展开开关")
        subjectExpand.tap()
        var subjectExpanded = true
        defer { if subjectExpanded, subjectExpand.isHittable { subjectExpand.tap() } }
        let subs = visibleRows(prefix: "tiyu.subchapter.运动解剖学.")
        XCTAssertGreaterThanOrEqual(subs.count, 2, "展开后小节子行没出现（\(subs.count)）")
        shot(isPad ? "directory-expanded-tiyu-ipad" : "directory-expanded-tiyu-iphone")
        assertGaps(subs, medianMax: 8, maxMax: 12, "体育展开小节")
        subjectExpand.tap()
        subjectExpanded = false
    }

    /// 搜索态 + 筛选态连续性：搜索结果行、点筛选 chip 后只剩一个
    /// 部分时的章行，间隙都只剩行内边距量级。
    func testSearchAndFilterDirectoryIsContinuous() {
        // 筛选态：只看心理学
        let chip = app.buttons["beisong.partChip.psy"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 15), "筛选 chip「心理学」没出现")
        chip.tap()
        let psyFirst = element("beisong.chapter.ch-psy-1")
        XCTAssertTrue(psyFirst.waitForExistence(timeout: 10), "筛选后心理学第一章没出现")
        shot(isPad ? "directory-filter-beisong-ipad" : "directory-filter-beisong-iphone")
        assertGaps(visibleRows(prefix: "beisong.chapter."), medianMax: 8, maxMax: 40, "教基筛选态")
        app.buttons["beisong.partChip.全部"].firstMatch.tap()

        // 搜索态
        if isPad {
            let field = app.textFields["beisong.sidebarSearch"]
            XCTAssertTrue(field.waitForExistence(timeout: 10), "侧栏搜索框没出现")
            field.tap()
            field.typeText("教育")
        } else {
            let field = app.searchFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 10), "搜索框没出现")
            field.tap()
            field.typeText("教育")
        }
        let firstHit = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "search.hit."))
            .firstMatch
        XCTAssertTrue(firstHit.waitForExistence(timeout: 15), "搜索结果行没出现")
        shot(isPad ? "directory-search-beisong-ipad" : "directory-search-beisong-iphone")
        // 搜索行按钮上方还有星级/对比徽标行（约 32pt），间隙上限按此放宽，
        // 但不许再叠系统段间距那种几十 pt 的空白。
        assertGaps(visibleRows(prefix: "search.hit."), medianMax: 48, maxMax: 56, "教基搜索态")
    }

    /// 入口区连续性：滚到目录底部，附录/人物总表（教基）与
    /// 思维导图/三维图谱/3D 解剖（体育）入口与分组标题紧贴排布。
    func testDirectoryEntryAreaIsContinuous() {
        let list = element("beisong.chapterList")
        XCTAssertTrue(list.waitForExistence(timeout: 15), "教基目录没出现")
        let figuresEntry = app.buttons["人物总表 · 200 位"].firstMatch
        for _ in 0..<10 where !figuresEntry.isHittable {
            list.swipeUp()
        }
        XCTAssertTrue(figuresEntry.waitForExistence(timeout: 5), "滚到底也没找到人物总表入口")
        shot(isPad ? "directory-appendix-beisong-ipad" : "directory-appendix-beisong-iphone")
        let appendixHeader = app.staticTexts["附录"].firstMatch
        // 标题吸顶时 frame 在列表顶部、与入口的距离不是排布间隙，只验未吸顶时
        if appendixHeader.exists, appendixHeader.frame.minY > list.frame.minY + 8 {
            let gap = figuresEntry.frame.minY - appendixHeader.frame.maxY
            NSLog("DIRECTORY-COMPACT appendix headerGap=%.1f", gap)
            XCTAssertLessThanOrEqual(gap, 12, "附录标题与人物总表入口之间有空格（\(gap)pt）")
        }

        let tiyuTab = app.buttons["学科体育"].firstMatch
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 10), "没有「学科体育」入口")
        tiyuTab.tap()
        let subjectList = element("tiyu.subjectList")
        XCTAssertTrue(subjectList.waitForExistence(timeout: 15), "体育目录没出现")
        let anatomyEntry = app.staticTexts["3D 解剖与训练"].firstMatch
        // 纯文本行 isHittable 恒 false，旧循环必然跑满 12 轮还把
        // 入口甩过屏；改 frame 可见判据（中心落在窗口中段）。
        func entryVisible() -> Bool {
            guard anatomyEntry.exists else { return false }
            let win = app.windows.firstMatch.frame
            let frame = anatomyEntry.frame
            return frame.height > 0
                && frame.midY > win.minY + 60 && frame.midY < win.maxY - 30
        }
        for _ in 0..<10 where !entryVisible() {
            subjectList.swipeUp()
            _ = anatomyEntry.waitForExistence(timeout: 0.25)
        }
        XCTAssertTrue(entryVisible(), "3D 解剖入口滚不到可见位置 frame=\(anatomyEntry.frame)")
        XCTAssertTrue(anatomyEntry.waitForExistence(timeout: 5), "滚到底也没找到 3D 解剖入口")
        shot(isPad ? "directory-entries-tiyu-ipad" : "directory-entries-tiyu-iphone")
        // 三个入口分组标题与各自入口紧贴（标题在屏时才断言）
        for (header, entry) in [("思维导图", "体育思维导图 · 55单元"),
                                ("三维图谱", "人体图谱"),
                                ("3D 解剖", "训练动作")] {
            let h = app.staticTexts[header].firstMatch
            let e = app.staticTexts[entry].firstMatch
            if h.exists, e.exists, h.frame.minY > subjectList.frame.minY + 8,
               e.frame.minY >= h.frame.maxY {
                let gap = e.frame.minY - h.frame.maxY
                NSLog("DIRECTORY-COMPACT tiyuEntry %@ headerGap=%.1f", header, gap)
                XCTAssertLessThanOrEqual(gap, 12, "「\(header)」标题与「\(entry)」入口之间有空格（\(gap)pt）")
            }
        }
    }

    /// 打开内容不遮挡：iPad 点章→点卡进详情，目录栏与内容栏 frame
    /// 全程不重叠；体育同口径。iPhone 推入详情后目录行不再压在
    /// 内容上（详情卡片可达、目录章行不可点）。
    func testOpeningContentDoesNotOverlapDirectory() {
        let firstChapter = element("beisong.chapter.ch-edu-1")
        XCTAssertTrue(firstChapter.waitForExistence(timeout: 15), "教基第一章没出现")
        firstChapter.tap()
        let firstCard = element("beisong.card.bs-ch-edu-1-001")
        XCTAssertTrue(firstCard.waitForExistence(timeout: 15), "打开章节后第一张卡没出现")
        if isPad {
            assertPanesDoNotOverlap(sidebarId: "beisong.sidebar", detailId: "beisong.detail",
                                    "教基打开章节")
            XCTAssertGreaterThanOrEqual(firstCard.frame.minX,
                                        element("beisong.sidebar").frame.maxX - 1,
                                        "章节内容压到了目录栏上")
        }
        shot(isPad ? "directory-open-chapter-ipad" : "directory-open-chapter-iphone")
        firstCard.tap()
        let detailScroll = element("beisong.detailScroll")
        XCTAssertTrue(detailScroll.waitForExistence(timeout: 15), "卡片详情没打开")
        if isPad {
            assertPanesDoNotOverlap(sidebarId: "beisong.sidebar", detailId: "beisong.detail",
                                    "教基打开卡片详情")
            XCTAssertGreaterThanOrEqual(detailScroll.frame.minX,
                                        element("beisong.sidebar").frame.maxX - 1,
                                        "卡片详情压到了目录栏上")
        } else {
            // 等推入转场结束再量（中间态底层行可能仍报可点）。
            let gone = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "isHittable == false"),
                object: firstChapter)
            XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5),
                           .completed, "iPhone 推入详情后目录章行还压在内容上可点")
        }
        shot(isPad ? "directory-open-card-ipad" : "directory-open-card-iphone")

        if isPad {
            // 体育同口径：回目录层级切学科页，打开学科后两栏不重叠
            let tiyuTab = app.buttons["学科体育"].firstMatch
            XCTAssertTrue(tiyuTab.waitForExistence(timeout: 10), "没有「学科体育」入口")
            tiyuTab.tap()
            let firstSubject = element("tiyu.subject.运动解剖学")
            XCTAssertTrue(firstSubject.waitForExistence(timeout: 15), "体育第一学科没出现")
            firstSubject.tap()
            assertPanesDoNotOverlap(sidebarId: "tiyu.sidebar", detailId: "tiyu.detail",
                                    "体育打开学科")
            shot("directory-open-subject-ipad")
        }
    }
}
