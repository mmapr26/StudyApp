// 口径出处：StudyApp/Utilities/UpdateChecker.swift 的 isNewer(than:)——
// 远端 version.json 的 version 与本机 MARKETING_VERSION 按 "." 分段比整数
// （不是字符串比大小，所以 2.10.0 > 2.9.0）；缺段按 0 补齐（2.9 与 2.9.0 相等）；
// 全部段相等返回 false（不算有新版）。
import XCTest
@testable import StudyApp

final class UpdateCheckerTests: XCTestCase {

    func testNumericSegmentComparisonNotLexicographic() {
        XCTAssertTrue(UpdateChecker.isNewer("2.10.0", than: "2.9.0"))
        XCTAssertFalse(UpdateChecker.isNewer("2.9.0", than: "2.10.0"))
        XCTAssertTrue(UpdateChecker.isNewer("2.12.0", than: "2.9.9"))
    }

    func testMajorAndMinorBoundaries() {
        XCTAssertTrue(UpdateChecker.isNewer("3.0.0", than: "2.99.99"))
        XCTAssertFalse(UpdateChecker.isNewer("2.99.99", than: "3.0.0"))
        XCTAssertTrue(UpdateChecker.isNewer("3", than: "2"))
        XCTAssertFalse(UpdateChecker.isNewer("2", than: "3"))
    }

    func testEqualVersionsAreNotNewer() {
        XCTAssertFalse(UpdateChecker.isNewer("2.12.0", than: "2.12.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.0", than: "1.0"))
    }

    func testMissingSegmentsPadWithZero() {
        XCTAssertFalse(UpdateChecker.isNewer("2.9", than: "2.9.0"), "2.9 与 2.9.0 相等")
        XCTAssertFalse(UpdateChecker.isNewer("2.9.0", than: "2.9"))
        XCTAssertTrue(UpdateChecker.isNewer("2.9.1", than: "2.9"))
        XCTAssertTrue(UpdateChecker.isNewer("1.0.1", than: "1.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.0", than: "1.0.1"))
    }

    func testPatchIncrement() {
        XCTAssertTrue(UpdateChecker.isNewer("2.12.1", than: "2.12.0"))
        XCTAssertFalse(UpdateChecker.isNewer("2.12.0", than: "2.12.1"))
    }
}
