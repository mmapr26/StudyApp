import XCTest

/// 私人包内置题库 UI 测试：-uitest-bundled-bank-seed 注入等效内置种子
/// （revision 6 / 11,104 道合成自写题，不提交真题库），并模拟本机留有
/// 样例 active-bank 的用户场景。验刷题页头部显示正式题库全量题量与
/// 「已内置本地 · 离线可刷」、同步按钮为可选语义「检查题库更新」、
/// 点检查更新只出 inline 通知且无同步弹窗、不提供切回样例题。
final class QuizBundledBankUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = [
            "-uitest-bundled-bank-seed",
            "-display.fontSize", "standard",
            "-display.textColor", "default",
            "-autoFreq.enabled", "YES",
            "-uitest-clear-compare-basket",
        ]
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

    private func staticText(containing text: String) -> XCUIElement {
        app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func testBundledBankHeaderShowsFullBankOfflineWithoutSyncAlert() {
        let quizTab = app.buttons["刷题"].firstMatch
        XCTAssertTrue(quizTab.waitForExistence(timeout: 15), "没有「刷题」入口")
        quizTab.tap()

        // 头部：正式题库 / 共 11,104 题 / revision 6 / 已内置本地·离线可刷。
        XCTAssertTrue(staticText(containing: "正式题库").waitForExistence(timeout: 10),
                      "刷题页头部没有显示正式题库")
        XCTAssertTrue(staticText(containing: "共 11,104 题").waitForExistence(timeout: 5),
                      "刷题页头部没有显示全量题量 11,104")
        XCTAssertTrue(staticText(containing: "revision 6").waitForExistence(timeout: 5),
                      "刷题页头部没有显示 revision 6")
        XCTAssertTrue(element("quiz.bankOfflineBadge").waitForExistence(timeout: 5),
                      "刷题页头部没有「已内置本地 · 离线可刷」标识")
        XCTAssertTrue(staticText(containing: "已内置本地").waitForExistence(timeout: 5),
                      "离线标识文案不对")

        // 不应再是 8 道样例题口径，也不应提供切回样例题。
        XCTAssertFalse(staticText(containing: "共 8 题").exists,
                       "内置种子下仍显示样例题量")
        XCTAssertFalse(app.buttons["切回自写样例题"].exists,
                       "有内置题库时不应提供切回自写样例题")

        // 同步按钮为可选语义，且进页无同步弹窗。
        let syncButton = app.buttons["quiz.syncPrivate"].firstMatch
        XCTAssertTrue(syncButton.waitForExistence(timeout: 5), "没有检查更新按钮")
        XCTAssertTrue(syncButton.label.contains("检查题库更新"),
                      "同步按钮文案应为「检查题库更新」，实际：\(syncButton.label)")
        XCTAssertFalse(app.alerts.firstMatch.exists, "进刷题页不应弹同步弹窗")
        add(XCTAttachment(screenshot: app.screenshot()))

        // 点检查更新（种子模拟失败）：只出 inline 通知，明确可离线继续，
        // 绝不弹「私有题库同步失败」式弹窗。
        syncButton.tap()
        XCTAssertTrue(element("quiz.syncNotice").waitForExistence(timeout: 5),
                      "检查更新失败后没有 inline 通知")
        XCTAssertTrue(staticText(containing: "当前本地题库可继续离线刷")
                        .waitForExistence(timeout: 5),
                      "inline 通知没有说明当前本地题库可继续离线刷")
        XCTAssertFalse(app.alerts.firstMatch.exists,
                       "检查更新失败不应弹窗")
        add(XCTAttachment(screenshot: app.screenshot()))
    }
}
