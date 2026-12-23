// 口径出处：StudyApp/Stores/DisplaySettings.swift 的 TextColorPreset 与字体颜色设置——
// 预设色是动态色：浅色模式用深墨色，深色模式自动换成对应的浅色版；
// 选择存本机 UserDefaults（display.textColor），新实例能读回；
// restoreDefaults 回到默认黑；未知 rawValue 兜底默认黑。
// 对比度按 WCAG 相对亮度公式算：浅色版对白卡、深色版对深色卡（#1C1C1E）都要 ≥ 4.5:1。
import SwiftUI
import XCTest
import UIKit
@testable import Study

final class DisplaySettingsTests: XCTestCase {

    private let colorKey = "display.textColor"

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: colorKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: colorKey)
        super.tearDown()
    }

    func testTextColorDefaultsToDefaultPreset() {
        let s = DisplaySettings()
        XCTAssertEqual(s.textColorPreset, .default)
        XCTAssertEqual(s.textColorRaw, DisplaySettings.TextColorPreset.default.rawValue)
    }

    func testTextColorPersistsAcrossInstances() {
        let s = DisplaySettings()
        s.textColorRaw = DisplaySettings.TextColorPreset.inkBlue.rawValue
        XCTAssertEqual(UserDefaults.standard.string(forKey: colorKey), "inkBlue")
        XCTAssertEqual(DisplaySettings().textColorPreset, .inkBlue)
    }

    func testRestoreDefaultsResetsTextColor() {
        let s = DisplaySettings()
        s.textColorRaw = DisplaySettings.TextColorPreset.darkBrown.rawValue
        s.restoreDefaults()
        XCTAssertEqual(s.textColorPreset, .default)
    }

    func testUnknownRawFallsBackToDefault() {
        UserDefaults.standard.set("neon-pink", forKey: colorKey)
        XCTAssertEqual(DisplaySettings().textColorPreset, .default)
    }

    func testEveryPresetReadableInBothModes() {
        let darkCard = UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
        for preset in DisplaySettings.TextColorPreset.allCases {
            let light = preset.uiColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            let dark = preset.uiColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
            XCTAssertGreaterThanOrEqual(contrastRatio(light, .white), 4.5,
                                        "\(preset.label) 浅色版在白底上对比度不足")
            XCTAssertGreaterThanOrEqual(contrastRatio(dark, darkCard), 4.5,
                                        "\(preset.label) 深色版在深底上对比度不足")
        }
    }

    // MARK: - 全局界面字号映射（dynamicTypeSize / Web pageZoom）

    func testDynamicTypeSizeMappingPerOption() {
        // 固定档按 fontScale 相对默认档就近取 DynamicTypeSize
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .small, systemScale: 1), .medium)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .standard, systemScale: 1), .large)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .large, systemScale: 1), .xLarge)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .extraLarge, systemScale: 1), .xxLarge)
    }

    func testDynamicTypeSizeSystemFollowsSystemScale() {
        // 跟随系统档：systemScale 反查回系统档，无障碍大字号不钳制
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .system, systemScale: 0.82), .xSmall)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .system, systemScale: 0.90), .small)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .system, systemScale: 0.94), .medium)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .system, systemScale: 1.0), .large)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .system, systemScale: 1.12), .xLarge)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .system, systemScale: 1.23), .xxLarge)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .system, systemScale: 1.35), .xxxLarge)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .system, systemScale: 1.5), .accessibility1)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .system, systemScale: 2.5), .accessibility5)
    }

    func testWebPageZoomMappingPerOption() {
        XCTAssertEqual(DisplaySettings.webPageZoom(for: .small, systemScale: 1), 0.92, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.webPageZoom(for: .standard, systemScale: 1), 1.0, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.webPageZoom(for: .large, systemScale: 1), 1.12, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.webPageZoom(for: .extraLarge, systemScale: 1), 1.25, accuracy: 0.001)
    }

    func testWebPageZoomSystemClamped() {
        // 跟随系统档钳制在 0.92–1.25，不挤坏 Web 模型布局
        XCTAssertEqual(DisplaySettings.webPageZoom(for: .system, systemScale: 0.82), 0.92, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.webPageZoom(for: .system, systemScale: 1.12), 1.12, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.webPageZoom(for: .system, systemScale: 2.5), 1.25, accuracy: 0.001)
    }

    func testInstanceMappingsFollowSelectedOption() {
        // 实例映射按当前设备走：iPad 大档 1.12/xLarge，iPhone 钳制 1.06/large
        let s = DisplaySettings()
        s.fontSizeRaw = DisplaySettings.FontSizeOption.large.rawValue
        if DeviceInfo.isPad {
            XCTAssertEqual(s.dynamicTypeSize, .xLarge)
            XCTAssertEqual(s.webPageZoom, 1.12, accuracy: 0.001)
            XCTAssertEqual(s.fontScale, 1.12, accuracy: 0.001)
        } else {
            XCTAssertEqual(s.dynamicTypeSize, .large)
            XCTAssertEqual(s.webPageZoom, 1.06, accuracy: 0.001)
            XCTAssertEqual(s.fontScale, 1.06, accuracy: 0.001)
        }
        s.restoreDefaults()
        XCTAssertEqual(s.fontSize, .system)
    }

    // MARK: - iPhone 字号钳制（v2.13.8：手机字体小一点、最大档不遮挡，iPad 不回归）

    func testFontScalePhoneClampedPadUnchanged() {
        // iPad 原口径
        XCTAssertEqual(DisplaySettings.fontScale(for: .small, systemScale: 1, isPad: true), 0.92, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.fontScale(for: .standard, systemScale: 1, isPad: true), 1.0, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.fontScale(for: .large, systemScale: 1, isPad: true), 1.12, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.fontScale(for: .extraLarge, systemScale: 1, isPad: true), 1.25, accuracy: 0.001)
        // iPhone：小/标准不变，大 1.06、特大 1.12（档位保留、倍率钳制）
        XCTAssertEqual(DisplaySettings.fontScale(for: .small, systemScale: 1, isPad: false), 0.92, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.fontScale(for: .standard, systemScale: 1, isPad: false), 1.0, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.fontScale(for: .large, systemScale: 1, isPad: false), 1.06, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.fontScale(for: .extraLarge, systemScale: 1, isPad: false), 1.12, accuracy: 0.001)
        // 五档在手机上仍严格递增（Aa 面板每档都有可见差别）
        let phone = [DisplaySettings.FontSizeOption.small, .standard, .large, .extraLarge]
            .map { DisplaySettings.fontScale(for: $0, systemScale: 1, isPad: false) }
        XCTAssertEqual(phone, phone.sorted())
        XCTAssertEqual(Set(phone).count, phone.count)
        // 跟随系统两端都不钳制（系统无障碍大字号原样跟随）
        XCTAssertEqual(DisplaySettings.fontScale(for: .system, systemScale: 1.5, isPad: false), 1.5, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.fontScale(for: .system, systemScale: 1.5, isPad: true), 1.5, accuracy: 0.001)
    }

    func testDynamicTypeSizePhoneClamped() {
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .small, systemScale: 1, isPad: false), .medium)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .standard, systemScale: 1, isPad: false), .large)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .large, systemScale: 1, isPad: false), .large)
        // 手机最大档只到 xLarge，不再 xxLarge 撑爆导航/Tab 标签
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .extraLarge, systemScale: 1, isPad: false), .xLarge)
        // iPad 映射不变
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .large, systemScale: 1, isPad: true), .xLarge)
        XCTAssertEqual(DisplaySettings.dynamicTypeSize(for: .extraLarge, systemScale: 1, isPad: true), .xxLarge)
    }

    func testWebPageZoomPhoneClamped() {
        XCTAssertEqual(DisplaySettings.webPageZoom(for: .large, systemScale: 1, isPad: false), 1.06, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.webPageZoom(for: .extraLarge, systemScale: 1, isPad: false), 1.12, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.webPageZoom(for: .system, systemScale: 2.5, isPad: false), 1.12, accuracy: 0.001)
        XCTAssertEqual(DisplaySettings.webPageZoom(for: .system, systemScale: 0.82, isPad: false), 0.92, accuracy: 0.001)
    }

    func testPhoneShrinkMigrationDecision() {
        // 命中：iPhone + 未迁过 + 当前特大 → 标准
        XCTAssertEqual(DisplaySettings.phoneShrinkMigrationTarget(
            current: .extraLarge, isPad: false, alreadyMigrated: false), .standard)
        // iPad 永不动
        XCTAssertNil(DisplaySettings.phoneShrinkMigrationTarget(
            current: .extraLarge, isPad: true, alreadyMigrated: false))
        // 只迁一次：迁过之后手动再选特大不被改掉
        XCTAssertNil(DisplaySettings.phoneShrinkMigrationTarget(
            current: .extraLarge, isPad: false, alreadyMigrated: true))
        // 非特大档一律不动
        for opt in [DisplaySettings.FontSizeOption.system, .small, .standard, .large] {
            XCTAssertNil(DisplaySettings.phoneShrinkMigrationTarget(
                current: opt, isPad: false, alreadyMigrated: false), "\(opt) 不应被迁移改动")
        }
    }

    // MARK: - WCAG 对比度

    private func relativeLuminance(_ color: UIColor) -> CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        func linearized(_ v: CGFloat) -> CGFloat {
            v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearized(r) + 0.7152 * linearized(g) + 0.0722 * linearized(b)
    }

    private func contrastRatio(_ a: UIColor, _ b: UIColor) -> CGFloat {
        let (la, lb) = (relativeLuminance(a), relativeLuminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}
