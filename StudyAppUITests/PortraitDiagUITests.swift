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
        // 教基左栏/列表里的人物总表入口
        let entry = app.staticTexts["人物总表 · 200 位"].firstMatch
        if !entry.waitForExistence(timeout: 10) {
            // iPad 左栏是 Label（可能落在 buttons 里），退而求其次按谓词找
            let any = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", "人物总表")).firstMatch
            XCTAssertTrue(any.waitForExistence(timeout: 10), "找不到人物总表入口")
            any.tap()
        } else {
            entry.tap()
        }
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
