import SwiftUI
import PencilKit
import UIKit

// MARK: - v2.4.0 覆盖层：文本框 / 形状 / 图片 / 虚线笔画
//
// 墨迹（PKDrawing）只管实线手写；覆盖层管照片 App 里那套“贴纸”东西：
// 打字文本框、矩形/圆形/三角形、插入图片、点线/虚线笔画（PencilKit 原生不支持虚线，
// 只能自绘，所以虚线也进这一层，不在墨迹层里）。
// 存 Documents/annotations/<cardId>.overlay.json，图片另存 annotations/images/；
// 宽度变化时按比例缩放（与墨迹同款做法）。阅读态也渲染（只读），不只在编辑页出现。

// MARK: 颜色 hex（设置面板自定义色、覆盖层颜色存 JSON 用）

extension UIColor {
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }

    convenience init?(hexString: String) {
        var s = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt64(s, radix: 16) else { return nil }
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255,
                  green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hexString: String, fallback: Color = .black) {
        if let ui = UIColor(hexString: hexString) {
            self.init(uiColor: ui)
        } else {
            self = fallback
        }
    }
}

// MARK: 模型

struct CodablePoint: Codable, Equatable {
    var x: CGFloat
    var y: CGFloat

    var cgPoint: CGPoint { CGPoint(x: x, y: y) }
    init(_ p: CGPoint) { x = p.x; y = p.y }
    init(x: CGFloat, y: CGFloat) { self.x = x; self.y = y }
}

enum OverlayItemKind: String, Codable {
    case text, shape, image, stroke
}

enum OverlayShapeKind: String, Codable, CaseIterable {
    case rect, ellipse, triangle

    var label: String {
        switch self {
        case .rect: return "矩形"
        case .ellipse: return "圆形"
        case .triangle: return "三角形"
        }
    }

    var systemImage: String {
        switch self {
        case .rect: return "rectangle"
        case .ellipse: return "circle"
        case .triangle: return "triangle"
        }
    }
}

enum OverlayLineStyle: String, Codable, CaseIterable {
    case solid, dotted, dashed

    var label: String {
        switch self {
        case .solid: return "实线"
        case .dotted: return "点线"
        case .dashed: return "虚线"
        }
    }

    /// SwiftUI 描边虚线参数（nil = 实线）
    var dash: [CGFloat]? {
        switch self {
        case .solid: return nil
        case .dotted: return [0.1, 9]
        case .dashed: return [12, 7]
        }
    }
}

struct OverlayItem: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var kind: OverlayItemKind
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat
    var text: String = ""
    var fontSize: CGFloat = 17
    var textColorHex: String = "#000000"
    var shapeKind: OverlayShapeKind = .rect
    var strokeColorHex: String = "#000000"
    var fillColorHex: String? = nil // nil = 无填充
    var lineWidth: CGFloat = 2
    var lineStyle: OverlayLineStyle = .solid
    var imageFile: String? = nil
    var points: [CodablePoint] = [] // stroke 用：相对 item 原点的点
    var opacity: CGFloat = 1

    var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }

    func scaled(by ratio: CGFloat) -> OverlayItem {
        var c = self
        c.x *= ratio; c.y *= ratio; c.width *= ratio; c.height *= ratio
        c.fontSize *= ratio; c.lineWidth *= ratio
        c.points = points.map { CodablePoint(x: $0.x * ratio, y: $0.y * ratio) }
        return c
    }
}

struct OverlayDocument: Codable {
    var width: CGFloat = 0
    var items: [OverlayItem] = []

    func scaled(to newWidth: CGFloat) -> OverlayDocument {
        guard width > 0, newWidth > 0, abs(width - newWidth) > 0.5 else { return self }
        let r = newWidth / width
        return OverlayDocument(width: newWidth, items: items.map { $0.scaled(by: r) })
    }
}

// MARK: 插入模式（工具条“+”号进；虚线笔画是笔线型非实线时自动进）

enum OverlayCreation: Equatable {
    case none
    case text
    case shape(OverlayShapeKind)
    case image
    case stroke
}

// MARK: 覆盖层状态（每张卡一份；切卡时 pager 调 load）

@MainActor
final class AnnotationOverlayState: ObservableObject {
    @Published private(set) var items: [OverlayItem] = []
    @Published var selectedId: String?
    @Published var creation: OverlayCreation = .none
    /// 正在编辑的文本框（.sheet(item:) 用）：sheet 关掉时系统自动置 nil，
    /// 再点同一文本框是“nil -> 有值”，一定会重新弹出。之前用 Bool + .sheet(isPresented:)
    /// 挂在 ForEach 上，条目一变 sheet 就可能丢绑定、Bool 卡在 true，再也打不开。
    @Published var editingTextItem: OverlayItem?
    @Published var showImagePicker = false
    @Published var pendingImageFrame: CGRect?

    private(set) var lastChange: Date = .distantPast
    private var undoStack: [[OverlayItem]] = []
    private var redoStack: [[OverlayItem]] = []
    private var loadedCardId: String?
    private var documentWidth: CGFloat = 0
    private var saveWorkItem: DispatchWorkItem?
    private weak var store: CardOverridesStore?

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var selectedItem: OverlayItem? {
        guard let id = selectedId else { return nil }
        return items.first(where: { $0.id == id })
    }

    func load(cardId: String, width: CGFloat, store: CardOverridesStore) {
        self.store = store
        guard width > 0 else { return } // onAppear 时 contentSize 还没量出来，宽度 0 不加载
        if loadedCardId == cardId, abs(documentWidth - width) <= 0.5 { return }
        flush()
        loadedCardId = cardId
        documentWidth = width
        undoStack.removeAll()
        redoStack.removeAll()
        selectedId = nil
        creation = .none
        items = store.loadOverlay(cardId: cardId, width: width)?.items ?? []
    }

    /// 退出编辑 / 切卡前强制落盘
    func flush() {
        saveWorkItem?.cancel()
        saveNow()
    }

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: item)
    }

    private func saveNow() {
        guard let store, let cardId = loadedCardId, documentWidth > 0 else { return }
        store.saveOverlay(OverlayDocument(width: documentWidth, items: items), cardId: cardId, width: documentWidth)
    }

    /// 一次手势/一次操作前记快照（拖动中只在开始记一次）
    func beginEdit() {
        undoStack.append(items)
        if undoStack.count > 50 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    private func touch() {
        lastChange = Date()
        scheduleSave()
    }

    func add(_ item: OverlayItem) {
        beginEdit()
        items.append(item)
        selectedId = item.id
        touch()
    }

    /// 拖动中的实时更新：不记快照、不重复压栈
    func updateLive(_ item: OverlayItem) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i] = item
        scheduleSave()
    }

    /// 离散改动（改字、改色、改大小）：记一次快照
    func commit(_ item: OverlayItem) {
        beginEdit()
        updateLive(item)
        touch()
    }

    func remove(id: String) {
        beginEdit()
        items.removeAll { $0.id == id }
        if selectedId == id { selectedId = nil }
        touch()
    }

    /// 自定义擦除用：beginEdit 已记过快照，这里只删不记
    func removeSilently(ids: Set<String>) {
        items.removeAll { ids.contains($0.id) }
        if let sel = selectedId, ids.contains(sel) { selectedId = nil }
        touch()
    }

    func clear() {
        beginEdit()
        items.removeAll()
        selectedId = nil
        touch()
    }

    func undo() {
        guard canUndo else { return }
        redoStack.append(items)
        items = undoStack.removeLast()
        selectedId = nil
        touch()
    }

    func redo() {
        guard canRedo else { return }
        undoStack.append(items)
        items = redoStack.removeLast()
        selectedId = nil
        touch()
    }
}

// MARK: - 覆盖层渲染（阅读态只读；标注态可点选/拖动/改大小/删）

struct AnnotationOverlayView: View {
    @ObservedObject var state: AnnotationOverlayState
    @EnvironmentObject var store: CardOverridesStore
    let interactive: Bool

    var body: some View {
        // v2.4.3 根治“写不上”的真凶：之前这里包了一层满尺寸 ZStack + .frame(contentSize)，
        // 盖在画布上面——满尺寸透明容器会吃掉所有落到它上面的触摸（哪怕那块地方根本没有
        // 覆盖层条目），手指/笔的触摸既到不了画布（不出墨）、也到不了滚动视图（卡片不滚动），
        // 云端模拟器测试（落笔笔画数仍为 0、内容也不滚动）当场抓到了它。
        // 改成只渲染条目本身：每个条目自带 .position 与 .contentShape(Rectangle())，
        // 只在自己那块矩形里接手势；空白处直接漏到下面的画布去画画。
        // 注意：条目的 .position 是相对外层 overlay ZStack（内容同尺寸）的坐标，
        // 所以这里绝不能再套一层定尺寸的容器，否则坐标系和点按都会错。
        // 注意：sheet 绝不能挂在 ForEach 上——条目一变 ForEach 身份就变，sheet 的
        // 呈现状态会丢，Bool 绑定位就卡住再也打不开。挂在稳定的 Group 上，改用
        // .sheet(item:)：关掉自动置 nil，再点就是 nil -> 有值，一定重弹。
        // 只在标注态（interactive）弹：阅读态那个覆盖层也共享同一个 state，
        // 不加这道门，两边会抢着弹同一个 sheet。
        Group {
            ForEach(state.items) { item in
                OverlayItemView(item: item, state: state, interactive: interactive)
            }
        }
        .sheet(item: Binding(
            get: { interactive ? state.editingTextItem : nil },
            set: { state.editingTextItem = $0 }
        )) { item in
            OverlayTextEditor(item: item, state: state)
        }
        .sheet(isPresented: $state.showImagePicker) {
            PhotoPicker { image in
                guard let frame = state.pendingImageFrame else { return }
                state.pendingImageFrame = nil
                state.creation = .none
                guard let data = image.jpegData(compressionQuality: 0.85),
                      let file = store.saveOverlayImage(data) else { return }
                var newItem = OverlayItem(kind: .image, x: frame.origin.x, y: frame.origin.y,
                                          width: frame.width, height: frame.height)
                newItem.imageFile = file
                state.add(newItem)
            }
        }
    }
}

/// 文本框编辑（字、字号、颜色）
struct OverlayTextEditor: View {
    @Environment(\.dismiss) private var dismiss
    let item: OverlayItem
    @ObservedObject var state: AnnotationOverlayState
    @State private var text: String
    @State private var fontSize: CGFloat
    @State private var colorHex: String

    init(item: OverlayItem, state: AnnotationOverlayState) {
        self.item = item
        self.state = state
        _text = State(initialValue: item.text)
        _fontSize = State(initialValue: item.fontSize)
        _colorHex = State(initialValue: item.textColorHex)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("文字") {
                    TextEditor(text: $text)
                        .frame(minHeight: 120)
                        .appFont(fontSize)
                }
                Section("字号") {
                    Stepper(value: $fontSize, in: 12...32, step: 1) {
                        Text("\(Int(fontSize))pt")
                    }
                }
                Section("颜色") {
                    HStack(spacing: 12) {
                        ForEach(["#000000", "#E53935", "#1E88E5", "#43A047", "#FDD835", "#757575"], id: \.self) { hex in
                            Button {
                                colorHex = hex
                            } label: {
                                Circle()
                                    .fill(Color(hexString: hex))
                                    .frame(width: 30, height: 30)
                                    .overlay(Circle().stroke(colorHex == hex ? AppTheme.blue : Color.clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("文本框")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        var updated = item
                        updated.text = text
                        updated.fontSize = fontSize
                        updated.textColorHex = colorHex
                        state.commit(updated)
                        dismiss()
                    }
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.blue)
                }
            }
        }
    }
}

struct OverlayItemView: View {
    let item: OverlayItem
    @ObservedObject var state: AnnotationOverlayState
    @EnvironmentObject var store: CardOverridesStore
    let interactive: Bool

    @State private var dragActive = false
    @State private var dragStartItem: OverlayItem?
    @State private var resizeActive = false
    @State private var resizeStartItem: OverlayItem?

    private var isSelected: Bool { interactive && state.selectedId == item.id }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            itemContent
                .frame(width: item.width, height: item.height)
            if isSelected {
                // 删
                Button {
                    state.remove(id: item.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .appFont(18)
                        .foregroundColor(.red)
                        .background(Circle().fill(Color.white))
                }
                .buttonStyle(.plain)
                .offset(x: 10, y: -10)
                // 右下改大小
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .appFont(13, .semibold)
                    .foregroundColor(AppTheme.blue)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white).shadow(radius: 2))
                    .offset(x: 10, y: 10)
                    .highPriorityGesture(resizeGesture)
                // 文本框：点“编辑文字”
                if item.kind == .text {
                    Button("编辑文字") {
                        state.editingTextItem = item
                    }
                    .appFont(12, .semibold)
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AppTheme.blue)
                    .cornerRadius(12)
                    .offset(x: 0, y: -34)
                }
            }
        }
        .position(x: item.x + item.width / 2, y: item.y + item.height / 2)
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(isSelected ? AppTheme.blue : Color.clear, lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            guard interactive else { return }
            state.selectedId = item.id
            if item.kind == .text {
                // 点文本框直接进编辑（选一次即改字，不用再找按钮）
                state.editingTextItem = item
            }
        }
        // 阅读态不挂拖动手势（否则会挡住卡片滚动）
        .gesture(moveGesture, including: interactive ? .all : .none)
    }

    @ViewBuilder
    private var itemContent: some View {
        switch item.kind {
        case .text:
            Text(item.text.isEmpty ? "输入文字" : item.text)
                .appFont(item.fontSize)
                .foregroundColor(Color(hexString: item.textColorHex))
                .frame(width: item.width, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        case .shape:
            shapePath
                .stroke(Color(hexString: item.strokeColorHex), lineWidth: item.lineWidth)
                .background(shapePath.fill(fillColor))
        case .image:
            if let file = item.imageFile,
               let data = store.overlayImageData(fileName: file),
               let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: item.width, height: item.height)
                    .clipped()
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.gray.opacity(0.2))
                    .overlay(Image(systemName: "photo").foregroundColor(AppTheme.secondaryText))
            }
        case .stroke:
            strokePath
                .stroke(Color(hexString: item.strokeColorHex).opacity(item.opacity),
                        style: StrokeStyle(lineWidth: item.lineWidth, lineCap: .round, lineJoin: .round,
                                           dash: item.lineStyle.dash ?? []))
        }
    }

    private var fillColor: Color {
        guard let hex = item.fillColorHex else { return Color.clear }
        return Color(hexString: hex)
    }

    private var shapePath: Path {
        switch item.shapeKind {
        case .rect:
            return Path(CGRect(x: 0, y: 0, width: item.width, height: item.height))
        case .ellipse:
            return Path(ellipseIn: CGRect(x: 0, y: 0, width: item.width, height: item.height))
        case .triangle:
            var p = Path()
            p.move(to: CGPoint(x: item.width / 2, y: 0))
            p.addLine(to: CGPoint(x: item.width, y: item.height))
            p.addLine(to: CGPoint(x: 0, y: item.height))
            p.closeSubpath()
            return p
        }
    }

    private var strokePath: Path {
        var p = Path()
        let pts = item.points.map { $0.cgPoint }
        guard let first = pts.first else { return p }
        p.move(to: first)
        for pt in pts.dropFirst() { p.addLine(to: pt) }
        return p
    }

    private var moveGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                if !dragActive {
                    dragActive = true
                    dragStartItem = item
                    state.beginEdit()
                }
                guard let start = dragStartItem else { return }
                var moved = start
                moved.x = max(0, start.x + value.translation.width)
                moved.y = max(0, start.y + value.translation.height)
                state.updateLive(moved)
            }
            .onEnded { _ in
                dragActive = false
                dragStartItem = nil
            }
    }

    private var resizeGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                if !resizeActive {
                    resizeActive = true
                    resizeStartItem = item
                    state.beginEdit()
                }
                guard let start = resizeStartItem else { return }
                var resized = start
                resized.width = max(40, start.width + value.translation.width)
                if item.kind != .text {
                    resized.height = max(40, start.height + value.translation.height)
                }
                state.updateLive(resized)
            }
            .onEnded { _ in
                resizeActive = false
                resizeStartItem = nil
            }
    }
}

// MARK: - 插入 / 虚线笔画：盖在画布上的触摸拦截层
//
// 只有 creation != .none 或虚线笔画时才挂载；平时不挡画布触摸。
// 单指拖：形状框选 / 虚线笔画；轻点：放文本框 / 放图片框。

struct OverlayCreationView: View {
    @ObservedObject var state: AnnotationOverlayState
    @ObservedObject var settings: AnnotationSettingsStore
    let size: CGSize

    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?
    @State private var strokePoints: [CGPoint] = []

    private var isStrokeMode: Bool {
        effectiveMode == .stroke
    }

    /// 虚线笔画不占 creation：笔线型非实线时自动进虚线模式
    private var effectiveMode: OverlayCreation {
        if state.creation != .none { return state.creation }
        if settings.currentTool.isInk && settings.currentPen.lineStyle != .solid { return .stroke }
        return .none
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(Rectangle())
                .frame(width: size.width, height: size.height)
                .gesture(dragGesture)
            // 拖动中的预览
            if let start = dragStart, let current = dragCurrent {
                switch effectiveMode {
                case .shape(let kind):
                    shapePreview(kind: kind, from: start, to: current)
                case .stroke:
                    strokePreview
                default:
                    EmptyView()
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil { dragStart = value.startLocation }
                dragCurrent = value.location
                if isStrokeMode { strokePoints.append(value.location) }
            }
            .onEnded { value in
                defer {
                    dragStart = nil
                    dragCurrent = nil
                    strokePoints.removeAll()
                }
                guard let start = dragStart else { return }
                let end = value.location
                let moved = hypot(end.x - start.x, end.y - start.y)
                switch effectiveMode {
                case .text:
                    // 轻点放文本框；拖出框也按框放
                    let w: CGFloat = moved < 8 ? 220 : max(60, abs(end.x - start.x))
                    let h: CGFloat = moved < 8 ? 44 : max(30, abs(end.y - start.y))
                    let origin = CGPoint(x: min(start.x, end.x), y: min(start.y, end.y))
                    var item = OverlayItem(kind: .text, x: origin.x, y: origin.y, width: w, height: h)
                    item.textColorHex = settings.currentPen.colorHex
                    state.add(item)
                    state.creation = .none
                    state.editingTextItem = item
                case .shape(let kind):
                    guard moved >= 12 else { return }
                    let rect = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                                      width: max(20, abs(end.x - start.x)), height: max(20, abs(end.y - start.y)))
                    var item = OverlayItem(kind: .shape, x: rect.origin.x, y: rect.origin.y,
                                           width: rect.width, height: rect.height)
                    item.shapeKind = kind
                    item.strokeColorHex = settings.currentPen.colorHex
                    item.lineWidth = max(2, settings.currentPen.width / 2)
                    state.add(item)
                    state.creation = .none
                case .image:
                    let rect: CGRect
                    if moved < 8 {
                        rect = CGRect(x: start.x - 100, y: start.y - 75, width: 200, height: 150)
                    } else {
                        rect = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                                      width: max(60, abs(end.x - start.x)), height: max(60, abs(end.y - start.y)))
                    }
                    state.pendingImageFrame = rect
                    state.creation = .none
                    state.showImagePicker = true
                case .stroke:
                    guard strokePoints.count >= 2 else { return }
                    let xs = strokePoints.map { $0.x }, ys = strokePoints.map { $0.y }
                    let minX = xs.min() ?? 0, minY = ys.min() ?? 0
                    let maxX = xs.max() ?? 0, maxY = ys.max() ?? 0
                    let pen = settings.currentPen
                    var item = OverlayItem(kind: .stroke,
                                           x: minX, y: minY,
                                           width: max(4, maxX - minX), height: max(4, maxY - minY))
                    item.points = strokePoints.map { CodablePoint(x: $0.x - minX, y: $0.y - minY) }
                    item.strokeColorHex = pen.colorHex
                    item.lineWidth = pen.width
                    item.lineStyle = pen.lineStyle
                    item.opacity = pen.opacity
                    state.add(item)
                    state.selectedId = nil
                case .none:
                    break
                }
            }
    }

    @ViewBuilder
    private func shapePreview(kind: OverlayShapeKind, from start: CGPoint, to current: CGPoint) -> some View {
        let rect = CGRect(x: min(start.x, current.x), y: min(start.y, current.y),
                          width: abs(current.x - start.x), height: abs(current.y - start.y))
        Group {
            switch kind {
            case .rect: Rectangle().stroke(AppTheme.blue, lineWidth: 2)
            case .ellipse: Ellipse().stroke(AppTheme.blue, lineWidth: 2)
            case .triangle:
                Path { p in
                    p.move(to: CGPoint(x: rect.midX, y: rect.minY))
                    p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                    p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                    p.closeSubpath()
                }
                .stroke(AppTheme.blue, lineWidth: 2)
            }
        }
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
    }

    private var strokePreview: some View {
        var p = Path()
        guard let first = strokePoints.first else { return AnyView(EmptyView()) }
        p.move(to: first)
        for pt in strokePoints.dropFirst() { p.addLine(to: pt) }
        return AnyView(
            p.stroke(Color(hexString: settings.currentPen.colorHex).opacity(settings.currentPen.opacity),
                     style: StrokeStyle(lineWidth: settings.currentPen.width, lineCap: .round, lineJoin: .round,
                                        dash: settings.currentPen.lineStyle.dash ?? []))
        )
    }
}

// MARK: - 阅读态墨迹展示（只读画布；不只在编辑页出现）

struct InkDisplayView: UIViewRepresentable {
    let cardId: String
    let store: CardOverridesStore
    let width: CGFloat
    let reloadToken: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isUserInteractionEnabled = false
        canvas.drawingPolicy = .anyInput
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        let c = context.coordinator
        if c.loadedCardId != cardId || c.loadedToken != reloadToken || abs(c.loadedWidth - width) > 0.5 {
            canvas.drawing = store.loadDrawing(cardId: cardId, width: width) ?? PKDrawing()
            c.loadedCardId = cardId
            c.loadedToken = reloadToken
            c.loadedWidth = width
        }
    }

    final class Coordinator {
        var loadedCardId: String?
        var loadedToken: Int = -1
        var loadedWidth: CGFloat = 0
    }
}
