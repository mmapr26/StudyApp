import XCTest

/// 真题 / 考频标识点击跳转 UI 测试（第 5 项）。
///
/// 种子（合成自写题，见 QuizJumpSeed / AutoFreqStore.seedMappings）：
/// - -uitest-quizjump-seed：教基第 1 章首卡映射 q1/q2/q3 主考点
///   + q4 关联考点 + q5 uncertain（不挂跳转），q1/q2 另对第 2 卡为
///   关联考点（一题多处标记），题目全在本机缓存；
/// - -uitest-quizjump-download-seed：q3 未缓存，首次下载模拟失败、
///   重试成功，验加载态 / 失败重试。
/// 覆盖：缓存直达准确定位、左右滑动与上一题/下一题、uncertain 不出现、
/// 未缓存加载/失败/重试、关 sheet 回原章节位置、一题多处标记
/// （高频 + 关联双徽标、关联题组、题目详情主/次考点反向跳回卡片）。
/// iPad 与 iPhone 都跑。
final class QuizJumpUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        // iPad 横屏侧栏才并排显示章列表（与 AutoFreqUITests 同款）；
        // iPhone 横屏窗口下章行 isHittable 恒假（v2.13.4 CI 实测），手机走竖屏全宽列表。
        XCUIDevice.shared.orientation =
            UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
        app = XCUIApplication()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    private func launch(seed: String) {
        app.launchArguments = ["-uitest-disable-update-check", seed, "-display.fontSize", "standard", "-display.textColor", "default",
                               "-uitest-clear-compare-basket"]
        app.launch()
        // 启动参数已禁用更新检查，弹窗不可能出现；即时检查即可，不白等 2 秒。
        let alert = app.alerts.firstMatch
        if alert.exists, alert.buttons["稍后"].exists {
            alert.buttons["稍后"].tap()
        }
    }

    private func shot() {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .deleteOnSuccess
        add(attachment)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func staticText(containing text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// 小步拖拽滚到元素可点：app.swipeUp() 全屏一滑会把选项滚过头
    /// （iPhone CI 实测 6 滑后选项仍不可点），且滚错容器（iPad 侧栏）。
    /// 按元素位置决定方向、每次只拖约 1/5 屏，dragX 指定拖拽横坐标
    /// （iPad 侧栏约 0.14、详情区约 0.65、全宽页 0.5）。
    private func scrollUntilHittable(_ element: XCUIElement,
                                     dragX: CGFloat = 0.5) -> Bool {
        // iPhone 是全宽列表，侧栏/详情区的 dragX 在手机上落点不对，统一中线拖
        let dragX = UIDevice.current.userInterfaceIdiom == .pad ? dragX : 0.5
        for _ in 0..<12 {
            if element.exists && element.isHittable { return true }
            let window = app.windows.firstMatch.frame
            // 元素在屏下方/未渲染 → 内容上滚；已滚过头（在屏上方）→ 下滚。
            let scrollUp = !element.exists || element.frame.height == 0
                || element.frame.midY >= window.midY
            let start = app.coordinate(withNormalizedOffset:
                CGVector(dx: dragX, dy: scrollUp ? 0.70 : 0.30))
            let end = app.coordinate(withNormalizedOffset:
                CGVector(dx: dragX, dy: scrollUp ? 0.40 : 0.60))
            start.press(forDuration: 0.01, thenDragTo: end,
                        withVelocity: XCUIGestureVelocity(rawValue: 600),
                        thenHoldForDuration: 0.01)
            _ = element.waitForExistence(timeout: 0.25)
        }
        if !(element.exists && element.isHittable) {
            let att = XCTAttachment(screenshot: app.screenshot())
            att.name = "diag-quizjump-notHittable"
            att.lifetime = .deleteOnSuccess
            add(att)
        }
        return element.exists && element.isHittable
    }

    /// 向下滚回上方元素：元素在折叠线上方未渲染时 scrollUntilHittable
    /// 会误判方向一直上滚，关 sheet 回列表找首卡徽标用这个。
    private func scrollBackUntilHittable(_ element: XCUIElement,
                                         dragX: CGFloat = 0.5) -> Bool {
        let dragX = UIDevice.current.userInterfaceIdiom == .pad ? dragX : 0.5
        for _ in 0..<8 {
            if element.exists && element.isHittable { return true }
            let start = app.coordinate(withNormalizedOffset:
                CGVector(dx: dragX, dy: 0.30))
            let end = app.coordinate(withNormalizedOffset:
                CGVector(dx: dragX, dy: 0.60))
            start.press(forDuration: 0.01, thenDragTo: end,
                        withVelocity: XCUIGestureVelocity(rawValue: 600),
                        thenHoldForDuration: 0.01)
            _ = element.waitForExistence(timeout: 0.25)
        }
        return element.exists && element.isHittable
    }

    /// 进教基第 1 章卡片列表，返回首卡的高频徽标（跳转入口）。
    private func openChapter1KnowledgeBadge() -> XCUIElement {
        // 稳定 identifier：List(selection:) 行元素类型会在 Button / Other 间漂移。
        let chapter1 = element("beisong.chapter.ch-edu-1")
        if !chapter1.waitForExistence(timeout: 15) {
            let att = XCTAttachment(screenshot: app.screenshot())
            att.name = "diag-quizjump-noChapterList"
            att.lifetime = .deleteOnSuccess
            add(att)
        }
        XCTAssertTrue(chapter1.exists, "教基章列表没出现")
        XCTAssertTrue(scrollUntilHittable(chapter1, dragX: 0.14), "第 1 章行不可点")
        // 不能点行中心：跳转种子下第 1 章行内有「高频章」徽标，
        // 行中心正落在徽标上，点中徽标会打开跳转 sheet 而不是进
        // 章详情，首卡徽标自然找不到（CI 四轮实测；AutoFreq 种子下
        // 第 1 章无章徽标，点中心能进、首卡徽标能找到，可对照）。
        // 点行左侧标题区进章。
        chapter1.coordinate(withNormalizedOffset: CGVector(dx: UIDevice.current.userInterfaceIdiom == .pad ? 0.08 : 0.3, dy: 0.5)).tap()

        let badge = element("autofreq.knowledge.bs-ch-edu-1-001")
        // 先滚详情再断言：首卡可能在 overview/导图大纲行下方未渲染，
        // 只 waitForExistence 永远等不到（CI 三轮实测）。
        // 启动屏补齐后真实分辨率：方向感知小步拖动（过冲能拖回）。
        // 旧 iPhone 分支找的 beisong.detailScroll 在章卡 List 页不存在，
        // 恒退化整屏 swipeUp 且无反向，甩过屏顶就永不回头。
        if UIDevice.current.userInterfaceIdiom != .pad {
            _ = scrollUntilHittable(badge)
            if !(badge.exists && badge.isHittable) {
                let att = XCTAttachment(screenshot: app.screenshot())
                att.name = "diag-quizjump-noBadgePhone"
                att.lifetime = .deleteOnSuccess
                add(att)
            }
            XCTAssertTrue(badge.exists && badge.isHittable, "首卡没有自动高频徽标")
        } else {
            XCTAssertTrue(scrollUntilHittable(badge, dragX: 0.65), "首卡没有自动高频徽标")
        }
        return badge
    }

    func testKnowledgeBadgeJumpCachedSwipeAndReturn() {
        launch(seed: "-uitest-quizjump-seed")
        let badge = openChapter1KnowledgeBadge()
        badge.tap()

        // 缓存直达：准确定位到首道主考点题，共 4 题（主 3 + 关联 1，
        // uncertain 的 q5 不挂跳转）。
        XCTAssertTrue(staticText(containing: "第 1 / 4 题").waitForExistence(timeout: 10),
                      "跳转后没有定位到第 1 题")
        XCTAssertTrue(staticText(containing: "跳转种子题一").waitForExistence(timeout: 5),
                      "跳转后题干不是首道映射题")
        XCTAssertFalse(element("quizjump.stem.uitest-jump-q5").exists,
                       "uncertain 映射题不应出现在跳转题组")

        // 在跳转页作答：选 A 确认，判对并出解析。
        let optionA = app.buttons["quizjump.option.uitest-jump-q1.A"].firstMatch
        XCTAssertTrue(scrollUntilHittable(optionA), "跳转页没有 A 选项")
        optionA.tap()
        let confirm = app.buttons["quizjump.confirm.uitest-jump-q1"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "跳转页没有确认答案按钮")
        XCTAssertTrue(scrollUntilHittable(confirm), "确认答案按钮不可点")
        confirm.tap()
        XCTAssertTrue(element("quizjump.result.uitest-jump-q1").waitForExistence(timeout: 5),
                      "确认后没有判题结果")
        XCTAssertTrue(staticText(containing: "回答正确").waitForExistence(timeout: 5),
                      "选对后没有显示回答正确")

        // 下一题 → 第 2 题；左滑 → 第 3 题；下一题 → 第 4 题（关联考点）。
        app.buttons["quizjump.next"].firstMatch.tap()
        XCTAssertTrue(staticText(containing: "第 2 / 4 题").waitForExistence(timeout: 5),
                      "下一题没有到第 2 题")
        element("quizjump.pager").swipeLeft()
        XCTAssertTrue(staticText(containing: "第 3 / 4 题").waitForExistence(timeout: 5),
                      "左滑没有到第 3 题")
        app.buttons["quizjump.next"].firstMatch.tap()
        XCTAssertTrue(staticText(containing: "第 4 / 4 题").waitForExistence(timeout: 5),
                      "下一题没有到第 4 题")
        XCTAssertTrue(staticText(containing: "关联考点").waitForExistence(timeout: 5),
                      "第 4 题应标关联考点")
        XCTAssertFalse(app.buttons["quizjump.next"].firstMatch.isEnabled,
                       "最后一题下一题应不可用")

        // 关 sheet 回原位置：仍在第 1 章卡片列表，首卡与徽标都在。
        app.buttons["quizjump.close"].firstMatch.tap()
        XCTAssertTrue(badge.waitForExistence(timeout: 10),
                      "关闭跳转页后没有回到原章节卡片位置")
        XCTAssertTrue(staticText(containing: "教育的本质与属性").waitForExistence(timeout: 5),
                      "关闭跳转页后原卡片不在屏上")
        XCTAssertFalse(staticText(containing: "第 4 / 4 题").exists,
                       "关闭后跳转页应已消失")
        shot()
    }

    func testChapterBadgeJumpAndReturn() {
        launch(seed: "-uitest-quizjump-seed")

        let chapterBadge = element("autofreq.chapter.ch-edu-1")
        XCTAssertTrue(chapterBadge.waitForExistence(timeout: 15), "第 1 章没有高频章徽标")
        XCTAssertTrue(scrollUntilHittable(chapterBadge, dragX: 0.14), "高频章徽标不可点")
        chapterBadge.tap()

        // 章节徽标定位到该章映射题组首题，不是跳章节开头。
        // 两段等待：先等跳转 sheet 本体打开（15 秒），再等题组定位
        //（10 秒）。种子题全在本机缓存，sheet 展开+定位不应超过
        // 这个量级；旧 30+20 秒在真失败时整条吃满近 1 分钟再重试。
        XCTAssertTrue(app.buttons["quizjump.close"].firstMatch.waitForExistence(timeout: 15),
                      "章节徽标跳转 sheet 没有打开")
        XCTAssertTrue(staticText(containing: "第 1 / 4 题").waitForExistence(timeout: 10),
                      "章节徽标跳转后没有定位到映射题")
        XCTAssertTrue(staticText(containing: "跳转种子题一").waitForExistence(timeout: 5),
                      "章节徽标跳转题干不对")

        app.buttons["quizjump.close"].firstMatch.tap()
        XCTAssertTrue(chapterBadge.waitForExistence(timeout: 10),
                      "关闭跳转页后没有回到原目录位置")
    }

    /// 一题多处标记（第 7 项）：第 1 卡高频 + 关联双徽标、第 2 卡只有
    /// 关联徽标；点关联徽标只跳关联题组；题目详情列主/次考点，
    /// 点次考点与主考点都能跳回对应卡片，关掉回题目与原列表。
    func testMultiPlaceMarkingAndReverseJumpToCards() {
        launch(seed: "-uitest-quizjump-seed")
        _ = openChapter1KnowledgeBadge()

        // 第 1 卡：橙色「高频 3」+ 蓝色「关联 1」双徽标；
        // 第 2 卡：只有「关联 2」，没有高频徽标（关联不计考频）。
        let primaryBadge = element("autofreq.knowledge.bs-ch-edu-1-001")
        let secondaryBadge1 = element("autofreq.knowledge.bs-ch-edu-1-001.secondary")
        let secondaryBadge2 = element("autofreq.knowledge.bs-ch-edu-1-002.secondary")
        XCTAssertTrue(secondaryBadge1.waitForExistence(timeout: 5),
                      "第 1 卡应有关联徽标")
        // 徽标文字并入按钮 accessibilityLabel（关联考点，题库映射 N 题次），
        // 不是独立 staticText，读徽标元素 label 断言题次。
        XCTAssertTrue(secondaryBadge1.label.contains("映射 1 题次"),
                      "第 1 卡关联徽标应显示关联 1")
        // iPhone 横屏高度小，第 2 卡在折叠线下未渲染时不在无障碍树里，
        // 先滚到可点再断言（CI 第六轮实测；滚一小步首卡仍在附近，
        // 关 sheet 后再滚回找首卡徽标）。
        XCTAssertTrue(scrollUntilHittable(secondaryBadge2, dragX: 0.65),
                      "第 2 卡应有关联徽标")
        XCTAssertTrue(secondaryBadge2.label.contains("映射 2 题次"),
                      "第 2 卡关联徽标应显示关联 2")
        XCTAssertFalse(element("autofreq.knowledge.bs-ch-edu-1-002").exists,
                       "第 2 卡只有次考点映射，不应有高频徽标")

        // 点第 2 卡关联徽标：只跳关联题组（q1/q2 共 2 题），
        // 首题标关联考点，题干是 q1。
        secondaryBadge2.tap()
        XCTAssertTrue(staticText(containing: "第 1 / 2 题").waitForExistence(timeout: 10),
                      "关联徽标应只跳关联题组（2 题）")
        XCTAssertTrue(staticText(containing: "跳转种子题一").waitForExistence(timeout: 5),
                      "关联题组首题应是 q1")
        XCTAssertTrue(staticText(containing: "关联考点").waitForExistence(timeout: 5),
                      "关联题组首题应标关联考点")

        // 题目详情反向考点：主考点第 1 卡 + 次考点第 2 卡都在。
        let primaryRef = app.buttons["quizjump.knowledge.primary.bs-ch-edu-1-001"].firstMatch
        let secondaryRef = app.buttons["quizjump.knowledge.secondary.bs-ch-edu-1-002"].firstMatch
        XCTAssertTrue(scrollUntilHittable(secondaryRef), "题目详情没有次考点行")
        XCTAssertTrue(primaryRef.waitForExistence(timeout: 5), "题目详情没有主考点行")
        XCTAssertTrue(staticText(containing: "主考点与关联考点").waitForExistence(timeout: 5),
                      "题目详情应有主/次考点区")

        // 点次考点跳回第 2 卡，关掉回题目。
        secondaryRef.tap()
        XCTAssertTrue(staticText(containing: "教育的基本要素").waitForExistence(timeout: 10),
                      "点次考点没有跳回第 2 卡")
        let closeCard = app.buttons["knowledgejump.close"].firstMatch
        XCTAssertTrue(closeCard.waitForExistence(timeout: 15), "卡片 sheet 没有关闭按钮")
        closeCard.tap()
        XCTAssertTrue(staticText(containing: "第 1 / 2 题").waitForExistence(timeout: 10),
                      "关卡片后没有回到题目")

        // 点主考点跳回第 1 卡，关掉回题目，再关题目回原列表。
        XCTAssertTrue(scrollUntilHittable(primaryRef), "主考点行不可点")
        primaryRef.tap()
        XCTAssertTrue(staticText(containing: "教育的本质与属性").waitForExistence(timeout: 10),
                      "点主考点没有跳回第 1 卡")
        XCTAssertTrue(closeCard.waitForExistence(timeout: 5), "卡片 sheet 没有关闭按钮")
        closeCard.tap()
        XCTAssertTrue(staticText(containing: "第 1 / 2 题").waitForExistence(timeout: 10),
                      "关卡片后没有回到题目")
        app.buttons["quizjump.close"].firstMatch.tap()
        XCTAssertTrue(scrollBackUntilHittable(primaryBadge, dragX: 0.65),
                      "关闭跳转页后没有回到原章节卡片位置")
        shot()
    }

    /// 刷题页题目详情（解析区）同样反向列主/次考点并可跳回卡片。
    func testQuizExplanationReverseKnowledgeRefs() {
        // 与 QuizUITests 同款竖屏：iPhone 横屏高度小，选项在折叠线下
        // 存在但不可点，拖拽 helper 来回滚也带不进可点区（CI 第五轮实测）。
        XCUIDevice.shared.orientation = .portrait
        launch(seed: "-uitest-quizjump-seed")

        let quizTab = app.buttons["刷题"].firstMatch
        XCTAssertTrue(quizTab.waitForExistence(timeout: 15), "没有「刷题」入口")
        quizTab.tap()

        let category = app.buttons["quiz.category.ch-edu-1"].firstMatch
        // 与 QuizUITests 同款找分类：iPhone 上头部卡片较长，第一章可能
        // 在首屏下方未渲染，app.swipeUp 找（小步 press-drag 实测不稳）。
        for _ in 0..<5 where !category.exists {
            app.swipeUp()
            _ = category.waitForExistence(timeout: 0.5)
        }
        XCTAssertTrue(category.waitForExistence(timeout: 10), "刷题页没有教基第一章分类")
        XCTAssertTrue(scrollUntilHittable(category), "教基第一章分类不可点")
        // 同章行：分类行内有「高频章」徽标，点行中心会点中徽标打开
        // 跳转 sheet（题干在、quiz.option.A 不在）；竖屏点左侧标题区
        // 没进答题页（CI 第六轮实测），点右侧统计区进答题页。
        category.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()

        XCTAssertTrue(staticText(containing: "跳转种子题一").waitForExistence(timeout: 10),
                      "刷题页首题应是种子题一")
        let optionA = app.buttons["quiz.option.A"].firstMatch
        // 与 QuizUITests 竖屏同款：等选项出现后直接点。不能用
        // scrollUntilHittable——A 选项本就在首屏，helper 首查不可点
        // （转场未稳）就上滚，把选项滚出屏后 frame 为零、误判方向
        // 连滚 10 次仍不可点（CI 第七轮实测：选项全程 exists）。
        XCTAssertTrue(optionA.waitForExistence(timeout: 5), "刷题页没有 A 选项")
        optionA.tap()
        let confirm = app.buttons["quiz.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "刷题页没有确认按钮")
        confirm.tap()
        XCTAssertTrue(element("quiz.result").waitForExistence(timeout: 5),
                      "确认后没有判题结果")

        let secondaryRef = app.buttons["quiz.knowledge.secondary.bs-ch-edu-1-002"].firstMatch
        // 真实分辨率下先方向感知小步拖到可点（旧「拖不动」结论是
        // 320 兼容模式窗口化几何下的）；拖不到再退回 XCTest tap
        // 自带 scroll-to-visible，下方「跳回第 2 卡」断言兜底语义。
        XCTAssertTrue(secondaryRef.waitForExistence(timeout: 5),
                      "刷题解析区没有次考点行")
        _ = scrollUntilHittable(secondaryRef)
        XCTAssertTrue(app.buttons["quiz.knowledge.primary.bs-ch-edu-1-001"].firstMatch.waitForExistence(timeout: 5),
                      "刷题解析区没有主考点行")
        secondaryRef.tap()
        XCTAssertTrue(staticText(containing: "教育的基本要素").waitForExistence(timeout: 10),
                      "点次考点没有跳回第 2 卡")
        let closeCard = app.buttons["knowledgejump.close"].firstMatch
        XCTAssertTrue(closeCard.waitForExistence(timeout: 15), "卡片 sheet 没有关闭按钮")
        closeCard.tap()
        XCTAssertTrue(element("quiz.result").waitForExistence(timeout: 10),
                      "关卡片后没有回到刷题题目")
        shot()
    }

    func testUncachedDownloadFailureRetry() {
        launch(seed: "-uitest-quizjump-download-seed")
        let badge = openChapter1KnowledgeBadge()
        // loading 只有约 2.5 秒窗口：点徽标前先注册出现期望，
        // 免得 sheet 动画吃掉窗口、等时已切到 error 态。
        let loadingShown = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true"),
            object: element("quizjump.loading"))
        badge.tap()
        XCTAssertEqual(XCTWaiter().wait(for: [loadingShown], timeout: 5),
                       .completed, "未缓存题没有显示加载态")
        XCTAssertTrue(element("quizjump.error").waitForExistence(timeout: 10),
                      "下载失败没有显式报错")
        let retry = app.buttons["quizjump.retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 5), "下载失败没有重试按钮")
        retry.tap()

        // 重试成功：定位到题组首题，翻到下载下来的第 3 题。
        XCTAssertTrue(staticText(containing: "第 1 / 3 题").waitForExistence(timeout: 10),
                      "重试成功后没有定位到第 1 题")
        app.buttons["quizjump.next"].firstMatch.tap()
        XCTAssertTrue(staticText(containing: "第 2 / 3 题").waitForExistence(timeout: 5),
                      "下一题没有到第 2 题")
        app.buttons["quizjump.next"].firstMatch.tap()
        XCTAssertTrue(staticText(containing: "第 3 / 3 题").waitForExistence(timeout: 5),
                      "下一题没有到下载的第 3 题")
        XCTAssertTrue(staticText(containing: "分片下载").waitForExistence(timeout: 5),
                      "第 3 题不是下载下来的题目")

        app.buttons["quizjump.close"].firstMatch.tap()
        XCTAssertTrue(badge.waitForExistence(timeout: 10),
                      "关闭跳转页后没有回到原章节卡片位置")
        shot()
    }
}
