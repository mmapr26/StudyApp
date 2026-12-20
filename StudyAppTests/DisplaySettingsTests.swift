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
        let s = DisplaySettings()
        s.fontSizeRaw = DisplaySettings.FontSizeOption.large.rawValue
        XCTAssertEqual(s.dynamicTypeSize, .xLarge)
        XCTAssertEqual(s.webPageZoom, 1.12, accuracy: 0.001)
        s.restoreDefaults()
        XCTAssertEqual(s.fontSize, .system)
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
