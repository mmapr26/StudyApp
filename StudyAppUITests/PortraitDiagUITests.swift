import XCTest

/// 临时诊断（fix/portrait-diag 分支）：真机肖像全占位——模拟器里走同一路径
/// （教基 → 人物总表 → 搜「巴甫洛夫」）截图取证，定位后删除本文件。
final class PortraitDiagUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launch()
        let alert = app.alerts.firstMatch
        if alert.waitForExistence(timeout: 3), alert.buttons["稍后"].exists {
            alert.buttons["稍后"].tap()
        }
    }

    override func tearDown() { app = nil; super.tearDown() }

    private func shot(_ name: String) {
        let att = XCTAttachment(screenshot: app.screenshot())
        att.name = name
        att.lifetime = .keepAlways
        add(att)
    }

    func testPortraitDiag() {
        // 教基左栏：人物总表入口在「附录」段，排在 32 章之后，必须先把左栏滚到底
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "人物总表")).firstMatch
        let list = app.descendants(matching: .any)["beisong.chapterList"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 15), "教基左栏列表没出现")
        for _ in 0..<25 where !entry.exists {
            list.swipeUp()
            _ = entry.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "滚到底也没找到人物总表入口")
        entry.tap()
        // 等人物总表出来（标题含「人物总表」）
        let title = app.navigationBars.matching(NSPredicate(format: "identifier CONTAINS %@", "人物总表")).firstMatch
        _ = title.waitForExistence(timeout: 10)
        sleep(2)
        shot("01-人物总表-时间线首屏")
        print("PORTRAIT-DIAG 首屏 images 元素数=\(app.images.count)")

        // 搜索巴甫洛夫，卡片必然进首屏
        let search = app.searchFields.firstMatch
        if search.waitForExistence(timeout: 5) {
            search.tap()
            search.typeText("巴甫洛夫")
            sleep(3)
            shot("02-搜索巴甫洛夫")
            print("PORTRAIT-DIAG 搜索后 images 元素数=\(app.images.count)")
            let name = app.staticTexts["巴甫洛夫"].firstMatch
            print("PORTRAIT-DIAG 巴甫洛夫卡片存在=\(name.exists)")
        } else {
            print("PORTRAIT-DIAG 没找到搜索框")
        }
    }
}
