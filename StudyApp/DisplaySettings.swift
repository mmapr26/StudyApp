import SwiftUI
import UIKit

// MARK: - 显示与布局设置（v2.1.0 新增）
///
/// 8 项设置全部存在本机 UserDefaults，改完即时生效；iPhone 与 iPad 各自独立保存（不跨设备同步）。
/// 字号：跟随系统时读系统字号档（preferredContentSizeCategory）换算缩放；其余档是固定倍率。
/// iPad 再放大 7%；标准档以上正文不低于 12pt。
final class DisplaySettings: ObservableObject {
    enum FontSizeOption: String, CaseIterable {
        case system, small, standard, large, extraLarge
        var label: String {
            switch self {
            case .system: return "跟随系统"
            case .small: return "小"
            case .standard: return "标准"
            case .large: return "大"
            case .extraLarge: return "特大"
            }
        }
    }

    enum Density: String, CaseIterable {
        case comfortable, compact
        var label: String { self == .comfortable ? "舒适" : "紧凑" }
    }

    /// 只在 iPad 上生效；iPhone 永远单列列表。
    enum PadLayout: String, CaseIterable {
        case list, grid2, grid3
        var label: String {
            switch self {
            case .list: return "单列列表"
            case .grid2: return "双列卡片"
            case .grid3: return "三列卡片"
            }
        }
    }

    enum SwitchMode: String, CaseIterable {
        case segmented, swipe, both
        var label: String {
            switch self {
            case .segmented: return "分段选择"
            case .swipe: return "左右滑动"
            case .both: return "两者都要"
            }
        }
    }

    enum CardDefault: String, CaseIterable {
        case collapsed, expanded
        var label: String { self == .collapsed ? "收起只看总括" : "展开全文" }
    }

    enum Appearance: String, CaseIterable {
        case system, light, dark
        var label: String {
            switch self {
            case .system: return "跟随系统"
            case .light: return "浅色"
            case .dark: return "深色"
            }
        }
    }

    enum SelfTestDefault: String, CaseIterable {
        case hidden, shown
        var label: String { self == .hidden ? "默认遮住" : "默认显示" }
    }

    @Published var fontSizeRaw: String = UserDefaults.standard.string(forKey: "display.fontSize") ?? FontSizeOption.system.rawValue {
        didSet { UserDefaults.standard.set(fontSizeRaw, forKey: "display.fontSize") }
    }
    @Published var densityRaw: String = UserDefaults.standard.string(forKey: "display.density") ?? Density.comfortable.rawValue {
        didSet { UserDefaults.standard.set(densityRaw, forKey: "display.density") }
    }
    @Published var padLayoutRaw: String = UserDefaults.standard.string(forKey: "display.padLayout") ?? PadLayout.grid2.rawValue {
        didSet { UserDefaults.standard.set(padLayoutRaw, forKey: "display.padLayout") }
    }
    @Published var switchModeRaw: String = UserDefaults.standard.string(forKey: "display.switchMode") ?? SwitchMode.both.rawValue {
        didSet { UserDefaults.standard.set(switchModeRaw, forKey: "display.switchMode") }
    }
    @Published var cardDefaultRaw: String = UserDefaults.standard.string(forKey: "display.cardDefault") ?? CardDefault.collapsed.rawValue {
        didSet { UserDefaults.standard.set(cardDefaultRaw, forKey: "display.cardDefault") }
    }
    @Published var appearanceRaw: String = UserDefaults.standard.string(forKey: "display.appearance") ?? Appearance.system.rawValue {
        didSet { UserDefaults.standard.set(appearanceRaw, forKey: "display.appearance") }
    }
    @Published var selfTestDefaultRaw: String = UserDefaults.standard.string(forKey: "display.selfTestDefault") ?? SelfTestDefault.hidden.rawValue {
        didSet { UserDefaults.standard.set(selfTestDefaultRaw, forKey: "display.selfTestDefault") }
    }

    /// 跟随系统字号时的系统级缩放（监听系统字号变化）。
    @Published private(set) var systemScale: CGFloat = 1.0

    var fontSize: FontSizeOption { FontSizeOption(rawValue: fontSizeRaw) ?? .system }
    var density: Density { Density(rawValue: densityRaw) ?? .comfortable }
    var padLayout: PadLayout { PadLayout(rawValue: padLayoutRaw) ?? .grid2 }
    var switchMode: SwitchMode { SwitchMode(rawValue: switchModeRaw) ?? .both }
    var cardDefault: CardDefault { CardDefault(rawValue: cardDefaultRaw) ?? .collapsed }
    var appearance: Appearance { Appearance(rawValue: appearanceRaw) ?? .system }
    var selfTestDefault: SelfTestDefault { SelfTestDefault(rawValue: selfTestDefaultRaw) ?? .hidden }

    var fontScale: CGFloat {
        switch fontSize {
        case .system: return systemScale
        case .small: return 0.92
        case .standard: return 1.0
        case .large: return 1.12
        case .extraLarge: return 1.25
        }
    }

    /// 字号下限：标准档以上不低于 12pt（小档允许 11pt）。
    var minFontSize: CGFloat { fontScale >= 1.0 ? 12 : 11 }

    var colorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    init() {
        updateSystemScale()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(systemSizeChanged),
            name: UIContentSizeCategory.didChangeNotification,
            object: nil)
    }

    @objc private func systemSizeChanged() {
        updateSystemScale()
    }

    private func updateSystemScale() {
        switch UIApplication.shared.preferredContentSizeCategory {
        case .extraSmall: systemScale = 0.82
        case .small: systemScale = 0.90
        case .medium: systemScale = 0.94
        case .large: systemScale = 1.0
        case .extraLarge: systemScale = 1.12
        case .extraExtraLarge: systemScale = 1.23
        case .extraExtraExtraLarge: systemScale = 1.35
        case .accessibilityMedium: systemScale = 1.5
        case .accessibilityLarge: systemScale = 1.75
        case .accessibilityExtraLarge: systemScale = 2.0
        case .accessibilityExtraExtraLarge: systemScale = 2.25
        case .accessibilityExtraExtraExtraLarge: systemScale = 2.5
        default: systemScale = 1.0
        }
    }

    func restoreDefaults() {
        fontSizeRaw = FontSizeOption.system.rawValue
        densityRaw = Density.comfortable.rawValue
        padLayoutRaw = PadLayout.grid2.rawValue
        switchModeRaw = SwitchMode.both.rawValue
        cardDefaultRaw = CardDefault.collapsed.rawValue
        appearanceRaw = Appearance.system.rawValue
        selfTestDefaultRaw = SelfTestDefault.hidden.rawValue
    }
}

// MARK: - 设备判断（v2.1.0）
///
/// 分栏只看设备（iPad 才分栏），不看 sizeClass：iPhone Pro Max 横屏是 regular 宽度，
/// 之前按 sizeClass 判会误进分栏、详情空 pane 露一大块黑底——这就是手机端大黑边的来源之一。
enum DeviceInfo {
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
}

// MARK: - 字号体系（v2.1.0）
///
/// 替代全 App 写死的 .system(size:)：跟随「显示与布局」字号设置；iPad 再放大 7%；
/// 标准档以上不低于 12pt。用 .appFont(n) 替换 .font(.system(size: n)) 即可。
struct AppFontModifier: ViewModifier {
    @EnvironmentObject var display: DisplaySettings
    @Environment(\.horizontalSizeClass) private var sizeClass
    let base: CGFloat
    let weight: Font.Weight

    func body(content: Content) -> some View {
        content.font(.system(size: scaledSize, weight: weight))
    }

    private var scaledSize: CGFloat {
        let scaled = base * display.fontScale * (sizeClass == .regular ? 1.07 : 1.0)
        // v2.2.0：字号取整（16.05pt 这类非整数磅值会让字形落在半像素上发虚，取整后和系统原生 App 同样锐利）
        return max(display.minFontSize, scaled.rounded())
    }
}

extension View {
    func appFont(_ base: CGFloat, _ weight: Font.Weight = .regular) -> some View {
        modifier(AppFontModifier(base: base, weight: weight))
    }
}

// MARK: - iPad 卡片网格列数（v2.1.0）

/// 按设置 + 可用宽度算列数：3 列只在够宽时给（12.9 寸横屏），不够宽自动退到 2 列；
/// 2 列在窄屏退到 1 列；iPhone 不走这里（永远单列列表）。
func cardGridColumns(layout: DisplaySettings.PadLayout, width: CGFloat, spacing: CGFloat) -> [GridItem] {
    let count: Int
    switch layout {
    case .list:
        count = 1
    case .grid2:
        count = width >= 600 ? 2 : 1
    case .grid3:
        count = width >= 1000 ? 3 : (width >= 600 ? 2 : 1)
    }
    return Array(repeating: GridItem(.flexible(), spacing: spacing), count: count)
}
