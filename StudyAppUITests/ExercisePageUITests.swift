// ExercisePageUITests.swift
//
// 「训练动作」独立页验收（2026-12-13）：学科体育目录进训练动作页 →
// 页面上报 exercisePageReady（原生状态条 exercise.status）→ 切结构
// 分类（下肢）→ 点一个有 3D 动画的动作 → 详情同屏播放器出现
// （exercisePlaying 上报 + 播放器「暂停」按钮 + 主要肌群中文名），
// 全程不离开训练动作页。页面内元素走 WebView 无障碍树，等待口径与
// 解剖页用例一致（AX 快照慢，等待给足；状态确认走原生状态条）。

import XCTest
import UIKit

final class ExercisePageUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["-uitest-finger-draw", "-display.fontSize", "system", "-display.textColor", "default"]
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

    /// 滚学科体育侧栏找到入口行并点开（入口在 21 学科与思维导图分组之下）。
    private func openExercisePage() {
        let tiyuTab = app.buttons["学科体育"]
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 15), "没有「学科体育」入口")
        tiyuTab.firstMatch.tap()

        let row = app.staticTexts["训练动作"]
        var swipes = 0
        while !row.exists && swipes < 10 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.35))
            start.press(forDuration: 0.1, thenDragTo: end)
            swipes += 1
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "学科体育目录里没有「训练动作」入口")
        row.tap()

        let navBarTitle = app.navigationBars["训练动作"].firstMatch
        let navBarStaticTitle = app.navigationBars.staticTexts["训练动作"].firstMatch
        let pageOpened = navBarTitle.waitForExistence(timeout: 30) || navBarStaticTitle.exists
        XCTAssertTrue(pageOpened, "「训练动作」页面没打开：点入口后 30 秒内导航标题没出现")
    }

    /// 轮询原生状态条标签直到包含目标串（每轮重取元素，读不到不中断）。
    private func waitForStatus(containing needle: String, timeout: TimeInterval) -> String {
        let deadline = Date().addingTimeInterval(timeout)
        var lastLabel = ""
        while Date() < deadline {
            let fresh = app.descendants(matching: .any)["exercise.status"].firstMatch
            if fresh.exists {
                let label = fresh.label
                if !label.isEmpty { lastLabel = label }
                if lastLabel.contains(needle) { break }
            }
            Thread.sleep(forTimeInterval: 2)
        }
        return lastLabel
    }

    func testExercisePageCategorySwitchAndInlinePlayer() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("训练动作页 UI 测试只在 iPad 模拟器跑（iPhone 入口同代码路径）")
        }
        openExercisePage()

        let status = app.descendants(matching: .any)["exercise.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 60), "训练动作页状态标记 exercise.status 没出现")
        let readyLabel = waitForStatus(containing: "exercisePageReady", timeout: 120)
        XCTAssertTrue(readyLabel.contains("exercisePageReady"),
                      "训练动作页 120 秒内未上报 exercisePageReady（最后状态：\(readyLabel)）")

        let webView = app.webViews.firstMatch
        XCTAssertTrue(webView.waitForExistence(timeout: 60), "训练动作页 WebView 不存在")

        // 分类 chips 在页面内：上肢/胸部/背部/核心/下肢/全身/拉伸与活动度。
        // chip 标签含条数（如「下肢 178」），按包含匹配；切分类前列表是
        // 上肢动作，含「下肢」的按钮只有分类 chip 本身。
        let lowerChip = webView.buttons.containing(
            NSPredicate(format: "label CONTAINS '下肢' AND label CONTAINS '178'")).firstMatch
        XCTAssertTrue(lowerChip.waitForExistence(timeout: 90), "页面内没有「下肢」分类 chip")
        let shot0 = XCTAttachment(screenshot: app.screenshot())
        shot0.name = "exercise-page-upper"
        shot0.lifetime = .keepAlways
        add(shot0)
        lowerChip.tap()

        // 切到下肢后点第一个有 3D 动画的动作（列表按钮无障碍标签含「有3D动画」）。
        let animItem = webView.buttons.containing(
            NSPredicate(format: "label CONTAINS '有3D动画'")).firstMatch
        XCTAssertTrue(animItem.waitForExistence(timeout: 90), "下肢列表里没有带 3D 动画的动作")
        animItem.tap()

        // 点选上报 exercisePlaying（原生状态条确认，不依赖页面 AX 快照速度）。
        let playingLabel = waitForStatus(containing: "exercisePlaying", timeout: 60)
        XCTAssertTrue(playingLabel.contains("exercisePlaying"),
                      "点动作后未上报 exercisePlaying（最后状态：\(playingLabel)）")

        // 详情同屏：主要肌群中文名 + 播放器控件（自动播放中，按钮为「暂停」）。
        let muscleMarker = webView.descendants(matching: .any)
            .containing(NSPredicate(format: "label CONTAINS '主要肌群'")).firstMatch
        XCTAssertTrue(muscleMarker.waitForExistence(timeout: 90), "动作详情里没有「主要肌群」")
        let pauseBtn = webView.buttons["暂停"].firstMatch
        XCTAssertTrue(pauseBtn.waitForExistence(timeout: 90), "同屏播放器没出现（没有「暂停」按钮）")
        XCTAssertTrue(app.navigationBars["训练动作"].firstMatch.exists,
                      "播放动画后离开了训练动作页（不应跳页）")
        XCTAssertEqual(app.state, .runningForeground, "打开训练动作页后 App 不在前台（疑似崩溃）")
        let shot1 = XCTAttachment(screenshot: app.screenshot())
        shot1.name = "exercise-page-lower-player"
        shot1.lifetime = .keepAlways
        add(shot1)
    }

    /// 失败态可达：测试参数让入口指向不存在的页面并缩短超时，
    /// 页面必须进失败态并给出「重试」，不允许无限停在加载中。
    func testExerciseFailureStateIsReachable() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("训练动作页 UI 测试只在 iPad 模拟器跑")
        }
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uitest-exercise-broken", "-uitest-exercise-failfast"]
        app.launch()
        dismissUpdateAlertIfNeeded()

        openExercisePage()
        let retry = app.descendants(matching: .any)["exercise.retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 60), "训练动作页没进失败态（没有「重试」按钮），可能无限加载中")
        XCTAssertTrue(app.staticTexts["训练动作加载失败"].exists, "失败态没有中文说明")
        add(XCTAttachment(screenshot: app.screenshot()))
    }
}
