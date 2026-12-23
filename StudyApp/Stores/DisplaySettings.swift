import SwiftUI
import UIKit

// MARK: - 显示与布局设置（v2.1.0 新增）
///
/// 6 项设置全部存在本机 UserDefaults，改完即时生效；iPhone 与 iPad 各自独立保存（不跨设备同步）。
/// 界面字号（全 App 统一一套 5 档）：appFont 原生文字、根部 dynamicTypeSize
/// 驱动的系统控件、Web 模块 pageZoom 三处同档跟随。跟随系统时读系统字号档
/// （preferredContentSizeCategory）换算缩放；其余档是固定倍率。
/// iPad 再放大 7%；标准档以上正文不低于 12pt。
/// iPhone 档位倍率单独钳制（大 1.06 / 特大 1.12，iPad 仍 1.12 / 1.25）：
/// 手机屏窄，特大 1.25 会挤压遮挡；档位本身保留、两端各自保存，互不影响。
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
        /// 字体面板里的短标签（5 档并排一排，长标签放不下）
        var shortLabel: String {
            switch self {
            case .system: return "系统"
            case .small: return "小"
            case .standard: return "标准"
            case .large: return "大"
            case .extraLarge: return "特大"
            }
        }
    }

    /// 字体颜色预设（v2.13.x 新增，用户点名要）：只给适合长时间阅读的墨色，
    /// 不做取色器。作用于目录与卡片的正文主色（标题/正文）；次要文字与强调蓝不受影响。
    /// 每档都是动态色：浅色模式用深墨色，深色模式自动换成对应的浅色版，
    /// 保证深底上也可读（面板里的圆点也用这个动态色，所见即所得）。
    enum TextColorPreset: String, CaseIterable {
        case `default`, darkGray, inkBlue, darkBrown, inkGreen
        var label: String {
            switch self {
            case .default: return "默认黑"
            case .darkGray: return "深灰"
            case .inkBlue: return "墨蓝"
            case .darkBrown: return "深棕"
            case .inkGreen: return "墨绿"
            }
        }
        /// 动态色本体（单测直接验它在深/浅色下的对比度，见 DisplaySettingsTests）
        var uiColor: UIColor {
            UIColor { trait in
                let dark = trait.userInterfaceStyle == .dark
                switch self {
                case .default:
                    return dark ? UIColor(red: 0.94, green: 0.94, blue: 0.96, alpha: 1)
                                : UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1)
                case .darkGray:
                    return dark ? UIColor(red: 0.76, green: 0.77, blue: 0.80, alpha: 1)
                                : UIColor(red: 0.26, green: 0.27, blue: 0.30, alpha: 1)
                case .inkBlue:
                    return dark ? UIColor(red: 0.60, green: 0.75, blue: 0.96, alpha: 1)
                                : UIColor(red: 0.07, green: 0.19, blue: 0.38, alpha: 1)
                case .darkBrown:
                    return dark ? UIColor(red: 0.87, green: 0.71, blue: 0.55, alpha: 1)
                                : UIColor(red: 0.29, green: 0.18, blue: 0.09, alpha: 1)
                case .inkGreen:
                    return dark ? UIColor(red: 0.62, green: 0.83, blue: 0.66, alpha: 1)
                                : UIColor(red: 0.10, green: 0.26, blue: 0.16, alpha: 1)
                }
            }
        }
        var color: Color { Color(uiColor: uiColor) }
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

    @Published var fontSizeRaw: String = UserDefaults.standard.string(forKey: "display.fontSize") ?? FontSizeOption.system.rawValue {
        didSet { UserDefaults.standard.set(fontSizeRaw, forKey: "display.fontSize") }
    }
    /// 字体颜色预设（本机 UserDefaults，与字号同处保存；改完即时生效）
    @Published var textColorRaw: String = UserDefaults.standard.string(forKey: "display.textColor") ?? TextColorPreset.default.rawValue {
        didSet { UserDefaults.standard.set(textColorRaw, forKey: "display.textColor") }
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
    @Published var appearanceRaw: String = UserDefaults.standard.string(forKey: "display.appearance") ?? Appearance.system.rawValue {
        didSet { UserDefaults.standard.set(appearanceRaw, forKey: "display.appearance") }
    }

    /// 跟随系统字号时的系统级缩放（监听系统字号变化）。
    @Published private(set) var systemScale: CGFloat = 1.0

    var fontSize: FontSizeOption { FontSizeOption(rawValue: fontSizeRaw) ?? .system }
    var textColorPreset: TextColorPreset { TextColorPreset(rawValue: textColorRaw) ?? .default }
    /// 目录与卡片正文的主色（动态色，深色模式自动换浅色版）
    var textColor: Color { textColorPreset.color }
    var density: Density { Density(rawValue: densityRaw) ?? .comfortable }
    var padLayout: PadLayout { PadLayout(rawValue: padLayoutRaw) ?? .grid2 }
    var switchMode: SwitchMode { SwitchMode(rawValue: switchModeRaw) ?? .both }
    var appearance: Appearance { Appearance(rawValue: appearanceRaw) ?? .system }

    var fontScale: CGFloat {
        Self.fontScale(for: fontSize, systemScale: systemScale, isPad: DeviceInfo.isPad)
    }

    /// 档位 → 倍率。iPad：小 0.92 / 标准 1.0 / 大 1.12 / 特大 1.25（原口径不变）。
    /// iPhone 钳制上两档：大 1.06 / 特大 1.12——手机上手动选到最大档也不遮挡；
    /// 小/标准两端一致。跟随系统档两端都不钳制（系统无障碍大字号原样跟随，
    /// 那是用户在系统里明确设的，不在本 App 里二次压小）。
    static func fontScale(for option: FontSizeOption,
                          systemScale: CGFloat,
                          isPad: Bool) -> CGFloat {
        switch option {
        case .system: return systemScale
        case .small: return 0.92
        case .standard: return 1.0
        case .large: return isPad ? 1.12 : 1.06
        case .extraLarge: return isPad ? 1.25 : 1.12
        }
    }

    /// 字号下限（字体全量审计定版）：任何档位不低于 12pt；详情正文（宋体）不低于 14pt。
    var minFontSize: CGFloat { 12 }

    // MARK: 全局界面字号映射（同一套 5 档，不新增第二套档位）
    //
    // appFont 用的是固定磅值 Font.system(size:) / Font.custom(size:)，
    // 不响应环境 dynamicTypeSize，所以根部设 dynamicTypeSize 只会驱动
    // 没走 appFont 的系统文字（导航标题、Tab 标签、Picker 分段、
    // List 分节头、Form/TextField/Toggle 等系统控件），不会与 appFont
    // 双重放大。映射按各档 fontScale 对 DynamicTypeSize.large（默认档，
    // 正文 17pt）的相对比例就近取档：小 0.92→medium、标准 1.0→large、
    // 大 1.12→xLarge、特大 1.25→xxLarge；跟随系统档按 systemScale
    // 反查回对应的系统档（无障碍大字号也原样跟随）。
    var dynamicTypeSize: DynamicTypeSize {
        Self.dynamicTypeSize(for: fontSize, systemScale: systemScale, isPad: DeviceInfo.isPad)
    }

    /// isPad 默认 true = 原映射（旧调用与旧单测不变）；iPhone 按钳制后的
    /// fontScale 就近取档：大 1.06→large（与标准同档，系统文字不先涨一档）、
    /// 特大 1.12→xLarge（不再 xxLarge，导航/Tab 标签不被撑爆）。
    static func dynamicTypeSize(for option: FontSizeOption,
                                systemScale: CGFloat,
                                isPad: Bool = true) -> DynamicTypeSize {
        switch option {
        case .small: return .medium
        case .standard: return .large
        case .large: return isPad ? .xLarge : .large
        case .extraLarge: return isPad ? .xxLarge : .xLarge
        case .system:
            switch systemScale {
            case ..<0.86: return .xSmall
            case ..<0.92: return .small
            case ..<0.97: return .medium
            case ..<1.06: return .large
            case ..<1.18: return .xLarge
            case ..<1.29: return .xxLarge
            case ..<1.43: return .xxxLarge
            case ..<1.63: return .accessibility1
            case ..<1.88: return .accessibility2
            case ..<2.13: return .accessibility3
            case ..<2.38: return .accessibility4
            default: return .accessibility5
            }
        }
    }

    /// Web 模块（图谱/解剖/训练）页面缩放：与原生同一套档位倍率，
    /// 但钳制在 0.92–1.25——页面是整屏模型+控件布局，倍率再大
    /// 会挤坏点选与布局；跟随系统档按 systemScale 同样钳制。
    var webPageZoom: CGFloat {
        Self.webPageZoom(for: fontSize, systemScale: systemScale, isPad: DeviceInfo.isPad)
    }

    /// isPad 默认 true = 原映射；iPhone 与 fontScale 同步钳制
    /// （大 1.06 / 特大 1.12，跟随系统上限也降到 1.12，Web 控件不被挤出屏）。
    static func webPageZoom(for option: FontSizeOption,
                            systemScale: CGFloat,
                            isPad: Bool = true) -> CGFloat {
        switch option {
        case .small: return 0.92
        case .standard: return 1.0
        case .large: return isPad ? 1.12 : 1.06
        case .extraLarge: return isPad ? 1.25 : 1.12
        case .system: return min(max(systemScale, 0.92), isPad ? 1.25 : 1.12)
        }
    }

    var colorScheme: ColorScheme? {
        switch appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// iPhone 存量字号一次性下调的判定（纯函数，单测直接验）：
    /// 仅 iPhone、尚未迁过、当前正是特大时，降到标准；其余情况不动。
    /// 无法区分“旧迁移强制的特大”与“用户手动选的特大”——保守处理：
    /// 只降一回且只降特大这一档（用户已明确说手机字体可以小一点），
    /// 之后手动再选特大不会被再次改掉，且手机特大倍率已钳制到 1.12 不遮挡。
    static func phoneShrinkMigrationTarget(current: FontSizeOption,
                                           isPad: Bool,
                                           alreadyMigrated: Bool) -> FontSizeOption? {
        guard !isPad, !alreadyMigrated, current == .extraLarge else { return nil }
        return .standard
    }

    init() {
        // v2.4.1：用户要求字体调到最高——一次性把字号切到“特大”（1.25×，App 内最大档，
        // iPad 再放大 7%）。只迁一次，之后他在“我的 → 显示与布局”里仍可自由改，不会再被强制改回去。
        // 注意：init 里给属性赋值不触发 didSet，所以 UserDefaults 要显式再写一遍，否则下次启动会弹回旧档。
        // v2.13.8 修订：这条强制只保留在 iPad；iPhone 全新安装默认标准档，
        // 不再一上来就特大（手机特大挤压遮挡，用户要求手机字体小一点）。
        if !UserDefaults.standard.bool(forKey: "display.fontMaxMigrated") {
            let initial: FontSizeOption = DeviceInfo.isPad ? .extraLarge : .standard
            fontSizeRaw = initial.rawValue
            UserDefaults.standard.set(initial.rawValue, forKey: "display.fontSize")
            UserDefaults.standard.set(true, forKey: "display.fontMaxMigrated")
        }
        // v2.13.8：iPhone 存量用户（已被旧迁移强制特大 1.25）一次性降到标准档；
        // 判定口径见 phoneShrinkMigrationTarget。无论是否命中都置位迁移标记，
        // 保证只跑一次、之后手动选档永不被覆盖。iPad 不动。
        if !UserDefaults.standard.bool(forKey: "display.phoneFontShrinkMigrated") {
            if let target = Self.phoneShrinkMigrationTarget(
                current: fontSize, isPad: DeviceInfo.isPad, alreadyMigrated: false) {
                fontSizeRaw = target.rawValue
                UserDefaults.standard.set(target.rawValue, forKey: "display.fontSize")
            }
            UserDefaults.standard.set(true, forKey: "display.phoneFontShrinkMigrated")
        }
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
        textColorRaw = TextColorPreset.default.rawValue
        densityRaw = Density.comfortable.rawValue
        padLayoutRaw = PadLayout.grid2.rawValue
        switchModeRaw = SwitchMode.both.rawValue
        appearanceRaw = Appearance.system.rawValue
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
/// 任何档位不低于 12pt（详情宋体正文不低于 14pt）。用 .appFont(n) 替换 .font(.system(size: n)) 即可。
struct AppFontModifier: ViewModifier {
    @EnvironmentObject var display: DisplaySettings
    @Environment(\.horizontalSizeClass) private var sizeClass
    let base: CGFloat
    let weight: Font.Weight
    /// true = 宋体（Songti SC，系统自带衬线体）：笔画有粗细对比，质感像纸质书。
    /// 只用在详情页正文（方案 A）；标题/标签/按钮保持黑体。
    let serif: Bool

    func body(content: Content) -> some View {
        content.font(font)
    }

    private var font: Font {
        if serif {
            return Font.custom("Songti SC", size: scaledSize).weight(weight)
        }
        return .system(size: scaledSize, weight: weight)
    }

    private var scaledSize: CGFloat {
        // +7% 只给 iPad：iPhone Pro Max 横屏也是 regular 宽度，此前手机横屏
        // 会再叠一层 1.07（特大档实际 1.12×1.07≈1.20），与手机钳制相抵消。
        let padBoost: CGFloat = (DeviceInfo.isPad && sizeClass == .regular) ? 1.07 : 1.0
        let scaled = base * display.fontScale * padBoost
        // v2.2.0：字号取整（16.05pt 这类非整数磅值会让字形落在半像素上发虚，取整后和系统原生 App 同样锐利）
        return max(serif ? 14 : display.minFontSize, scaled.rounded())
    }
}

// MARK: - 正文主色（字体颜色预设）
///
/// 挂在目录列表 / 卡片容器上：容器内没有显式指定颜色的文字（目录名、卡片标题、
/// 正文）统一走用户选的预设色；显式写了次要色/强调蓝的文字不受影响。
struct AppTextColorModifier: ViewModifier {
    @EnvironmentObject var display: DisplaySettings
    func body(content: Content) -> some View {
        content.foregroundColor(display.textColor)
    }
}

extension View {
    /// 默认字重 medium（正文 400→500 定版）：未显式给字重的文字不再用 regular。
    func appFont(_ base: CGFloat, _ weight: Font.Weight = .medium) -> some View {
        modifier(AppFontModifier(base: base, weight: weight, serif: false))
    }

    /// 目录与卡片的正文主色 = 「字体」面板里选的颜色预设（见 DisplaySettings.TextColorPreset）。
    func appTextColor() -> some View {
        modifier(AppTextColorModifier())
    }

    /// 正文专用：宋体（方案 A，v2.4.2）。只用在详情页正文，标题/标签/按钮保持黑体。
    func appFontSerif(_ base: CGFloat, _ weight: Font.Weight = .semibold) -> some View {
        modifier(AppFontModifier(base: base, weight: weight, serif: true))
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
