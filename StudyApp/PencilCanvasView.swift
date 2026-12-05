import SwiftUI
import PencilKit
import UIKit

// MARK: - v2.4.0 iPad Pencil 标注：GoodNotes 式每支笔独立设置 + 覆盖层
//
// 画画走 PencilKit 原生管线（PKCanvasView）；工具条自写，不用系统 PKToolPicker。
// 丝滑硬要求（v2.3.0 立的规矩）：落笔路径上只画线，不写盘、不重算布局、不重渲染；
// 保存只在收笔后防抖 1s 或退出编辑时做；ProMotion 120Hz 下不掉笔。
// v2.3.1 教训：drawingPolicy 必须是 .anyInput（.pencilOnly 只认已配对的 Apple Pencil）；
// 落笔中途绝不重设 canvas.tool、不触发整页重渲染，否则笔画被打断。
//
// v2.5.0 变化（用户要求）：画布分笔和手指——手指不能书写、只能拖动滚卡，笔才写。
// 定稿机制（诊断两轮实证后定的）：不用 hitTest 分流——这个环境里 hitTest 拿到的
// event.allTouches 是空的，按触摸类型分流根本触发不了。改法：正式版
// drawingPolicy = .pencilOnly（PencilKit 自己不收手指的墨），手指拖动由
// Coordinator 挂在画布上的手指专用平移手势接住、直接驱动卡片滚动视图。
// 代价（已知取舍）：笔没电/未配对时它的触摸是手指型，会被当手指滚卡、不出墨——
// 充上电或配对好即恢复；测试模式（-uitest-finger-draw）仍走 .anyInput 让手指能写。
// 同版另一半：每支笔都要有调色盘——工具条上的调色盘按钮改成笔类工具常驻，
// 笔设置面板的颜色区挪到最顶部，打开就能选色/开自定义取色器。
//
// v2.4.0 变化：
//   ① 每支笔独立设置（粗细/浓度/颜色/线型/直线绘制/稳定性），点工具再点一下弹设置面板，
//      照用户发的 GoodNotes 三张图（圆珠笔/荧光笔/橡皮擦）做；设置存本机，下次打开还在。
//   ② 稳定性、压感橡皮是“近似版”：PencilKit 没给接口，iOS 27 才有（用户 iOS 18 用不上）。
//      稳定性 = 收笔后按强度平滑重建笔画（Chaikin 平滑，落笔时原样、抬笔后变平滑）；
//      压感橡皮 = 自定义像素擦，橡皮半径跟笔力走。自动取消选择 iOS 27 才有接口，
//      iOS 18 上不做——切工具或点空白处选区本来就没了，实际影响很小。
//   ③ 点线/虚线 PencilKit 不支持，走覆盖层自绘（AnnotationOverlay.swift 的 stroke 项）。
//   ④ 橡皮三档：笔画（vector，整笔删）、精确（bitmap，像素擦）、圈选（= 套索）。
//      “仅擦除荧光笔”是自定义擦除：按墨水类型 + 半透明认荧光笔（记号笔调得很淡时也可能
//      一起被擦；荧光笔浓度拉到 100% 时认不出来——墨迹里没有“哪支笔写的”这个信息，
//      只能按墨水特征猜）。
//
// v2.4.1 修复（用户 2026-12-02 视频报障：装了 2.4.0 还是不能写；点工具弹出的设置面板
// 跑到页面上方且被顶边裁掉；字体/工具像素调到最高）：
//   ① 不能写：真凶不是 drawingPolicy（.anyInput 早就对了），当时以为是画布外面那层
//      ScrollView 扣触摸（delaysContentTouches + pan 抢触摸），修法是配置器改外层滚动视图。
//      但用户视频证伪了这个说法：他画的时候卡片也不滚动——触摸既没到画布，也没被滚动视图抢走。
//      v2.4.3 根治：画布不再嵌在 ScrollView 里，改成盖在滚动视图上面的独立层（见 CardPager），
//      触摸不再经过滚动视图；配置器已删。
//   ② 设置面板被顶边裁：.popover 挂在用 .position() 挪过位置的工具条上，UIKit 锚点取的是
//      工具条的布局帧（在容器左上角），不是渲染位置，所以面板跑到页面上方被裁。修法：不用
//      系统 popover，改自定义悬浮面板，按工具条当前停靠边贴着工具条放（下边停靠就放上方，
//      上边停靠就放下方，左右停靠就放旁边），点外面空白处关。
//   ③ 字体/工具像素最高：App 字号切到“特大”（1.25×，App 内最大档，一次性迁移，之后用户
//      在“我的 → 显示与布局”里仍可自由改）；工具条图标放大一档（工具 17→21pt、色点 26→30、
//      按钮 36→44、条厚 52→60）。

/// 标注工具（11 个；PencilKit 没有 PKRulerTool 这个类，尺子只能在系统 PKToolPicker 里出现，
/// 自定义工具条做不了，所以按照片的竖排条只做到 11 个工具）
/// 钢笔（v2.4.4）与细线笔/蜡笔/水彩笔/书法笔（v2.4.5）：按 OwlLuna（owaisazmal/OwlLuna，MIT）的
/// 办法接——备忘录/自由笔记同款 PencilKit 引擎，PKInkingTool 换墨水类型就行，压感粗细是墨水
/// 类型自带的，不用换引擎；图标也照 OwlLuna（水彩笔改用 "drop.fill"，因 "paintbrush" 已被记号笔占）。
/// 书法笔就是 iOS 26+ 的芦苇笔 .reed，iOS 18 上不显示，升级系统后自己出来；
/// 但 CI 的 Xcode 16.4 自带 iOS 18 SDK、没有 .reed 符号，现暂用钢笔墨水顶着，
/// 等 CI 升 Xcode 26 再接真芦苇笔。
enum AnnotationTool: String, CaseIterable, Identifiable {
    // 顺序照 OwlLuna：圆珠笔、细线笔、钢笔、书法笔、铅笔、荧光笔、记号笔、蜡笔、水彩笔、橡皮、套索
    case pen, fineliner, fountainPen, calligraphy, pencil, highlighter, marker, crayon, watercolor, eraser, lasso

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pen: return "画笔"
        case .fineliner: return "细线笔"
        case .fountainPen: return "钢笔"
        case .calligraphy: return "书法笔"
        case .pencil: return "铅笔"
        case .highlighter: return "荧光笔"
        case .marker: return "记号笔"
        case .crayon: return "蜡笔"
        case .watercolor: return "水彩笔"
        case .eraser: return "橡皮"
        case .lasso: return "套索"
        }
    }

    /// 设置面板标题（照片里的叫法：画笔叫圆珠笔）
    var settingsTitle: String {
        switch self {
        case .pen: return "圆珠笔"
        case .fineliner: return "细线笔"
        case .fountainPen: return "钢笔"
        case .calligraphy: return "书法笔"
        case .pencil: return "铅笔"
        case .highlighter: return "荧光笔"
        case .marker: return "记号笔"
        case .crayon: return "蜡笔"
        case .watercolor: return "水彩笔"
        case .eraser: return "橡皮擦"
        case .lasso: return "套索"
        }
    }

    var systemImage: String {
        switch self {
        case .pen: return "pencil"
        case .fineliner: return "pencil.line"
        case .fountainPen: return "paintbrush.pointed"
        case .calligraphy: return "pencil.and.scribble"
        case .pencil: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .marker: return "paintbrush"
        case .crayon: return "scribble"
        case .watercolor: return "drop.fill"
        case .eraser: return "eraser"
        case .lasso: return "lasso"
        }
    }

    var isInk: Bool {
        switch self {
        case .pen, .fineliner, .fountainPen, .calligraphy, .pencil, .highlighter, .marker, .crayon, .watercolor: return true
        case .eraser, .lasso: return false
        }
    }

    /// 粗细滑杆范围（照片：圆珠笔 2.3、荧光笔 15.0）
    var widthRange: ClosedRange<CGFloat> {
        switch self {
        case .pen, .pencil: return 0.5...10
        case .fineliner: return 0.25...10
        case .fountainPen: return 1...20
        case .calligraphy: return 1...20
        case .highlighter: return 5...30
        case .marker: return 2...20
        case .crayon, .watercolor: return 2...30
        case .eraser, .lasso: return 1...10
        }
    }
}

/// 墨水颜色（工具条圆点；每支笔自己的颜色另存 settings，不共用）
enum AnnotationColor: String, CaseIterable, Identifiable {
    case black, blue, red, green, yellow, gray

    var id: String { rawValue }

    var uiColor: UIColor {
        switch self {
        case .black: return .black
        case .blue: return .systemBlue
        case .red: return .systemRed
        case .green: return .systemGreen
        case .yellow: return .systemYellow
        case .gray: return UIColor(hexString: "#757575") ?? .gray
        }
    }

    var color: Color { Color(uiColor: uiColor) }

    var hexString: String { uiColor.hexString }
}

// MARK: - 每支笔独立设置（存 UserDefaults JSON，key annotation.toolSettings.v1）

struct PenSettings: Codable, Equatable {
    var width: CGFloat
    var opacity: CGFloat // 浓度 0.1...1
    var colorHex: String
    var lineStyle: OverlayLineStyle
    var straighten: Bool // 直线绘制：收笔后把近似直线的笔画拉直
    var stability: Double // 0...10，0 = 关；收笔后平滑重建

    static func defaults(for tool: AnnotationTool) -> PenSettings {
        switch tool {
        case .pen: return PenSettings(width: 5, opacity: 1, colorHex: "#000000", lineStyle: .solid, straighten: false, stability: 0)
        case .fineliner: return PenSettings(width: 2, opacity: 1, colorHex: "#000000", lineStyle: .solid, straighten: false, stability: 0)
        case .fountainPen: return PenSettings(width: 5, opacity: 1, colorHex: "#000000", lineStyle: .solid, straighten: false, stability: 0)
        case .calligraphy: return PenSettings(width: 5, opacity: 1, colorHex: "#000000", lineStyle: .solid, straighten: false, stability: 0)
        case .pencil: return PenSettings(width: 4, opacity: 1, colorHex: "#000000", lineStyle: .solid, straighten: false, stability: 0)
        case .highlighter: return PenSettings(width: 14, opacity: 0.5, colorHex: "#FDD835", lineStyle: .solid, straighten: false, stability: 0)
        case .marker: return PenSettings(width: 8, opacity: 0.5, colorHex: "#000000", lineStyle: .solid, straighten: false, stability: 0)
        case .crayon: return PenSettings(width: 8, opacity: 1, colorHex: "#000000", lineStyle: .solid, straighten: false, stability: 0)
        case .watercolor: return PenSettings(width: 12, opacity: 1, colorHex: "#000000", lineStyle: .solid, straighten: false, stability: 0)
        case .eraser, .lasso: return PenSettings(width: 5, opacity: 1, colorHex: "#000000", lineStyle: .solid, straighten: false, stability: 0)
        }
    }
}

enum EraserMode: String, Codable, CaseIterable {
    case stroke, pixel, lasso

    var label: String {
        switch self {
        case .stroke: return "笔画"
        case .pixel: return "精确"
        case .lasso: return "圈选"
        }
    }

    var systemImage: String {
        switch self {
        case .stroke: return "scribble"
        case .pixel: return "circle.dotted"
        case .lasso: return "lasso"
        }
    }
}

struct EraserSettings: Codable, Equatable {
    var mode: EraserMode = .stroke
    var onlyHighlighter: Bool = false
    var erasesOverlay: Bool = false // 擦除胶带：橡皮也擦文本框/形状/图片那层
    var pressureSensitive: Bool = false
    var sensitivity: Double = 0.5 // 压力灵敏度 0...1
}

struct AnnotationToolSettings: Codable, Equatable {
    var pen: PenSettings = .defaults(for: .pen)
    var fineliner: PenSettings = .defaults(for: .fineliner)
    var fountainPen: PenSettings = .defaults(for: .fountainPen)
    var calligraphy: PenSettings = .defaults(for: .calligraphy)
    var pencil: PenSettings = .defaults(for: .pencil)
    var highlighter: PenSettings = .defaults(for: .highlighter)
    var marker: PenSettings = .defaults(for: .marker)
    var crayon: PenSettings = .defaults(for: .crayon)
    var watercolor: PenSettings = .defaults(for: .watercolor)
    var eraser: EraserSettings = EraserSettings()
    var hiddenTools: [String] = []

    func penSettings(for tool: AnnotationTool) -> PenSettings {
        switch tool {
        case .pen: return pen
        case .fineliner: return fineliner
        case .fountainPen: return fountainPen
        case .calligraphy: return calligraphy
        case .pencil: return pencil
        case .highlighter: return highlighter
        case .marker: return marker
        case .crayon: return crayon
        case .watercolor: return watercolor
        case .eraser, .lasso: return .defaults(for: tool)
        }
    }

    mutating func setPenSettings(_ value: PenSettings, for tool: AnnotationTool) {
        switch tool {
        case .pen: pen = value
        case .fineliner: fineliner = value
        case .fountainPen: fountainPen = value
        case .calligraphy: calligraphy = value
        case .pencil: pencil = value
        case .highlighter: highlighter = value
        case .marker: marker = value
        case .crayon: crayon = value
        case .watercolor: watercolor = value
        case .eraser, .lasso: break
        }
    }
}

@MainActor
final class AnnotationSettingsStore: ObservableObject {
    @Published var currentTool: AnnotationTool = .pen {
        didSet {
            // 记下上一支笔（双击笔“切回上支笔”用；切橡皮另有 toolBeforeEraser）
            if oldValue != currentTool { previousTool = oldValue }
        }
    }
    /// 上一支笔（currentTool 每次换都记）
    private(set) var previousTool: AnnotationTool = .pen
    /// 切橡皮前是哪支笔（双击笔切回用）
    private var toolBeforeEraser: AnnotationTool?
    @Published var settings: AnnotationToolSettings = AnnotationToolSettings() {
        didSet { save() }
    }

    private static let defaultsKey = "annotation.toolSettings.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode(AnnotationToolSettings.self, from: data) {
            settings = decoded
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
    }

    var currentPen: PenSettings { settings.penSettings(for: currentTool) }

    func updatePen(_ tool: AnnotationTool, _ change: (inout PenSettings) -> Void) {
        var value = settings.penSettings(for: tool)
        change(&value)
        settings.setPenSettings(value, for: tool)
    }

    func updateEraser(_ change: (inout EraserSettings) -> Void) {
        var value = settings.eraser
        change(&value)
        settings.eraser = value
    }

    func reset(tool: AnnotationTool) {
        if tool == .eraser {
            settings.eraser = EraserSettings()
        } else {
            settings.setPenSettings(.defaults(for: tool), for: tool)
        }
    }

    func resetAll() {
        settings = AnnotationToolSettings()
        if !visibleTools.contains(currentTool) {
            currentTool = .pen
        }
    }

    /// 双击笔（系统默认“切橡皮”）：笔 <-> 橡皮来回切，切回的是切橡皮前那支笔。
    /// 用户直接点工具条切到橡皮、再双击，也能靠 previousTool 切回。
    func toggleEraser() {
        if currentTool == .eraser {
            let back = toolBeforeEraser ?? previousTool
            currentTool = visibleTools.contains(back) ? back : .pen
            toolBeforeEraser = nil
        } else {
            toolBeforeEraser = currentTool
            currentTool = .eraser
        }
    }

    /// 双击笔（系统设成“切回上支笔”时）：回到上一支笔
    func switchToPreviousTool() {
        let prev = previousTool
        guard prev != currentTool, visibleTools.contains(prev) else { return }
        currentTool = prev
    }

    func hide(tool: AnnotationTool) {
        guard visibleTools.count > 1 else { return } // 至少留一支笔
        if !settings.hiddenTools.contains(tool.rawValue) {
            settings.hiddenTools.append(tool.rawValue)
        }
        if currentTool == tool {
            currentTool = visibleTools.first ?? .pen
        }
    }

    func unhide(tool: AnnotationTool) {
        settings.hiddenTools.removeAll { $0 == tool.rawValue }
    }

    var visibleTools: [AnnotationTool] {
        AnnotationTool.allCases.filter { tool in
            // 书法笔（芦苇笔 .reed）是 iOS 26+ 才有的墨水，旧系统上不显示（照 OwlLuna 的 kinds 做法）；
            // CI 模拟器是 iOS 26.2，那边会显示并参与测试。
            if tool == .calligraphy {
                if #available(iOS 26.0, *) {
                    return !settings.hiddenTools.contains(tool.rawValue)
                }
                return false
            }
            return !settings.hiddenTools.contains(tool.rawValue)
        }
    }

    var hiddenToolList: [AnnotationTool] {
        AnnotationTool.allCases.filter { tool in
            if tool == .calligraphy {
                if #available(iOS 26.0, *) {
                    return settings.hiddenTools.contains(tool.rawValue)
                }
                return false
            }
            return settings.hiddenTools.contains(tool.rawValue)
        }
    }
}

// MARK: - 画布句柄：详情页持有，退出编辑时强制落盘、工具条撤销/重做用

struct EraseCircle {
    var center: CGPoint
    var radius: CGFloat
}

struct EraseOptions {
    var onlyHighlighter: Bool = false
    var erasesOverlay: Bool = false
    var pressureSensitive: Bool = false
    var sensitivity: Double = 0.5
    var pixelMode: Bool = false // true = 精确（切分笔画），false = 笔画（整笔删）
}

/// 画布句柄：详情页持有，退出编辑时强制落盘、工具条撤销/重做用。
/// 只在主线程用（@StateObject / 画布 delegate 都是主线程），标 @MainActor 才能碰
/// 同样 @MainActor 的 AnnotationOverlayState（跨层撤销要读它的 canUndo/lastChange）。
@MainActor
final class PencilCanvasHandle: ObservableObject {
    weak var canvas: PKCanvasView?
    weak var overlayState: AnnotationOverlayState?
    var onFlush: (() -> Void)?
    var onClearPage: (() -> Void)?
    var onBeginCustomErase: (() -> Void)?
    var onCustomErase: (([EraseCircle], EraseOptions) -> Void)?
    var onEndCustomErase: (() -> Void)?

    /// 墨迹层最近一次改动时间（跨层撤销排序用）
    var inkLastChange: Date = .distantPast

    /// 当前笔画数（v2.4.3：UI 测试钩子，确认落笔真的出了墨；只在 refresh() 时更新，
    /// 绝不在落笔中途碰 SwiftUI 状态，见文件头 v2.3.1）
    var strokeCount: Int = 0

    /// 落笔门闩（v2.5.1，标注态滑动翻页防误触用）：isDrawing 在落笔瞬间置真、抬笔置假；
    /// strokeSerial 每落一笔 +1。都是普通变量、落笔路径上只写不发通知（不碰 v2.3.1 铁律），
    /// 翻页器在手势回调里读它们，把笔的横向笔画挡在翻页门外。
    var isDrawing = false
    var strokeSerial = 0

    func flush() { onFlush?() }
    /// 标注态横滑翻卡（v2.5.1）：true = 下一张、false = 上一张；翻页器接线到自己的 goTo
    var onSwipeFlip: ((Bool) -> Void)?
    func clearPage() { onClearPage?() }
    func beginCustomErase() { onBeginCustomErase?() }
    func customErase(circles: [EraseCircle], options: EraseOptions) { onCustomErase?(circles, options) }
    func endCustomErase() { onEndCustomErase?() }

    func undo() { canvas?.undoManager?.undo(); refresh() }
    func redo() { canvas?.undoManager?.redo(); refresh() }
    /// 只在收笔 / 点撤销重做后刷新按钮状态，绝不在落笔中途调用（见文件头 v2.3.1）
    func refresh() {
        strokeCount = canvas?.drawing.strokes.count ?? 0
        objectWillChange.send()
    }
    var canUndo: Bool { canvas?.undoManager?.canUndo ?? false }
    var canRedo: Bool { canvas?.undoManager?.canRedo ?? false }

    /// 跨层撤销：墨迹和覆盖层哪个最近改的就先退哪个；退不动的退另一个
    func undoCombined() {
        let inkCan = canUndo
        let ovCan = overlayState?.canUndo == true
        guard inkCan || ovCan else { return }
        let ovTime = overlayState?.lastChange ?? .distantPast
        if ovCan && (!inkCan || ovTime >= inkLastChange) {
            overlayState?.undo()
        } else if inkCan {
            undo()
        } else {
            overlayState?.undo()
        }
        refresh()
    }

    func redoCombined() {
        let inkCan = canRedo
        let ovCan = overlayState?.canRedo == true
        guard inkCan || ovCan else { return }
        let ovTime = overlayState?.lastChange ?? .distantPast
        if ovCan && (!inkCan || ovTime >= inkLastChange) {
            overlayState?.redo()
        } else if inkCan {
            redo()
        } else {
            overlayState?.redo()
        }
        refresh()
    }

    var canUndoCombined: Bool { canUndo || (overlayState?.canUndo == true) }
    var canRedoCombined: Bool { canRedo || (overlayState?.canRedo == true) }
}

// MARK: - 透明 Pencil 画布（盖在卡片内容上、跟着内容一起滚）

/// 分笔/手指的画布（v2.5.0）：手指触摸在 hitTest 阶段穿透到下面的 ScrollView 滚卡，
/// 笔（Apple Pencil 是 .pencil、第三方触控笔是 .stylus）才落到画布上书写。
/// 判断看整个事件里有没有笔触摸：手掌先落、笔后下时事件里两样都有，只看第一个
/// 触摸会把笔误判成手指放走、写不上；事件里有笔就交给画布，没笔才穿透。
/// 笔已经在画时手掌再落下，触摸会到画布——PencilKit 同一时刻只认一支在画的
/// 触摸，多余的手指触摸不会出墨，正好当手掌防误触用。
struct PencilCanvasView: UIViewRepresentable {
    let cardId: String
    let store: CardOverridesStore
    @ObservedObject var settings: AnnotationSettingsStore
    @ObservedObject var overlayState: AnnotationOverlayState
    let reloadToken: Int
    let width: CGFloat
    let handle: PencilCanvasHandle
    /// 标注态横滑翻卡回调（翻页器传自己的 goTo 包装）；缺省 nil 时横滑不翻卡
    var onSwipeFlip: ((Bool) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store, handle: handle, settingsStore: settings, overlayState: overlayState)
    }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        // 笔/手指分流（v2.5.0 定稿，机制见文件头）：正式版 .pencilOnly + 手指平移手势滚卡；
        // UI 测试放行：模拟器合成的全是手指触摸，带 -uitest-finger-draw 启动时用 .anyInput
        // 让手指也能写，云端自测才能验落笔出墨（此时不挂滚卡手势，行为同 v2.4.x）。
        if ProcessInfo.processInfo.arguments.contains("-uitest-finger-draw") {
            canvas.drawingPolicy = .anyInput
        } else {
            canvas.drawingPolicy = .pencilOnly
            canvas.isScrollEnabled = false
            context.coordinator.installFingerScroll(on: canvas)
        }
        canvas.delegate = context.coordinator
        // 双击笔切橡皮：这是 Apple Pencil 的系统手势，App 必须自己挂
        // UIPencilInteraction 才会响应（否则双击什么都不发生）。
        // 注意：UIPencilInteraction.Tap 是 iOS 17.5+ 才有的类型，部署目标 iOS 16，
        // 所以挂手势也要用 #available 守着（用户在 iOS 18 上，不受影响）。
        if #available(iOS 17.5, *) {
            canvas.addInteraction(UIPencilInteraction(delegate: context.coordinator))
        }
        canvas.tool = context.coordinator.pkTool()
        context.coordinator.noteAppliedConfig()
        handle.canvas = canvas
        handle.onSwipeFlip = onSwipeFlip
        let coordinator = context.coordinator
        handle.onFlush = { [weak coordinator] in coordinator?.flush() }
        handle.onClearPage = { [weak coordinator] in coordinator?.clearPage() }
        handle.onBeginCustomErase = { [weak coordinator] in coordinator?.beginCustomErase() }
        handle.onCustomErase = { [weak coordinator] circles, options in coordinator?.applyCustomErase(circles: circles, options: options) }
        handle.onEndCustomErase = { [weak coordinator] in coordinator?.endCustomErase() }
        coordinator.attach(canvas: canvas, cardId: cardId, token: reloadToken, width: width)
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        handle.onSwipeFlip = onSwipeFlip
        context.coordinator.sync(canvas: uiView, cardId: cardId, token: reloadToken, width: width)
    }

    /// 画布的 delegate 与保存逻辑都跑在主线程（UIViewRepresentable 本身就是 @MainActor），
    /// 所以 Coordinator 也标 @MainActor，调 CardOverridesStore 时隔离正确。
    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate, UIPencilInteractionDelegate, UIGestureRecognizerDelegate {
        let store: CardOverridesStore
        let handle: PencilCanvasHandle
        let settingsStore: AnnotationSettingsStore
        weak var overlayState: AnnotationOverlayState?
        private weak var canvas: PKCanvasView?
        private var loadedCardId: String?
        private var loadedToken: Int = -1
        private var currentWidth: CGFloat = 0

        /// 已赋给画布的工具配置；sync 只在配置真换了才重新赋值——落笔中途
        /// 绝不碰 canvas.tool，否则正在画的笔画会被打断（v2.3.1）。
        private struct AppliedConfig: Equatable {
            var tool: AnnotationTool
            var width: CGFloat
            var opacity: CGFloat
            var colorHex: String
            var eraserMode: EraserMode
            var onlyHighlighter: Bool
            var pressureSensitive: Bool
            var erasesOverlay: Bool
        }
        private var appliedConfig: AppliedConfig?
        private var saveWorkItem: DispatchWorkItem?
        private var strokeStartDrawing: PKDrawing?
        private var eraseSnapshot: PKDrawing?

        init(store: CardOverridesStore, handle: PencilCanvasHandle,
             settingsStore: AnnotationSettingsStore, overlayState: AnnotationOverlayState) {
            self.store = store
            self.handle = handle
            self.settingsStore = settingsStore
            self.overlayState = overlayState
        }

        private func currentConfig() -> AppliedConfig {
            let tool = settingsStore.currentTool
            let pen = settingsStore.currentPen
            let eraser = settingsStore.settings.eraser
            return AppliedConfig(tool: tool, width: pen.width, opacity: pen.opacity,
                                 colorHex: pen.colorHex, eraserMode: eraser.mode,
                                 onlyHighlighter: eraser.onlyHighlighter,
                                 pressureSensitive: eraser.pressureSensitive,
                                 erasesOverlay: eraser.erasesOverlay)
        }

        func noteAppliedConfig() {
            appliedConfig = currentConfig()
        }

        func pkTool() -> PKTool {
            let tool = settingsStore.currentTool
            let settings = settingsStore.settings
            switch tool {
            case .pen, .fountainPen, .fineliner, .crayon, .watercolor, .calligraphy, .pencil, .highlighter, .marker:
                let pen = settings.penSettings(for: tool)
                // 记号笔/荧光笔是划重点的：透明度封顶 0.5，黑色半透明也不会把黑字盖住。
                // 不只改默认值——用户以前存过 1.0、或把浓度滑满，照样封顶。
                let effectiveOpacity = (tool == .marker || tool == .highlighter) ? min(pen.opacity, 0.5) : pen.opacity
                let color = (UIColor(hexString: pen.colorHex) ?? .black).withAlphaComponent(effectiveOpacity)
                switch tool {
                case .pen: return PKInkingTool(.pen, color: color, width: pen.width)
                case .fineliner:
                    // .monoline 是 iOS 17+ 的墨水（版本 2），iOS 16 回退圆珠笔
                    if #available(iOS 17.0, *) {
                        return PKInkingTool(.monoline, color: color, width: pen.width)
                    } else {
                        return PKInkingTool(.pen, color: color, width: pen.width)
                    }
                case .fountainPen:
                    // .fountainPen 是 iOS 17 才有的墨水类型（部署目标 iOS 16 编不过），
                    // iOS 17+ 用真钢笔，iOS 16 回退成普通圆珠笔。用户在 iOS 18 上，走的是真钢笔。
                    if #available(iOS 17.0, *) {
                        return PKInkingTool(.fountainPen, color: color, width: pen.width)
                    } else {
                        return PKInkingTool(.pen, color: color, width: pen.width)
                    }
                case .calligraphy:
                    // .reed（芦苇笔）是 iOS 26+ 的墨水（版本 4），但 CI 用的 Xcode 16.4
                    // 自带 iOS 18 SDK，里面根本没有 .reed 这个符号——#available 救不了
                    // 不存在的符号，编译直接报错。先回退成钢笔，等 CI 升到 Xcode 26 再接
                    // 真芦苇笔（一行）。用户在 iOS 18 上，书法笔本来就不显示，不影响。
                    // （钢笔墨水本身也要 iOS 17+，所以这里仍要 #available 守着，iOS 16 回退圆珠笔。）
                    if #available(iOS 17.0, *) {
                        return PKInkingTool(.fountainPen, color: color, width: pen.width)
                    } else {
                        return PKInkingTool(.pen, color: color, width: pen.width)
                    }
                case .pencil: return PKInkingTool(.pencil, color: color, width: pen.width)
                case .highlighter: return PKInkingTool(.marker, color: color, width: pen.width)
                case .marker: return PKInkingTool(.marker, color: color, width: pen.width)
                case .crayon:
                    // .crayon 是 iOS 17+ 的墨水，iOS 16 回退铅笔
                    if #available(iOS 17.0, *) {
                        return PKInkingTool(.crayon, color: color, width: pen.width)
                    } else {
                        return PKInkingTool(.pencil, color: color, width: pen.width)
                    }
                case .watercolor:
                    // .watercolor 是 iOS 17+ 的墨水，iOS 16 回退记号笔
                    if #available(iOS 17.0, *) {
                        return PKInkingTool(.watercolor, color: color, width: pen.width)
                    } else {
                        return PKInkingTool(.marker, color: color, width: pen.width)
                    }
                default: return PKInkingTool(.pen, color: color, width: pen.width)
                }
            case .eraser:
                switch settings.eraser.mode {
                case .stroke: return PKEraserTool(.vector)
                case .pixel: return PKEraserTool(.bitmap)
                case .lasso: return PKLassoTool()
                }
            case .lasso:
                return PKLassoTool()
            }
        }

        deinit {
            // 画布销毁时丢弃未落盘的防抖保存（取消操作靠它丢弃最近 1s 内的笔触）
            saveWorkItem?.cancel()
        }

        func attach(canvas: PKCanvasView, cardId: String, token: Int, width: CGFloat) {
            self.canvas = canvas
            load(canvas: canvas, cardId: cardId, token: token, width: width)
        }

        func sync(canvas: PKCanvasView, cardId: String, token: Int, width: CGFloat) {
            // 工具配置真换了才赋值；每来一次 SwiftUI 更新就重建 PKInkingTool 赋值，
            // 会把正在画的笔画打断（v2.3.1）。
            let config = currentConfig()
            if appliedConfig != config {
                canvas.tool = pkTool()
                appliedConfig = config
            }
            if cardId != loadedCardId || token != loadedToken {
                load(canvas: canvas, cardId: cardId, token: token, width: width)
            } else if width > 0, abs(width - currentWidth) > 0.5, !canvas.drawing.strokes.isEmpty {
                // 排版宽度变了（旋转），按比例缩放当前墨迹
                let ratio = width / currentWidth
                canvas.drawing = canvas.drawing.transformed(using: CGAffineTransform(scaleX: ratio, y: ratio))
                currentWidth = width
                scheduleSave()
            }
        }

        private func load(canvas: PKCanvasView, cardId: String, token: Int, width: CGFloat) {
            saveWorkItem?.cancel()
            loadedCardId = cardId
            loadedToken = token
            currentWidth = width
            canvas.drawing = store.loadDrawing(cardId: cardId, width: width) ?? PKDrawing()
        }

        /// 立即落盘（点“完成”时调）
        // MARK: 手指滚卡（v2.5.0 定稿）：画布上的手指专用平移手势，直接驱动卡片滚动视图

        private var fingerPan: UIPanGestureRecognizer?
        private var penActive = false
        private weak var fingerScrollTarget: UIScrollView?
        private var panStartOffsetY: CGFloat = 0
        private var panStartTouchY: CGFloat = 0

        func installFingerScroll(on canvas: PKCanvasView) {
            guard fingerPan == nil else { return }
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleFingerScrollPan(_:)))
            // 只认手指型触摸（.direct）：笔的触摸（.pencil/.stylus）不触发滚卡
            pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            pan.delegate = self
            pan.cancelsTouchesInView = false
            canvas.addGestureRecognizer(pan)
            fingerPan = pan
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === fingerPan { return !penActive }
            return true
        }
        /// 手势方向锁定：起手 24pt 内定方向——竖向滚卡、横向翻卡（v2.5.1）。
        /// 横滑翻卡走手势自己回调翻页器：画布盖住卡片时，翻页器的 SwiftUI 拖动
        /// 认不到落在画布上的触摸（两轮自测实证），必须由画布上的手势代办。
        private var panStartPoint: CGPoint = .zero
        private var panAxisVertical: Bool? = nil

        @objc private func handleFingerScrollPan(_ gr: UIPanGestureRecognizer) {
            let loc = gr.location(in: nil)
            switch gr.state {
            case .began:
                panStartPoint = loc
                panAxisVertical = nil
            case .changed:
                if panAxisVertical == nil {
                    let dx = loc.x - panStartPoint.x
                    let dy = loc.y - panStartPoint.y
                    guard max(abs(dx), abs(dy)) > 24 else { return }
                    panAxisVertical = abs(dy) >= abs(dx)
                    if panAxisVertical == true {
                        guard let canvas = gr.view as? PKCanvasView,
                              let sv = findCardScrollView(from: canvas, windowPoint: loc) else {
                            panAxisVertical = nil
                            return
                        }
                        fingerScrollTarget = sv
                        panStartOffsetY = sv.contentOffset.y
                        panStartTouchY = loc.y
                        // 卡片滚动视图若是画布的祖先，它自己的平移手势也会认这个触摸，先关掉防抢
                        sv.panGestureRecognizer.isEnabled = false
                    }
                }
                if panAxisVertical == true, let sv = fingerScrollTarget {
                    let dy = panStartTouchY - loc.y
                    sv.contentOffset.y = min(max(panStartOffsetY + dy, 0), maxOffsetY(of: sv))
                }
            case .ended, .cancelled, .failed:
                if let sv = fingerScrollTarget {
                    sv.panGestureRecognizer.isEnabled = true
                    let v = gr.velocity(in: nil).y
                    if gr.state == .ended, abs(v) > 60 {
                        // 甩动惯性：按速度往前投影一小段再动画过去，松手不死停
                        let target = min(max(sv.contentOffset.y - v * 0.22, 0), maxOffsetY(of: sv))
                        UIView.animate(withDuration: 0.3, delay: 0,
                                       options: [.curveEaseOut, .allowUserInteraction]) {
                            sv.contentOffset.y = target
                        }
                    }
                } else if gr.state == .ended, panAxisVertical == false {
                    // 横滑翻卡：左滑下一张、右滑上一张，阈值 60pt 防误触
                    let dx = loc.x - panStartPoint.x
                    if abs(dx) > 60 { handle.onSwipeFlip?(dx < 0) }
                }
                fingerScrollTarget = nil
                panAxisVertical = nil
            default:
                break
            }
        }

        private func maxOffsetY(of sv: UIScrollView) -> CGFloat {
            max(0, sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom)
        }

        /// 卡片滚动视图：从画布往上爬祖先，取最近一层子树里“框得住触摸点”的
        /// 最大滚动视图（排除画布自己和它的子视图）。
        /// v2.7.1：不再搜整个窗口——三个标签页保活后，别的页面的全屏列表
        /// （如「我的」的表单）面积更大、又框得住触摸点，会被误认成卡片滚动视图，
        /// 手指滚卡就滚到隐藏页面上去了。卡片滚动视图和画布同在翻页器子树里，
        /// 爬几层祖先必能找到。
        private func findCardScrollView(from canvas: PKCanvasView, windowPoint: CGPoint) -> UIScrollView? {
            guard let window = canvas.window else { return nil }
            func largestIn(_ root: UIView) -> UIScrollView? {
                var best: UIScrollView?
                var bestArea: CGFloat = 0
                func visit(_ view: UIView) {
                    for sub in view.subviews {
                        if let sv = sub as? UIScrollView, sv !== canvas, !sv.isDescendant(of: canvas) {
                            let f = sv.convert(sv.bounds, to: window)
                            if f.contains(windowPoint), f.width * f.height > bestArea {
                                best = sv
                                bestArea = f.width * f.height
                            }
                        }
                        visit(sub)
                    }
                }
                visit(root)
                return best
            }
            var ancestor: UIView? = canvas.superview
            for _ in 0..<10 {
                guard let node = ancestor else { break }
                if let found = largestIn(node) { return found }
                ancestor = node.superview
            }
            return largestIn(window)
        }

        func flush() {
            handle.isDrawing = false
            saveWorkItem?.cancel()
            saveNow()
        }

        /// 清除整页墨迹（可撤销；覆盖层由工具条另外清）
        func clearPage() {
            guard let canvas else { return }
            let old = canvas.drawing
            guard !old.strokes.isEmpty else { return }
            registerDrawingUndo(from: old, to: PKDrawing())
            canvas.drawing = PKDrawing()
            handle.inkLastChange = Date()
            scheduleSave()
            handle.refresh()
        }

        private func scheduleSave() {
            saveWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in self?.saveNow() }
            saveWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: item)
        }

        private func saveNow() {
            guard let canvas, let cardId = loadedCardId else { return }
            store.saveDrawing(canvas.drawing, cardId: cardId, width: currentWidth)
        }

        // MARK: 手动撤销注册（直接改 canvas.drawing 不进 undo 栈，须自己记一步）

        private func registerDrawingUndo(from old: PKDrawing, to new: PKDrawing) {
            guard let canvas, let um = canvas.undoManager else { return }
            um.registerUndo(withTarget: self) { target in
                target.restoreDrawing(old, redo: new)
            }
            um.setActionName("标注")
        }

        private func restoreDrawing(_ drawing: PKDrawing, redo: PKDrawing) {
            guard let canvas else { return }
            canvas.drawing = drawing
            canvas.undoManager?.registerUndo(withTarget: self) { target in
                target.restoreDrawing(redo, redo: drawing)
            }
            handle.inkLastChange = Date()
            scheduleSave()
            handle.refresh()
        }

        // MARK: PKCanvasViewDelegate（落笔路径上只排队保存，不碰 SwiftUI 状态）

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            // v2.3.1：这里绝不直接调 handle.objectWillChange.send()——每来一个笔点就让整页
            // 重渲染、updateUIView 重设工具，笔画会被打断。只排队防抖保存 + 防抖刷新。
            // v2.4.3 补：canvasViewDidEndUsingTool 在合成拖动下未必触发，笔画数钩子读不到；
            // 防抖刷新在落笔停 0.8s 后才调 refresh()，收笔后必触发，落笔中途因笔点不断重置不会触发。
            scheduleSave()
            scheduleRefresh()
        }

        private var refreshWorkItem: DispatchWorkItem?

        private func scheduleRefresh() {
            refreshWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in self?.handle.refresh() }
            refreshWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            strokeStartDrawing = canvasView.drawing
            // 笔已落下：手指滚卡手势不得再起；正在滚的立刻取消（防手掌滑动干扰书写）
            penActive = true
            if let pan = fingerPan, pan.state == .began || pan.state == .changed {
                pan.isEnabled = false
                pan.isEnabled = true
            }
            // v2.5.1 落笔门闩：标注态横滑翻页靠它防笔划误触
            handle.isDrawing = true
            handle.strokeSerial += 1
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            penActive = false
            handle.isDrawing = false
            postProcessLastStrokeIfNeeded(canvas: canvasView)
            scheduleSave()
            handle.refresh()
        }

        // MARK: UIPencilInteractionDelegate（双击笔）
        //
        // 双击笔是 Apple Pencil 2 / Pro 的硬件手势，系统设置（设置 > Apple Pencil >
        // “双击”）决定双击干什么，默认是“在当前工具与橡皮之间切换”。App 必须自己接
        // UIPencilInteraction 并读 UIPencilInteraction.preferredTapAction，否则双击没反应。
        // 这个画布只在详情页点了“编辑”才挂出来，阅读态没有画布，所以只在标注态生效。
        @available(iOS 17.5, *)
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
            switch UIPencilInteraction.preferredTapAction {
            case .switchEraser:
                settingsStore.toggleEraser()
            case .switchPrevious:
                settingsStore.switchToPreviousTool()
            default:
                // 调色板那几项 App 里没有对应物，什么也不做
                break
            }
        }

        // MARK: 直线绘制 / 稳定性（收笔后重建最后一笔；落笔时原样）

        private func postProcessLastStrokeIfNeeded(canvas: PKCanvasView) {
            let tool = settingsStore.currentTool
            guard tool.isInk else { return }
            let pen = settingsStore.currentPen
            guard pen.straighten || pen.stability > 0 else { return }
            guard let snapshot = strokeStartDrawing,
                  canvas.drawing.strokes.count > snapshot.strokes.count,
                  let last = canvas.drawing.strokes.last else { return }
            var strokes = canvas.drawing.strokes
            var newLast: PKStroke?
            if pen.straighten, let straight = straightenedStroke(last) {
                newLast = straight
            } else if pen.stability > 0 {
                newLast = smoothedStroke(last, strength: pen.stability)
            }
            guard let replacement = newLast else { return }
            let oldDrawing = canvas.drawing
            strokes[strokes.count - 1] = replacement
            let newDrawing = PKDrawing(strokes: strokes)
            registerDrawingUndo(from: oldDrawing, to: newDrawing)
            canvas.drawing = newDrawing
            handle.inkLastChange = Date()
        }

        /// 直线：首尾连线，最大偏离 < max(6pt, 长度 8%) 且长度 > 30pt 才拉直
        private func straightenedStroke(_ stroke: PKStroke) -> PKStroke? {
            let pts = Array(stroke.path.interpolatedPoints(by: .distance(2)))
            guard pts.count >= 2 else { return nil }
            let first = pts[0], last = pts[pts.count - 1]
            let dx = last.location.x - first.location.x
            let dy = last.location.y - first.location.y
            let len = hypot(dx, dy)
            guard len > 30 else { return nil }
            var maxDev: CGFloat = 0
            for p in pts {
                let dev = abs(dy * p.location.x - dx * p.location.y
                              + last.location.x * first.location.y
                              - last.location.y * first.location.x) / len
                maxDev = max(maxDev, dev)
            }
            guard maxDev < max(6, len * 0.08) else { return nil }
            // PKStrokePoint.size 是 CGSize（宽高分开），取平均宽高
            let avgSize = CGSize(width: pts.map { $0.size.width }.reduce(0, +) / CGFloat(pts.count),
                                 height: pts.map { $0.size.height }.reduce(0, +) / CGFloat(pts.count))
            let p1 = PKStrokePoint(location: first.location, timeOffset: first.timeOffset,
                                   size: avgSize, opacity: first.opacity, force: first.force,
                                   azimuth: first.azimuth, altitude: first.altitude)
            let p2 = PKStrokePoint(location: last.location, timeOffset: last.timeOffset,
                                   size: avgSize, opacity: last.opacity, force: last.force,
                                   azimuth: last.azimuth, altitude: last.altitude)
            let path = PKStrokePath(controlPoints: [p1, p2], creationDate: Date())
            return PKStroke(ink: stroke.ink, path: path)
        }

        /// 稳定性：Chaikin 平滑（收笔后生效；强度 > 5 做两轮）。点数先下采样防爆。
        private func smoothedStroke(_ stroke: PKStroke, strength: Double) -> PKStroke? {
            var pts = Array(stroke.path.interpolatedPoints(by: .distance(3)))
            guard pts.count >= 4 else { return nil }
            if pts.count > 300 {
                let step = Double(pts.count) / 300.0
                var sampled: [PKStrokePoint] = []
                var idx = 0.0
                while Int(idx) < pts.count {
                    sampled.append(pts[Int(idx)])
                    idx += step
                }
                pts = sampled
            }
            var smoothed = pts
            let iterations = strength > 5 ? 2 : 1
            for _ in 0..<iterations { smoothed = chaikin(smoothed) }
            let path = PKStrokePath(controlPoints: smoothed, creationDate: Date())
            return PKStroke(ink: stroke.ink, path: path)
        }

        private func chaikin(_ points: [PKStrokePoint]) -> [PKStrokePoint] {
            guard points.count >= 3 else { return points }
            var out: [PKStrokePoint] = [points[0]]
            for i in 0..<(points.count - 1) {
                let p = points[i], q = points[i + 1]
                out.append(lerpStrokePoint(p, q, 0.25))
                out.append(lerpStrokePoint(p, q, 0.75))
            }
            out.append(points[points.count - 1])
            return out
        }

        private func lerpStrokePoint(_ a: PKStrokePoint, _ b: PKStrokePoint, _ t: CGFloat) -> PKStrokePoint {
            PKStrokePoint(
                location: CGPoint(x: a.location.x + (b.location.x - a.location.x) * t,
                                  y: a.location.y + (b.location.y - a.location.y) * t),
                timeOffset: a.timeOffset + (b.timeOffset - a.timeOffset) * t,
                size: CGSize(width: a.size.width + (b.size.width - a.size.width) * t,
                                  height: a.size.height + (b.size.height - a.size.height) * t),
                opacity: a.opacity + (b.opacity - a.opacity) * t,
                force: a.force + (b.force - a.force) * t,
                azimuth: a.azimuth + (b.azimuth - a.azimuth) * t,
                altitude: a.altitude + (b.altitude - a.altitude) * t)
        }

        // MARK: 自定义擦除（仅擦荧光笔 / 压感橡皮 / 擦除胶带；系统橡皮做不了这三项）

        func beginCustomErase() {
            eraseSnapshot = canvas?.drawing
            if settingsStore.settings.eraser.erasesOverlay {
                overlayState?.beginEdit()
            }
        }

        func applyCustomErase(circles: [EraseCircle], options: EraseOptions) {
            guard let canvas, !circles.isEmpty else { return }
            var kept: [PKStroke] = []
            kept.reserveCapacity(canvas.drawing.strokes.count)
            var changed = false
            for stroke in canvas.drawing.strokes {
                if options.onlyHighlighter && !isHighlighterStroke(stroke) {
                    kept.append(stroke)
                    continue
                }
                if options.pixelMode {
                    let (pieces, erased) = splitStroke(stroke, erasing: circles)
                    if erased { changed = true }
                    kept.append(contentsOf: pieces)
                } else {
                    if strokeIntersectsCircles(stroke, circles: circles) {
                        changed = true
                    } else {
                        kept.append(stroke)
                    }
                }
            }
            if changed {
                canvas.drawing = PKDrawing(strokes: kept)
                scheduleSave()
            }
            if options.erasesOverlay, let overlay = overlayState {
                let doomed = overlay.items.filter { item in
                    circles.contains { circleIntersectsRect($0, item.frame.insetBy(dx: -6, dy: -6)) }
                }
                if !doomed.isEmpty {
                    overlay.removeSilently(ids: Set(doomed.map { $0.id }))
                }
            }
        }

        func endCustomErase() {
            guard let canvas, let snapshot = eraseSnapshot else { return }
            eraseSnapshot = nil
            let final = canvas.drawing
            if final.dataRepresentation() != snapshot.dataRepresentation() {
                registerDrawingUndo(from: snapshot, to: final)
            }
            handle.inkLastChange = Date()
            handle.refresh()
            scheduleSave()
        }

        /// 荧光笔 = 记号笔墨水 + 半透明（浓度 < 0.8）。见文件头：墨迹里没有“哪支笔写的”，
        /// 只能按墨水特征猜，记号笔调得很淡 / 荧光笔拉到 100% 时会认错。
        private func isHighlighterStroke(_ stroke: PKStroke) -> Bool {
            guard stroke.ink.inkType == .marker else { return false }
            var alpha: CGFloat = 1
            stroke.ink.color.getRed(nil, green: nil, blue: nil, alpha: &alpha)
            return alpha < 0.8
        }

        private func strokeIntersectsCircles(_ stroke: PKStroke, circles: [EraseCircle]) -> Bool {
            let bounds = stroke.renderBounds
            var anyBBox = false
            for c in circles {
                if bounds.intersects(CGRect(x: c.center.x - c.radius, y: c.center.y - c.radius,
                                            width: c.radius * 2, height: c.radius * 2)) {
                    anyBBox = true
                    break
                }
            }
            guard anyBBox else { return false }
            let pts = Array(stroke.path.interpolatedPoints(by: .distance(3)))
            for p in pts {
                for c in circles where hypot(p.location.x - c.center.x, p.location.y - c.center.y) <= c.radius {
                    return true
                }
            }
            return false
        }

        /// 精确擦：把笔画按擦除圆切分，剩下的每段重建成独立笔画；整段被擦掉就消失
        private func splitStroke(_ stroke: PKStroke, erasing circles: [EraseCircle]) -> (pieces: [PKStroke], erased: Bool) {
            let pts = Array(stroke.path.interpolatedPoints(by: .distance(2)))
            guard !pts.isEmpty else { return ([stroke], false) }
            var erased = false
            var runs: [[PKStrokePoint]] = []
            var current: [PKStrokePoint] = []
            for p in pts {
                let hit = circles.contains { hypot(p.location.x - $0.center.x, p.location.y - $0.center.y) <= $0.radius }
                if hit {
                    erased = true
                    if current.count >= 2 { runs.append(current) }
                    current = []
                } else {
                    current.append(p)
                }
            }
            if current.count >= 2 { runs.append(current) }
            guard erased else { return ([stroke], false) }
            let pieces = runs.map { run in
                PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: run, creationDate: Date()))
            }
            return (pieces, true)
        }

        private func circleIntersectsRect(_ c: EraseCircle, _ r: CGRect) -> Bool {
            let closestX = min(max(c.center.x, r.minX), r.maxX)
            let closestY = min(max(c.center.y, r.minY), r.maxY)
            return hypot(c.center.x - closestX, c.center.y - closestY) <= c.radius
        }
    }
}

// MARK: - 自定义擦除触摸拦截层（只在“仅擦荧光笔 / 压感橡皮 / 擦除胶带”其一开时挂载）
//
// 平时不挂载，画布自己接系统橡皮；挂载时它盖在画布上吃触摸，画布收不到。
// 双指滚动：第二根手指落下时停止擦除并放行（ScrollView 的手势在祖先层仍能收到触摸）。

struct EraseInterceptorView: UIViewRepresentable {
    let handle: PencilCanvasHandle
    let options: EraseOptions
    let size: CGSize

    func makeUIView(context: Context) -> EraseView {
        let v = EraseView()
        v.backgroundColor = .clear
        v.handle = handle
        v.options = options
        return v
    }

    func updateUIView(_ uiView: EraseView, context: Context) {
        uiView.handle = handle
        uiView.options = options
    }

    final class EraseView: UIView {
        var handle: PencilCanvasHandle?
        var options = EraseOptions()
        private var lastPoint: CGPoint?
        private var activeTouches = 0
        private var erasing = false

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            activeTouches += touches.count
            if activeTouches > 1 {
                // 双指：停擦，放行滚动
                if erasing { handle?.endCustomErase(); erasing = false }
                lastPoint = nil
                return
            }
            guard let t = touches.first else { return }
            handle?.beginCustomErase()
            erasing = true
            lastPoint = t.location(in: self)
            apply(t)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard erasing, let t = touches.first else { return }
            apply(t)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            activeTouches = max(0, activeTouches - touches.count)
            guard erasing else { return }
            erasing = false
            lastPoint = nil
            handle?.endCustomErase()
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            activeTouches = max(0, activeTouches - touches.count)
            guard erasing else { return }
            erasing = false
            lastPoint = nil
            handle?.endCustomErase()
        }

        private func apply(_ t: UITouch) {
            let p = t.location(in: self)
            let force: CGFloat
            if t.type == .pencil {
                force = min(1, max(0, t.force / max(t.maximumPossibleForce, 0.001)))
            } else {
                force = 0.5 // 手指没有笔力，按中间值
            }
            let radius: CGFloat
            if options.pressureSensitive {
                radius = 6 + force * 26 * (0.5 + CGFloat(options.sensitivity))
            } else {
                radius = 12
            }
            var circles: [EraseCircle] = []
            if let last = lastPoint {
                let dist = hypot(p.x - last.x, p.y - last.y)
                let step = max(radius / 2, 1)
                let n = max(1, Int(dist / step))
                for i in 0...n {
                    let tt = CGFloat(i) / CGFloat(n)
                    circles.append(EraseCircle(
                        center: CGPoint(x: last.x + (p.x - last.x) * tt,
                                        y: last.y + (p.y - last.y) * tt),
                        radius: radius))
                }
            } else {
                circles.append(EraseCircle(center: p, radius: radius))
            }
            lastPoint = p
            handle?.customErase(circles: circles, options: options)
        }
    }
}

// MARK: - 自定义竖排工具条（照片同款；只在标注模式出现，可拖到上下左右四边）
//
// 点工具 = 选中；同一工具再点一下（或长按）= 弹该工具的设置面板（GoodNotes 式 popover）。
// “+”是插入（文本框/形状/图片），“···”是已移除工具的恢复 + 全部重置。

/// 工具条停靠边（位置存本机，下次打开还在）
enum ToolbarEdge: String {
    case top, bottom, leading, trailing
}

struct AnnotationToolbarView: View {
    @ObservedObject var settings: AnnotationSettingsStore
    @ObservedObject var overlayState: AnnotationOverlayState
    @ObservedObject var handle: PencilCanvasHandle
    let containerSize: CGSize

    @AppStorage("annotation.toolbarEdge") private var edgeRaw: String = ToolbarEdge.trailing.rawValue
    @AppStorage("annotation.toolbarAlong") private var along: Double = 0.5
    @GestureState private var dragOffset: CGSize = .zero
    /// 拖动起点中心（v2.4.3：拖动时位置 = 起点 + 手指位移，不再用 center + dragOffset；
    /// 旧写法拖动中途 center 会因 edge/along 变化而跳变，位置也不夹取，拖出屏外就“消失”了）
    @State private var dragStartCenter: CGPoint?
    @State private var settingsTool: AnnotationTool?
    @State private var showInsertMenu = false
    @State private var showMoreMenu = false

    /// v2.4.5：条厚 48→40（用户要求再缩小；按钮 36→32、图标 18→16、色点 24→20）
    private static let thickness: CGFloat = 40

    private var edge: ToolbarEdge { ToolbarEdge(rawValue: edgeRaw) ?? .trailing }
    private var isVertical: Bool { edge == .leading || edge == .trailing }

    /// 工具条格数与格长：每个按钮占一格（正常 32）。内容长 = 固定开销 29
    ///（把手 4 + 分隔线 3 + padding 16 + 间距里固定那部分）+ 每格 (格长 + 2 间距)。
    /// 格数 = 笔数 + 色点 6 + 撤销/重做/插入/更多 4 + 调色盘（笔类时 1）。
    private var slotCount: CGFloat {
        CGFloat(settings.visibleTools.count) + 10 + (settings.currentTool.isInk ? 1 : 0)
    }

    /// 格长：可用长度（容器沿条方向 - 16）装得下就 32；装不下整体等比缩小（下限 24），
    /// 保证内容永不溢出胶囊。v2.5.0 调色盘常驻后内容约 777，在 11 寸模拟器上
    ///（可用长约 744）溢出，顶上的细线笔被挤到导航栏底下、点不到（CI 测试 ⑤ 两轮抓到；
    /// 第一轮只抬长度上限没用，可用长才是真约束）。用户 12.9 寸 iPad 可用长 1000+，恒 32。
    private var slot: CGFloat {
        let available = (isVertical ? containerSize.height : containerSize.width) - 16
        let fit = (available - 29 - 2 * slotCount) / slotCount
        return min(32, max(24, fit))
    }

    /// 工具条长度（v2.4.5：按内容贴合，不再固定 720）
    private var length: CGFloat {
        let content = 29 + slotCount * (slot + 2)
        let along = isVertical ? containerSize.height : containerSize.width
        return max(200, min(along - 16, content))
    }

    private var center: CGPoint {
        let halfT: CGFloat = Self.thickness / 2
        let margin: CGFloat = 8
        let halfL: CGFloat = length / 2
        let w = containerSize.width, h = containerSize.height
        func alongPoint(_ length: CGFloat) -> CGFloat {
            let lo = min(halfL, length / 2)
            let hi = max(length - halfL, length / 2)
            return min(max(CGFloat(along) * length, lo), hi)
        }
        switch edge {
        case .leading: return CGPoint(x: halfT + margin, y: alongPoint(h))
        case .trailing: return CGPoint(x: w - halfT - margin, y: alongPoint(h))
        case .top: return CGPoint(x: alongPoint(w), y: halfT + margin)
        case .bottom: return CGPoint(x: alongPoint(w), y: h - halfT - margin)
        }
    }

    /// 拖动中显示的中心（v2.4.3）：起点 + 手指位移，先夹到屏内（拖出屏外就“消失”的 bug 在此根治），
    /// 离边 48pt 内吸附到边上；不拖时就是停靠边算出来的 center
    private var displayedCenter: CGPoint {
        guard let start = dragStartCenter else { return center }
        let p = CGPoint(x: start.x + dragOffset.width, y: start.y + dragOffset.height)
        return snappedCenter(for: p) ?? clampedCenter(p)
    }

    /// 把中心夹到容器内（工具条半宽/半厚留边），保证任何时候都在屏内、不会消失
    private func clampedCenter(_ p: CGPoint) -> CGPoint {
        let w = containerSize.width, h = containerSize.height
        let m: CGFloat = Self.thickness / 2 + 8
        let halfL = length / 2
        if isVertical {
            return CGPoint(x: min(max(p.x, m), w - m),
                           y: min(max(p.y, halfL), h - halfL))
        }
        return CGPoint(x: min(max(p.x, halfL), w - halfL),
                       y: min(max(p.y, m), h - m))
    }

    /// 离边 48pt 内吸附到边上（v2.4.3：移动碰到边框时边框会吸附）；离边远返回 nil，不吸附
    private func snappedCenter(for p: CGPoint) -> CGPoint? {
        let w = containerSize.width, h = containerSize.height
        let t: CGFloat = 48
        let m: CGFloat = Self.thickness / 2 + 8
        let halfL = length / 2
        if p.x < t {
            return CGPoint(x: m, y: min(max(p.y, halfL), h - halfL))
        }
        if p.x > w - t {
            return CGPoint(x: w - m, y: min(max(p.y, halfL), h - halfL))
        }
        if p.y < t {
            return CGPoint(x: min(max(p.x, halfL), w - halfL), y: m)
        }
        if p.y > h - t {
            return CGPoint(x: min(max(p.x, halfL), w - halfL), y: h - m)
        }
        return nil
    }

    var body: some View {
        ZStack {
            // 面板开着时：点外面空白处关面板。这层只在面板打开时挂，平时不挡画布。
            if panelOpen {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { closePanels() }
                panelView
                    .position(panelCenter)
            }
            // 测试钩子：UI 测试读笔画数，确认落笔真的出了墨（平时看不见）
            Text("\(handle.strokeCount)")
                .font(.system(size: 1))
                .opacity(0)
                .accessibilityIdentifier("annotation.strokeCount")
            Group {
                if isVertical {
                    VStack(spacing: 2) { toolbarContent }
                } else {
                    HStack(spacing: 2) { toolbarContent }
                }
            }
            .padding(8)
            .frame(width: isVertical ? Self.thickness : length,
                   height: isVertical ? length : Self.thickness)
            .background(AppTheme.cardBackground)
            .cornerRadius(20)
            .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 2)
            // 测试钩子：UI 测试直接断言工具条整体在屏内（不只看某个按钮）
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("annotation.toolbar")
            .position(displayedCenter)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        // 第一次变化时记下拖动起点中心；拖工具条换边时先把面板关了，免得面板留在原地。
                        // 注意：只有真的拖动了（位移 > 10pt）才关——点按钮时手指那点微动
                        // 也会触发 onChanged，立刻关面板会把刚点的“插入”菜单秒关掉。
                        if dragStartCenter == nil { dragStartCenter = center }
                        if panelOpen && hypot(value.translation.width, value.translation.height) > 10 {
                            closePanels()
                        }
                    }
                    .updating($dragOffset) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        // 用 onEnded 自带的最终位移（不依赖 dragOffset：GestureState 在手势结束时复位，
                        // 时序不保证，用它算最终位置可能读到 0、工具条弹回原位）
                        let start = dragStartCenter ?? center
                        let p = CGPoint(x: start.x + value.translation.width,
                                        y: start.y + value.translation.height)
                        snap(to: snappedCenter(for: p) ?? clampedCenter(p))
                        dragStartCenter = nil
                    }
            )
        }
        .frame(width: containerSize.width, height: containerSize.height)
    }

    /// 任一面板是否开着
    private var panelOpen: Bool { settingsTool != nil || showInsertMenu || showMoreMenu }

    private func closePanels() {
        settingsTool = nil
        showInsertMenu = false
        showMoreMenu = false
    }

    /// 自定义悬浮面板（v2.4.1：系统 popover 锚点取工具条布局帧，会跑到页面上方被顶边裁掉，
    /// 所以改成按工具条当前停靠边贴着放——下边停靠放上方、上边停靠放下方、左右停靠放旁边）。
    @ViewBuilder
    private var panelView: some View {
        Group {
            if let tool = settingsTool {
                if tool == .eraser {
                    EraserSettingsPanel(settings: settings, overlayState: overlayState, handle: handle, onClose: closePanels)
                } else {
                    PenSettingsPanel(tool: tool, settings: settings, onClose: closePanels)
                }
            } else if showInsertMenu {
                insertMenu
            } else if showMoreMenu {
                moreMenu
            }
        }
        .frame(width: panelWidth, height: panelHeight)
        .background(AppTheme.cardBackground)
        .cornerRadius(16)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.2), radius: 12, x: 0, y: 4)
    }

    private var panelWidth: CGFloat { min(380, containerSize.width - 16) }

    /// 设置面板固定高（Form 内部自己滚）；插入/更多菜单按内容自适应
    private var panelHeight: CGFloat? {
        settingsTool != nil ? min(540, containerSize.height - 150) : nil
    }

    private var panelCenter: CGPoint {
        let w = containerSize.width, h = containerSize.height
        let halfT: CGFloat = Self.thickness / 2
        let margin: CGFloat = 8
        let ph = panelHeight ?? 300
        let pw = panelWidth
        let cx = min(max(center.x, pw / 2 + 8), w - pw / 2 - 8)
        let cy = min(max(center.y, ph / 2 + 8), h - ph / 2 - 8)
        switch edge {
        case .bottom:
            // 工具条在下边：面板贴在工具条上方（再夹不进就顶到屏顶留 8pt）
            return CGPoint(x: cx, y: max(ph / 2 + 8, center.y - halfT - margin - ph / 2))
        case .top:
            return CGPoint(x: cx, y: min(h - ph / 2 - 8, center.y + halfT + margin + ph / 2))
        case .leading:
            return CGPoint(x: min(w - pw / 2 - 8, center.x + halfT + margin + pw / 2), y: cy)
        case .trailing:
            return CGPoint(x: max(pw / 2 + 8, center.x - halfT - margin - pw / 2), y: cy)
        }
    }

    private func snap(to point: CGPoint) {
        let w = containerSize.width, h = containerSize.height
        let dLeft = point.x, dRight = w - point.x, dTop = point.y, dBottom = h - point.y
        let minD = min(dLeft, dRight, dTop, dBottom)
        withAnimation(.easeOut(duration: 0.2)) {
            if minD == dLeft {
                edgeRaw = ToolbarEdge.leading.rawValue
                along = clamp(point.y / h)
            } else if minD == dRight {
                edgeRaw = ToolbarEdge.trailing.rawValue
                along = clamp(point.y / h)
            } else if minD == dTop {
                edgeRaw = ToolbarEdge.top.rawValue
                along = clamp(point.x / w)
            } else {
                edgeRaw = ToolbarEdge.bottom.rawValue
                along = clamp(point.x / w)
            }
        }
    }

    private func clamp(_ v: CGFloat) -> Double {
        Double(min(max(v, 0.08), 0.92))
    }

    @ViewBuilder
    private var toolbarContent: some View {
        // 拖动把手（v2.4.3：工具条可以拖动换边，给个把手让人一眼看出能拖；UI 提升的一部分）
        Capsule()
            .fill(Color.secondary.opacity(0.5))
            .frame(width: isVertical ? 20 : 4, height: isVertical ? 4 : 20)
            // 测试钩子：UI 测试从把手拖工具条（把手就是给人拖的，比从按钮拖稳）
            .accessibilityLabel("拖动把手")
            .accessibilityIdentifier("annotation.toolbarHandle")
        ForEach(settings.visibleTools) { t in
            toolButton(t)
        }
        Divider()
        ForEach(AnnotationColor.allCases) { c in
            colorDot(c)
        }
        // 调色盘入口（v2.5.0）：以前只在当前色已是自定义色时才冒出来，平时根本找不到；
        // 用户要求不管哪支笔颜色都要有调色盘，所以笔类工具常驻显示，
        // 点开是设置面板、颜色区已挪到面板最顶部。
        if settings.currentTool.isInk {
            customColorDot
        }
        Divider()
        Button(action: { handle.undoCombined() }) {
            Image(systemName: "arrow.uturn.backward")
                .appFont(14, .semibold)
                .foregroundColor(handle.canUndoCombined ? .primary : AppTheme.secondaryText)
                .frame(width: slot, height: slot)
        }
        .buttonStyle(.plain)
        .disabled(!handle.canUndoCombined)
        .opacity(handle.canUndoCombined ? 1 : 0.35)
        Button(action: { handle.redoCombined() }) {
            Image(systemName: "arrow.uturn.forward")
                .appFont(14, .semibold)
                .foregroundColor(handle.canRedoCombined ? .primary : AppTheme.secondaryText)
                .frame(width: slot, height: slot)
        }
        .buttonStyle(.plain)
        .disabled(!handle.canRedoCombined)
        .opacity(handle.canRedoCombined ? 1 : 0.35)
        Divider()
        Button(action: { showInsertMenu = true }) {
            Image(systemName: "plus")
                .appFont(14, .semibold)
                .foregroundColor(.primary)
                .frame(width: slot, height: slot)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("插入")
        Button(action: { showMoreMenu = true }) {
            Image(systemName: "ellipsis")
                .appFont(14, .semibold)
                .foregroundColor(.primary)
                .frame(width: slot, height: slot)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("更多")
    }

    private var customColorDot: some View {
        Button(action: { settingsTool = settings.currentTool }) {
            Circle()
                .fill(
                    AngularGradient(gradient: Gradient(colors: [.red, .yellow, .green, .blue, .purple, .red]),
                                    center: .center)
                )
                .frame(width: slot - 12, height: slot - 12)
                .overlay(
                    Circle()
                        .stroke(AppTheme.blue, lineWidth: 2)
                        .frame(width: slot - 6, height: slot - 6)
                )
                .frame(width: slot, height: slot)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("调色盘")
    }

    private func toolButton(_ t: AnnotationTool) -> some View {
        Button(action: {
            if settings.currentTool == t {
                // 套索没有设置面板，再点不弹
                if t != .lasso { settingsTool = t }
            } else {
                settings.currentTool = t
            }
        }) {
            Image(systemName: t.systemImage)
                .appFont(16, .semibold)
                .foregroundColor(settings.currentTool == t ? .white : .primary)
                .frame(width: slot, height: slot)
                .background(Circle().fill(settings.currentTool == t ? AppTheme.blue : Color.clear))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t.label)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
            if t != .lasso { settingsTool = t }
        })
    }

    private func colorDot(_ c: AnnotationColor) -> some View {
        let selected = settings.currentTool.isInk
            && settings.currentPen.colorHex.uppercased() == c.hexString.uppercased()
        return Button(action: {
            if !settings.currentTool.isInk {
                settings.currentTool = .pen
            }
            settings.updatePen(settings.currentTool) { $0.colorHex = c.hexString }
        }) {
            Circle()
                .fill(c.color)
                .frame(width: slot - 12, height: slot - 12)
                .overlay(
                    Circle()
                        .stroke(selected ? AppTheme.blue : Color.clear, lineWidth: 2)
                        .frame(width: slot - 6, height: slot - 6)
                )
                .frame(width: slot, height: slot)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(c.id)
    }

    private var insertMenu: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("插入").appFont(13, .semibold).foregroundColor(AppTheme.secondaryText)
                .padding(.bottom, 4)
            insertRow("文本框", "textbox") { overlayState.creation = .text }
            insertRow("矩形", "rectangle") { overlayState.creation = .shape(.rect) }
            insertRow("圆形", "circle") { overlayState.creation = .shape(.ellipse) }
            insertRow("三角形", "triangle") { overlayState.creation = .shape(.triangle) }
            insertRow("图片", "photo") { overlayState.creation = .image }
            Text("点一下放下，拖一下拉框")
                .appFont(12)
                .foregroundColor(AppTheme.secondaryText)
                .padding(.top, 6)
        }
        .padding(12)
        .frame(width: 200)
    }

    private func insertRow(_ label: String, _ image: String, action: @escaping () -> Void) -> some View {
        Button(action: {
            action()
            showInsertMenu = false
        }) {
            HStack(spacing: 10) {
                Image(systemName: image).appFont(15)
                Text(label).appFont(14)
                Spacer()
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 显式 label：label 是 Image + Text 的 HStack，不给的话 XCTest 按 label
        // 找“文本框”对不上（工具条按钮都有显式 label，所以找得到）。
        .accessibilityLabel(label)
    }

    private var moreMenu: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("已移除的工具").appFont(13, .semibold).foregroundColor(AppTheme.secondaryText)
            if settings.hiddenToolList.isEmpty {
                Text("没有已移除的工具").appFont(13).foregroundColor(AppTheme.secondaryText)
            } else {
                ForEach(settings.hiddenToolList) { t in
                    Button(action: { settings.unhide(tool: t) }) {
                        HStack(spacing: 8) {
                            Image(systemName: t.systemImage).appFont(14)
                            Text(t.label).appFont(14)
                            Spacer()
                            Image(systemName: "plus.circle").appFont(14).foregroundColor(AppTheme.blue)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Divider()
            Button("全部重置") {
                settings.resetAll()
                showMoreMenu = false
            }
            .appFont(14)
            .foregroundColor(.red)
        }
        .padding(12)
        .frame(width: 220)
    }
}

// MARK: - 笔设置面板（圆珠笔 / 铅笔 / 荧光笔 / 记号笔，同款结构）

struct PenSettingsPanel: View {
    let tool: AnnotationTool
    @ObservedObject var settings: AnnotationSettingsStore
    @Environment(\.dismiss) private var dismiss
    /// v2.4.1 自定义悬浮面板里没有 presentation 可 dismiss，关面板走这个
    var onClose: (() -> Void)? = nil

    private var pen: PenSettings { settings.settings.penSettings(for: tool) }

    /// 有 onClose 就走它（悬浮面板），没有就走系统 dismiss（旧 popover 兜底）
    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }

    var body: some View {
        NavigationStack {
            Form {
                // 颜色区放最顶部（v2.5.0）：每支笔打开面板先看到调色盘
                //（6 个常用色 + 自定义颜色取色器），不用往下翻才找得到。
                Section("颜色") {
                    colorGrid
                    ColorPicker("自定义颜色", selection: Binding(
                        get: { Color(hexString: pen.colorHex) },
                        set: { color in settings.updatePen(tool) { $0.colorHex = UIColor(color).hexString } }),
                        supportsOpacity: false)
                }
                Section {
                    widthRow
                    opacityRow
                    lineStyleRow
                    if tool == .pen || tool == .fineliner || tool == .fountainPen || tool == .marker || tool == .highlighter {
                        Toggle("直线绘制", isOn: Binding(
                            get: { pen.straighten },
                            set: { value in settings.updatePen(tool) { $0.straighten = value } }))
                    }
                    stabilityRow
                }
                Section {
                    Button("移除\(tool.settingsTitle)", role: .destructive) {
                        settings.hide(tool: tool)
                        close()
                    }
                }
            }
            .navigationTitle(tool.settingsTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("重置") { settings.reset(tool: tool) }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { close() }
                        .appFont(14, .semibold)
                        .foregroundColor(AppTheme.blue)
                }
            }
        }
    }

    private var widthRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("粗细")
                Spacer()
                Text(String(format: "%.1f", pen.width))
                    .appFont(14, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            }
            HStack(spacing: 12) {
                Stepper("", value: Binding(
                    get: { pen.width },
                    set: { value in settings.updatePen(tool) { $0.width = value } }),
                    in: tool.widthRange, step: tool == .highlighter ? 1 : 0.5)
                    .labelsHidden()
                Slider(value: Binding(
                    get: { pen.width },
                    set: { value in settings.updatePen(tool) { $0.width = value } }),
                    in: tool.widthRange)
            }
        }
    }

    private var opacityRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("浓度")
                Spacer()
                Text("\(Int(pen.opacity * 100))%")
                    .appFont(14, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            }
            Slider(value: Binding(
                get: { pen.opacity },
                set: { value in settings.updatePen(tool) { $0.opacity = value } }),
                in: 0.1...1, step: 0.05)
        }
    }

    private var lineStyleRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("线型")
            Picker("线型", selection: Binding(
                get: { pen.lineStyle },
                set: { value in settings.updatePen(tool) { $0.lineStyle = value } })) {
                ForEach(OverlayLineStyle.allCases, id: \.self) { style in
                    Text(style.label).tag(style)
                }
            }
            .pickerStyle(.segmented)
            if pen.lineStyle != .solid {
                Text("点线/虚线 PencilKit 不支持，走覆盖层自绘：画完可点选、拖动、删除，橡皮开“擦除胶带”时可擦。")
                    .appFont(12)
                    .foregroundColor(AppTheme.secondaryText)
            }
        }
    }

    private var stabilityRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("稳定性")
                Spacer()
                Text("\(Int(pen.stability))")
                    .appFont(14, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            }
            Slider(value: Binding(
                get: { pen.stability },
                set: { value in settings.updatePen(tool) { $0.stability = value } }),
                in: 0...10, step: 1)
            Text("收笔后按强度平滑笔画（0 = 关）。落笔时原样、抬笔后变平滑——系统没给实时平滑接口，这是最接近的做法。")
                .appFont(12)
                .foregroundColor(AppTheme.secondaryText)
        }
    }

    private var colorGrid: some View {
        HStack(spacing: 12) {
            ForEach(AnnotationColor.allCases) { c in
                Button(action: {
                    settings.updatePen(tool) { $0.colorHex = c.hexString }
                }) {
                    Circle()
                        .fill(c.color)
                        .frame(width: 30, height: 30)
                        .overlay(Circle().stroke(
                            pen.colorHex.uppercased() == c.hexString.uppercased() ? AppTheme.blue : Color.clear,
                            lineWidth: 2))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - 橡皮擦设置面板（照片同款：三档 + 开关 + 清除整页）

struct EraserSettingsPanel: View {
    @ObservedObject var settings: AnnotationSettingsStore
    @ObservedObject var overlayState: AnnotationOverlayState
    @ObservedObject var handle: PencilCanvasHandle
    @Environment(\.dismiss) private var dismiss
    /// v2.4.1 自定义悬浮面板里没有 presentation 可 dismiss，关面板走这个
    var onClose: (() -> Void)? = nil
    @State private var showClearConfirm = false

    private var eraser: EraserSettings { settings.settings.eraser }

    /// 有 onClose 就走它（悬浮面板），没有就走系统 dismiss（旧 popover 兜底）
    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        ForEach(EraserMode.allCases, id: \.self) { mode in
                            modeButton(mode)
                        }
                    }
                    if eraser.mode == .lasso {
                        Text("圈选 = 套索：圈住笔画后可拖动移动；点空白处或切工具取消选择。")
                            .appFont(12)
                            .foregroundColor(AppTheme.secondaryText)
                    }
                }
                Section {
                    Toggle("仅擦除荧光笔笔迹", isOn: Binding(
                        get: { eraser.onlyHighlighter },
                        set: { value in settings.updateEraser { $0.onlyHighlighter = value } }))
                    Toggle("擦除胶带", isOn: Binding(
                        get: { eraser.erasesOverlay },
                        set: { value in settings.updateEraser { $0.erasesOverlay = value } }))
                    if eraser.erasesOverlay {
                        Text("打开后橡皮也能删文本框、形状、图片那一层。")
                            .appFont(12)
                            .foregroundColor(AppTheme.secondaryText)
                    }
                    Toggle("压感橡皮", isOn: Binding(
                        get: { eraser.pressureSensitive },
                        set: { value in settings.updateEraser { $0.pressureSensitive = value } }))
                    if eraser.pressureSensitive {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("压力灵敏度")
                                Spacer()
                                Text("\(Int(eraser.sensitivity * 100))%")
                                    .appFont(14, .medium)
                                    .foregroundColor(AppTheme.secondaryText)
                            }
                            Slider(value: Binding(
                                get: { eraser.sensitivity },
                                set: { value in settings.updateEraser { $0.sensitivity = value } }),
                                in: 0...1, step: 0.05)
                            Text("系统没给压感橡皮接口：这是自研的自定义擦除，橡皮半径跟笔力走（笔越重擦得越宽）。")
                                .appFont(12)
                                .foregroundColor(AppTheme.secondaryText)
                        }
                    }
                }
                Section {
                    Button("清除整个页面内容", role: .destructive) {
                        showClearConfirm = true
                    }
                    .confirmationDialog("清除整页标注？", isPresented: $showClearConfirm) {
                        Button("清除", role: .destructive) {
                            handle.clearPage()
                            overlayState.clear()
                        }
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text("当前卡片的全部墨迹和覆盖层都会删除，可撤销。")
                    }
                }
                Section {
                    Button("移除橡皮擦", role: .destructive) {
                        settings.hide(tool: .eraser)
                        close()
                    }
                }
            }
            .navigationTitle("橡皮擦")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("重置") { settings.reset(tool: .eraser) }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { close() }
                        .appFont(14, .semibold)
                        .foregroundColor(AppTheme.blue)
                }
            }
        }
    }

    private func modeButton(_ mode: EraserMode) -> some View {
        let selected = eraser.mode == mode
        return Button(action: {
            settings.updateEraser { $0.mode = mode }
        }) {
            VStack(spacing: 4) {
                Image(systemName: mode.systemImage)
                    .appFont(18)
                Text(mode.label)
                    .appFont(12)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(selected ? AppTheme.blue.opacity(0.15) : Color.clear)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10)
                .stroke(selected ? AppTheme.blue : Color(.systemGray4), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
}
