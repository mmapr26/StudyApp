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
        app.launchArguments = ["-uitest-finger-draw", "-display.fontSize", "system", "-display.textColor", "default",
                               "-autoFreq.enabled", "YES"]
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

    /// 纯文本可见判据（frame 中心落在窗口中段），见 StudyAppUITests。
    private func isVisibleOnScreen(_ element: XCUIElement) -> Bool {
        guard element.exists else { return false }
        let win = app.windows.firstMatch.frame
        let frame = element.frame
        return frame.height > 0
            && frame.midY > win.minY + 60 && frame.midY < win.maxY - 30
            && frame.midX > win.minX && frame.midX < win.maxX
    }

    /// 滚学科体育侧栏找到入口行并点开（入口在 21 学科与思维导图分组之下）。
    private func openExercisePage() {
        let tiyuTab = app.buttons["学科体育"]
        XCTAssertTrue(tiyuTab.waitForExistence(timeout: 15), "没有「学科体育」入口")
        tiyuTab.firstMatch.tap()

        // 入口是纯文本行：isHittable 恒 false，用 frame 可见判据，
        // 过冲甩到屏顶上方时反向拖回（同 StudyAppUITests 口径）。
        let row = app.staticTexts["训练动作"]
        var swipes = 0
        while !isVisibleOnScreen(row) && swipes < 12 {
            let overshot = row.exists
                && row.frame.maxY < app.windows.firstMatch.frame.minY + 60
            let start = app.coordinate(withNormalizedOffset:
                CGVector(dx: 0.16, dy: overshot ? 0.40 : 0.72))
            let end = app.coordinate(withNormalizedOffset:
                CGVector(dx: 0.16, dy: overshot ? 0.62 : 0.48))
            start.press(forDuration: 0.1, thenDragTo: end)
            swipes += 1
            _ = row.waitForExistence(timeout: 0.5)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "学科体育目录里没有「训练动作」入口")
        XCTAssertTrue(isVisibleOnScreen(row), "「训练动作」入口滚不到可见位置 frame=\(row.frame)")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let navBarTitle = app.navigationBars["训练动作"].firstMatch
        let navBarStaticTitle = app.navigationBars.staticTexts["训练动作"].firstMatch
        let pageOpened = navBarTitle.waitForExistence(timeout: 15) || navBarStaticTitle.exists
        XCTAssertTrue(pageOpened, "「训练动作」页面没打开：点入口后 15 秒内导航标题没出现")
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
                if lastLabel.contains(needle)
                    || lastLabel.hasPrefix("failed") { break }
            }
            Thread.sleep(forTimeInterval: 1)
        }
        return lastLabel
    }

    func testExercisePageCategorySwitchAndInlinePlayer() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("训练动作页 UI 测试只在 iPad 模拟器跑（iPhone 入口同代码路径）")
        }
        openExercisePage()

        let status = app.descendants(matching: .any)["exercise.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30), "训练动作页状态标记 exercise.status 没出现")
        // App 内看门狗 20 秒未就绪即报 failed，waitForStatus 见
        // failed 早退；上限 45 秒不再给 120 秒吃满。
        let readyLabel = waitForStatus(containing: "exercisePageReady", timeout: 45)
        XCTAssertTrue(readyLabel.contains("exercisePageReady"),
                      "训练动作页 45 秒内未上报 exercisePageReady（最后状态：\(readyLabel)）")

        let webView = app.webViews.firstMatch
        XCTAssertTrue(webView.waitForExistence(timeout: 30), "训练动作页 WebView 不存在")

        // 分类 chips 在页面内：上肢/胸部/背部/核心/下肢/全身/拉伸与活动度。
        // chip 带显式 aria-label（如「下肢分类，共178条」）。两轮 CI 实测
        // WebView AX 里查不到 chip（嵌套 span 标签合成不可靠、页面节点多），
        // 故 AX 优先、查不到走坐标点按兜底，切换结果一律以页面上报的
        // exerciseCategory 状态为准（原生状态条确认，不靠 AX 快照）。
        let shot0 = XCTAttachment(screenshot: app.screenshot())
        shot0.name = "exercise-page-upper"
        shot0.lifetime = .deleteOnSuccess
        add(shot0)
        print("EXERCISE-AX buttons=\(webView.buttons.count) staticTexts=\(webView.staticTexts.count) frame=\(webView.frame)")
        // 第三轮 CI 诊断：WebView AX 几乎为空（buttons=1），坐标点按是正路；
        // 但 iOS 字体度量比桌面 Chromium 宽约两成，固定偏移点中了「核心」。
        // 故沿 chip 行横向扫描点按，以 exerciseCategory 状态确认点中下肢。
        let f = webView.frame
        var categoryLabel = ""
        for dx in [511.0, 555, 600, 645, 690, 470] {
            let beforeTap = categoryLabel
            let point = CGPoint(x: f.minX + dx, y: f.minY + 72)
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: point.x, dy: point.y)).tap()
            // 等分类状态变化（上限 2 秒）：点中任一 chip 状态都会变，
            // 变了就早退判读，不再每点固定 sleep 2 秒；点空才吃满。
            let tapDeadline = Date().addingTimeInterval(2)
            while Date() < tapDeadline {
                let fresh = app.descendants(matching: .any)["exercise.status"].firstMatch
                if fresh.exists { categoryLabel = fresh.label }
                if categoryLabel.contains("exerciseCategory lower")
                    || (categoryLabel.contains("exerciseCategory")
                        && categoryLabel != beforeTap) { break }
                Thread.sleep(forTimeInterval: 0.25)
            }
            print("EXERCISE-TAP chip dx=\(dx) status=\(categoryLabel)")
            if categoryLabel.contains("exerciseCategory lower") { break }
        }
        XCTAssertTrue(categoryLabel.contains("exerciseCategory lower"),
                      "扫描点按未切到下肢分类（最后状态：\(categoryLabel)）")

        // 点第一个有 3D 动画的动作（有动画的排列表前面；AX 标签含「有3D动画」，
        // 查不到同样坐标兜底点列表第一项）。
        let animItem = webView.buttons.containing(
            NSPredicate(format: "label CONTAINS '有3D动画'")).firstMatch
        if animItem.waitForExistence(timeout: 8) {
            animItem.tap()
            print("EXERCISE-TAP item via AX")
        } else {
            for dy in [206.0, 245] {
                let point = CGPoint(x: f.minX + 150, y: f.minY + dy)
                app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: point.x, dy: point.y)).tap()
                print("EXERCISE-TAP item via coordinate \(point)")
                let tapDeadline = Date().addingTimeInterval(2)
                var playing = false
                while Date() < tapDeadline && !playing {
                    let fresh = app.descendants(matching: .any)["exercise.status"].firstMatch
                    playing = fresh.exists && fresh.label.contains("exercisePlaying")
                    if !playing { Thread.sleep(forTimeInterval: 0.25) }
                }
                if playing { break }
            }
        }

        // 点选上报 exercisePlaying（原生状态条确认播放器已同屏打开并播放）。
        let playingLabel = waitForStatus(containing: "exercisePlaying", timeout: 30)
        XCTAssertTrue(playingLabel.contains("exercisePlaying"),
                      "点动作后未上报 exercisePlaying（最后状态：\(playingLabel)）")
        XCTAssertTrue(app.navigationBars["训练动作"].firstMatch.waitForExistence(timeout: 5),
                      "播放动画后离开了训练动作页（不应跳页）")
        XCTAssertEqual(app.state, .runningForeground, "打开训练动作页后 App 不在前台（疑似崩溃）")

        // 详情同屏的 AX 佐证（主要肌群中文名 + 播放器「暂停」按钮）：
        // AX 能查到就硬断言，查不到打印诊断但不误杀——播放事实已由
        // exercisePlaying 状态 + 下方截图双重留证。
        let muscleMarker = webView.descendants(matching: .any)
            .containing(NSPredicate(format: "label CONTAINS '主要肌群'")).firstMatch
        let pauseBtn = webView.buttons["暂停"].firstMatch
        // 短路：肌群标记先到就不再等暂停按钮（旧写法两段 45 秒
        // 串行等，AX 缺失时一条用例白吃 90 秒）。
        let muscleOK = muscleMarker.waitForExistence(timeout: 15)
        let pauseOK = muscleOK || pauseBtn.waitForExistence(timeout: 15)
        print("EXERCISE-AX detail muscle=\(muscleOK) pause=\(pauseOK) buttons=\(webView.buttons.count)")
        XCTAssertTrue(muscleOK || pauseOK,
                      "详情 AX 佐证缺失（主要肌群与播放器暂停按钮都查不到）")
        let shot1 = XCTAttachment(screenshot: app.screenshot())
        shot1.name = "exercise-page-lower-player"
        shot1.lifetime = .deleteOnSuccess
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
        XCTAssertTrue(retry.waitForExistence(timeout: 30), "训练动作页没进失败态（没有「重试」按钮），可能无限加载中")
        XCTAssertTrue(app.staticTexts["训练动作加载失败"].waitForExistence(timeout: 5), "失败态没有中文说明")
        add(XCTAttachment(screenshot: app.screenshot()))
    }
}
