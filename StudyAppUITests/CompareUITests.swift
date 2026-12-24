import XCTest

/// 卡片对比 UI 测试（用户 2026-12-10 拍板方案 + 两次改定）：
/// - 人物主场景：杜威 × 赫尔巴特进对比页同框（分栏截图）、同步滚动开关默认开、
///   切网格模式同组截图、模式选择被记住；
/// - 上限 6 张：第 7 张被「最多对比 6 张」拦截；6 张横滑带截图；
/// - 保存对比 → 从目录侧栏「对比」入口恢复（组合 + 模式一致）截图；
/// - iPhone 竖屏：顶部页签 + 左右切换截图。
/// 篮子与已保存对比都走 UserDefaults 跨启动持久化，用例之间靠清空篮子隔离；
/// iPad 用例在 iPhone 上跳过、反之亦然（双端 job 共用本类）。
final class CompareUITests: XCTestCase {
    private var app: XCUIApplication!

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait // 横屏窗口化下侧栏底部入口 tap 不生效（CI 实测），竖屏跑
        app = XCUIApplication()
        app.launchArguments = ["-uitest-disable-update-check", "-display.fontSize", "standard", "-display.textColor", "default",
                               "-autoFreq.enabled", "YES", "-uitest-open-figures"]
        app.launch()
        dismissUpdateAlertIfNeeded()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    // MARK: 工具

    private func dismissUpdateAlertIfNeeded() {
        // 每次启动都带 -uitest-disable-update-check（test04 已补齐），
        // 弹窗不可能出现；即时检查即可，不再每条用例/每次重启白等 2 秒。
        let alert = app.alerts.firstMatch
        if alert.exists, alert.buttons["稍后"].exists {
            alert.buttons["稍后"].tap()
        }
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func drag(dragX: CGFloat, up: Bool) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: dragX, dy: up ? 0.70 : 0.30))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: dragX, dy: up ? 0.40 : 0.60))
        start.press(forDuration: 0.01, thenDragTo: end)
    }

    @discardableResult
    private func scrollUntilExists(_ el: XCUIElement, dragX: CGFloat = 0.5, attempts: Int = 12) -> Bool {
        for _ in 0..<attempts where !el.exists {
            drag(dragX: dragX, up: true)
            _ = el.waitForExistence(timeout: 0.25)
        }
        return el.exists
    }

    private func scrollToTop(dragX: CGFloat = 0.14) {
        for _ in 0..<6 { drag(dragX: dragX, up: false) }
    }

    private func shot(_ name: String) {
        let att = XCTAttachment(screenshot: app.screenshot())
        att.name = name
        att.lifetime = .deleteOnSuccess
        add(att)
    }

    /// 清空对比篮（篮子跨启动保留）：逐个点细栏 chip 的 ×。
    private func clearBasket() {
        let removes = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "compare.chip.remove."))
        var rounds = 0
        while removes.count > 0 && rounds < 10 {
            let first = removes.element(boundBy: 0)
            if first.isHittable {
                first.tap()
            } else {
                // chip 在横滑区外：把细栏往左拖一段再试
                let y = element("compare.basketBar").frame.midY / app.frame.height
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: y))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: y))
                start.press(forDuration: 0.01, thenDragTo: end)
                if !removes.element(boundBy: 0).isHittable && removes.count > 0 {
                    // 仍点不到就直接点第一个（XCTest 会滚动到可见再点，失败即暴露问题）
                    removes.element(boundBy: 0).tap()
                }
            }
            rounds += 1
        }
    }

    private func relaunch() {
        app.terminate()
        app.launch()
        dismissUpdateAlertIfNeeded()
    }

    /// 进人物总表（教基目录附录入口）。iPad 在侧栏（x≈0.14 处滚动），
    /// iPhone 在章节列表底部（全宽滚动）。
    private func openFigures() {
        if element("figures.view").waitForExistence(timeout: 6) { return }
        let entry = app.buttons["人物总表 · 200 位"].firstMatch
        // 滚到可点为止：只 exists 时入口可能只露一条边（诊断截图实锤），tap 点不中
        // 用列表元素 swipeUp（肖像用例同款已验证）：坐标拖拽在横屏窗口下
        // 落点与列表错位，滚半天入口仍只露边/点不中
        let list = app.descendants(matching: .any)["beisong.chapterList"].firstMatch
        var hittable = false
        // 上限 30 轮（肖像用例 25 轮同入口已验证够用）：旧 60 轮
        // ×（swipe + 1 秒等待）失败时单次 openFigures 吃满约 2 分钟，
        // 本类多条用例各调数次、重试再乘 3，是长尾大头。
        for _ in 0..<16 {
            if entry.exists && entry.isHittable { hittable = true; break }
            if list.exists { list.swipeUp() } else { drag(dragX: isPad ? 0.14 : 0.5, up: true) }
            _ = entry.waitForExistence(timeout: 0.3)
        }
        XCTAssertTrue(hittable, isPad ? "侧栏里找不到人物总表入口" : "章节列表里找不到人物总表入口")
        shot("diag-openFigures-beforeTap")
        entry.tap()
        var found = element("figures.view").waitForExistence(timeout: 5)
        if !found && entry.exists && entry.isHittable {
            entry.tap()
            found = element("figures.view").waitForExistence(timeout: 10)
        }
        if !found { shot("diag-openFigures-afterTap") }
        XCTAssertTrue(found, "人物总表搜索框没出现")
    }

    /// 在人物总表里搜一个人并点他的对比小图标加入篮子。
    private func addFigureToBasket(_ name: String) {
        let field = element("figures.searchField")
        XCTAssertTrue(field.waitForExistence(timeout: 10), "人物总表搜索框没出现")
        field.tap()
        field.typeText(name)
        let toggle = element("compare.toggle.figure:\(name)")
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "搜不到 \(name) 的对比按钮")
        toggle.tap()
        XCTAssertTrue(element("compare.basketBar").waitForExistence(timeout: 5), "加入 \(name) 后对比篮细栏没出现")
    }

    private func openCompareFromBasket() {
        let start = element("compare.start")
        if !start.waitForExistence(timeout: 10) { shot("diag-noCompareStart") }
        XCTAssertTrue(start.exists, "对比篮「开始对比」没出现")
        XCTAssertTrue(start.isEnabled, "选够 2 张后「开始对比」应可点")
        start.tap()
        XCTAssertTrue(element("compare.close").waitForExistence(timeout: 10), "对比页没打开")
    }

    // MARK: iPad：杜威 × 赫尔巴特 分栏/网格双模式

    func test01_iPadFiguresCompareColumnsAndGrid() throws {
        try XCTSkipIf(!isPad, "iPad 用例")
        XCUIDevice.shared.orientation = .portrait
        clearBasket()

        openFigures()
        addFigureToBasket("杜威")
        // 篮子跨重启保留：重启后应仍有杜威（细栏在），再加赫尔巴特。
        relaunch()
        XCTAssertTrue(element("compare.basketBar").waitForExistence(timeout: 10), "重启后对比篮应保留杜威")
        XCTAssertFalse(element("compare.start").isEnabled, "只有 1 张时「开始对比」不可点")

        openFigures()
        addFigureToBasket("赫尔巴特")
        openCompareFromBasket()

        // 排列模式被持久化记住：本用例自己切过网格后失败重试、或
        // 前序用例留了网格时，直接断言分栏会确定性红且重试不自愈。
        // 先切回分栏（已是分栏时点它无副作用，同 test02 口径）。
        let modePicker = app.segmentedControls["compare.modePicker"].firstMatch
        if modePicker.waitForExistence(timeout: 5) {
            modePicker.buttons["分栏"].tap()
        }
        // 分栏模式：两栏同框、栏头带名字
        XCTAssertTrue(element("compare.columnReplace.figure:杜威").waitForExistence(timeout: 10), "分栏里没有杜威栏头")
        XCTAssertTrue(element("compare.columnReplace.figure:赫尔巴特").waitForExistence(timeout: 5), "分栏里没有赫尔巴特栏头")
        XCTAssertTrue(app.staticTexts["无此项"].exists || app.staticTexts["主要观点"].exists,
                      "分栏应按分节对位（有分节标题或「无此项」占位）")
        // 同步滚动开关默认开
        let sync = app.switches["compare.syncToggle"].firstMatch
        XCTAssertTrue(sync.waitForExistence(timeout: 5), "分栏模式应有同步滚动开关")
        XCTAssertEqual(sync.value as? String, "1", "同步滚动默认应为开")
        shot("对比-分栏-杜威赫尔巴特")

        // 内容区纵向拖动（同步滚动路径）：拖完栏头仍吸顶可见
        drag(dragX: 0.6, up: true)
        XCTAssertTrue(element("compare.columnReplace.figure:杜威").waitForExistence(timeout: 5), "滚动后栏头应吸顶保留")

        // 切网格模式：同组卡片平铺、每格带卡名
        let picker = app.segmentedControls["compare.modePicker"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "对比页右上角应有分栏/网格切换")
        picker.buttons["网格"].tap()
        XCTAssertTrue(element("compare.gridCell.figure:杜威").waitForExistence(timeout: 10), "网格里没有杜威格")
        XCTAssertTrue(element("compare.gridCell.figure:赫尔巴特").waitForExistence(timeout: 5), "网格里没有赫尔巴特格")
        shot("对比-网格-杜威赫尔巴特")

        element("compare.close").tap()
    }

    // MARK: iPad：6 张上限拦截 + 横滑带

    func test02_iPadSixCardLimitAndStrip() throws {
        try XCTSkipIf(!isPad, "iPad 用例")
        XCUIDevice.shared.orientation = .portrait
        clearBasket()
        scrollToTop()

        let chapter = element("beisong.chapter.ch-edu-1")
        XCTAssertTrue(chapter.waitForExistence(timeout: 10), "教基第 1 章行没出现")
        chapter.tap()
        let firstToggle = element("compare.toggle.beisong:bs-ch-edu-1-001")
        XCTAssertTrue(firstToggle.waitForExistence(timeout: 10), "章节卡片上没有对比按钮")

        for n in 1...6 {
            let t = element("compare.toggle.beisong:bs-ch-edu-1-00\(n)")
            XCTAssertTrue(t.waitForExistence(timeout: 5), "第 \(n) 张卡的对比按钮没出现")
            t.tap()
        }
        XCTAssertTrue(element("compare.basketBar").waitForExistence(timeout: 5), "选 6 张后篮子细栏应在")

        // 第 7 张：被上限拦截并弹提示（先滚进可视区）
        let seventh = element("compare.toggle.beisong:bs-ch-edu-1-007")
        let detail = element("beisong.detailScroll")
        for _ in 0..<10 where !(seventh.exists && seventh.isHittable) {
            if detail.exists { detail.swipeUp() } else { app.swipeUp() }
            _ = seventh.waitForExistence(timeout: 1)
        }
        shot("diag-beforeSeventh")
        seventh.tap()
        let alert = app.alerts["最多对比 6 张"].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "第 7 张应被上限拦截并弹「最多对比 6 张」")
        shot("对比-上限拦截")
        alert.buttons["好"].tap()

        openCompareFromBasket()
        // 模式会被记住（test01 切过网格），先切回分栏再断言横滑带
        let picker = app.segmentedControls["compare.modePicker"].firstMatch
        if picker.waitForExistence(timeout: 5) {
            picker.buttons["分栏"].tap()
        }
        XCTAssertTrue(element("compare.columnReplace.beisong:bs-ch-edu-1-001").waitForExistence(timeout: 10),
                      "横滑带第一栏没出现")
        // 横滑带左滑：第 6 栏应能滑出来
        let sixth = element("compare.columnReplace.beisong:bs-ch-edu-1-006")
        // 不查 isHittable：第 6 栏在横滑带外时 frame 激活点无效，
        // XCTest 会直接记 failure（CI 实测）；固定左滑 6 次再断言存在+截图
        var swipes = 0
        while swipes < 6 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
            start.press(forDuration: 0.01, thenDragTo: end)
            swipes += 1
        }
        XCTAssertTrue(sixth.waitForExistence(timeout: 5), "横滑带里应有第 6 栏")
        shot("对比-六张横滑带")
        element("compare.close").tap()
        clearBasket()
    }

    // MARK: iPad：保存对比 → 「对比」目录恢复（组合 + 模式一致）

    func test03_iPadSaveAndRestoreCompare() throws {
        try XCTSkipIf(!isPad, "iPad 用例")
        XCUIDevice.shared.orientation = .portrait
        clearBasket()

        openFigures()
        addFigureToBasket("杜威")
        relaunch()
        openFigures()
        addFigureToBasket("赫尔巴特")
        openCompareFromBasket()

        // 切到网格再保存：恢复时模式也要还原成网格
        app.segmentedControls["compare.modePicker"].firstMatch.buttons["网格"].tap()
        XCTAssertTrue(element("compare.gridCell.figure:杜威").waitForExistence(timeout: 10))

        element("compare.save").tap()
        let nameField = element("compare.saveNameField")
        XCTAssertTrue(nameField.waitForExistence(timeout: 5), "保存表单没出现")
        XCTAssertEqual(nameField.value as? String, "杜威 × 赫尔巴特", "保存应自动生成卡名拼接的名字")
        element("compare.saveConfirm").tap()
        element("compare.close").tap()

        // 清空篮子后从「对比」目录恢复，证明恢复的是保存的组合而不是篮子残留
        clearBasket()
        XCTAssertFalse(element("compare.basketBar").exists, "清空后细栏应消失")

        scrollToTop()
        let entry = element("compare.savedEntry")
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "目录侧栏顶部应有「对比」入口")
        entry.tap()
        let savedRow = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "杜威 × 赫尔巴特")).firstMatch
        XCTAssertTrue(savedRow.waitForExistence(timeout: 10), "已保存对比列表里应有刚存的一条")
        shot("对比-目录列表")
        savedRow.tap()

        // 恢复打开：网格模式 + 两张卡都在
        XCTAssertTrue(element("compare.gridCell.figure:杜威").waitForExistence(timeout: 15),
                      "恢复后应以网格模式打开杜威")
        XCTAssertTrue(element("compare.gridCell.figure:赫尔巴特").waitForExistence(timeout: 5), "恢复后赫尔巴特应在")
        shot("对比-恢复-网格模式")
        element("compare.close").tap()
        clearBasket()
    }

    // MARK: iPhone 竖屏：顶部页签 + 左右切换

    func test04_iPhonePortraitTabs() throws {
        try XCTSkipIf(isPad, "iPhone 用例")
        XCUIDevice.shared.orientation = .portrait
        // 排列模式被持久化记住：此前切过网格时竖屏无页签、整条红且
        // 重试不自愈。本用例单独以参数域钉回分栏（不放 setUp，
        // 免得参数域覆盖 test01/test03 的网格切换）。
        app.terminate()
        // 注意：重写 launchArguments 必须带回 setUp 的确定性参数。
        // 此前漏了 -uitest-disable-update-check：更新检查联网、弹窗时序
        // 不可控，迟到弹窗会挡住后续点按（且 relaunch 沿用这组参数）。
        app.launchArguments = ["-uitest-disable-update-check",
                               "-display.fontSize", "standard",
                               "-display.textColor", "default",
                               "-autoFreq.enabled", "YES",
                               "-uitest-open-figures",
                               "-compare.layoutMode", "columns"]
        app.launch()
        dismissUpdateAlertIfNeeded()
        clearBasket()

        openFigures()
        addFigureToBasket("杜威")
        relaunch()
        openFigures()
        addFigureToBasket("赫尔巴特")
        openCompareFromBasket()

        let deweyTab = element("compare.tab.figure:杜威")
        let herbartTab = element("compare.tab.figure:赫尔巴特")
        XCTAssertTrue(deweyTab.waitForExistence(timeout: 10), "竖屏对比页应有杜威页签")
        XCTAssertTrue(herbartTab.waitForExistence(timeout: 5), "竖屏对比页应有赫尔巴特页签")
        shot("对比-iPhone竖屏-杜威页")
        herbartTab.tap()
        // 切到赫尔巴特页后，其分节内容应在场（页签切换生效的弱断言，强证据看截图）
        XCTAssertTrue(app.staticTexts["主要观点"].waitForExistence(timeout: 5), "赫尔巴特页应显示其分节内容")
        shot("对比-iPhone竖屏-赫尔巴特页")
        element("compare.close").tap()
        clearBasket()
    }
}
