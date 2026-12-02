import SwiftUI
import PencilKit
import UIKit

// MARK: - v2.3.0 iPad Pencil 标注（自定义竖排工具条，照片同款）
//
// 画画走 PencilKit 原生管线（PKCanvasView）；工具条自写，不用系统 PKToolPicker。
// 丝滑硬要求：落笔路径上只画线，不写盘、不重算布局、不重渲染；保存只在收笔后防抖 1s
// 或退出编辑时做；ProMotion 120Hz 下不掉笔。
//
// v2.3.1 教训（2026-12-02 真机报“并不能写”）：
//   ① drawingPolicy 原来是 .pencilOnly，只认 UITouchType.pencil 的触摸。没配对/没电的
//      Apple Pencil、第三方主动式手写笔在系统里都只是普通触摸——能点工具条按钮，落笔
//      永远不出墨，和视频里的症状一模一样。改 .anyInput：笔、手指、任何手写笔都能画。
//      代价：标注模式下单指在画布上是画画不是滚动；想滚动用双指拖动（PKCanvasView
//      本身就是 UIScrollView，双指平移仍可滚动），或点“完成”退出标注恢复单指滚动。
//   ② 原来 canvasViewDrawingDidChange 里每来一个笔点就 handle.objectWillChange.send()，
//      整页 SwiftUI 跟着重渲染，updateUIView 每次都重新给 canvas.tool 赋值——落笔中途
//      换工具会把正在画的笔画打断/丢掉（PencilKit + SwiftUI 的经典坑）。改成：工具只在
//      真换了才赋值；撤销/重做状态只在收笔时刷新，不在落笔路径上碰 SwiftUI 状态。

/// 标注工具（6 个；PencilKit 没有 PKRulerTool 这个类，尺子只能在系统 PKToolPicker 里出现，
/// 自定义工具条做不了，所以按照片的竖排条只做到 6 个工具）
enum AnnotationTool: String, CaseIterable, Identifiable {
    case pen, pencil, highlighter, marker, eraser, lasso

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pen: return "画笔"
        case .pencil: return "铅笔"
        case .highlighter: return "荧光笔"
        case .marker: return "记号笔"
        case .eraser: return "橡皮"
        case .lasso: return "套索"
        }
    }

    var systemImage: String {
        switch self {
        case .pen: return "pencil"
        case .pencil: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .marker: return "paintbrush"
        case .eraser: return "eraser"
        case .lasso: return "lasso"
        }
    }

    /// 对应的 PencilKit 工具（橡皮按笔画擦，v2.3.0 定案）
    func pkTool(color: UIColor) -> PKTool {
        switch self {
        case .pen: return PKInkingTool(.pen, color: color, width: 5)
        case .pencil: return PKInkingTool(.pencil, color: color, width: 4)
        case .highlighter: return PKInkingTool(.marker, color: color.withAlphaComponent(0.35), width: 14)
        case .marker: return PKInkingTool(.marker, color: color, width: 8)
        case .eraser: return PKEraserTool(.vector)
        case .lasso: return PKLassoTool()
        }
    }
}

/// 墨水颜色
enum AnnotationColor: String, CaseIterable, Identifiable {
    case black, blue, red, green, yellow

    var id: String { rawValue }

    var uiColor: UIColor {
        switch self {
        case .black: return .black
        case .blue: return .systemBlue
        case .red: return .systemRed
        case .green: return .systemGreen
        case .yellow: return .systemYellow
        }
    }

    var color: Color { Color(uiColor: uiColor) }
}

/// 工具条停靠边（位置存本机，下次打开还在）
enum ToolbarEdge: String {
    case top, bottom, leading, trailing
}

/// 画布句柄：详情页持有，退出编辑时强制落盘、工具条撤销/重做用
final class PencilCanvasHandle: ObservableObject {
    weak var canvas: PKCanvasView?
    var onFlush: (() -> Void)?

    func flush() { onFlush?() }
    func undo() { canvas?.undoManager?.undo(); refresh() }
    func redo() { canvas?.undoManager?.redo(); refresh() }
    /// 只在收笔 / 点撤销重做后刷新按钮状态，绝不在落笔中途调用（见文件头 v2.3.1）
    func refresh() { objectWillChange.send() }
    var canUndo: Bool { canvas?.undoManager?.canUndo ?? false }
    var canRedo: Bool { canvas?.undoManager?.canRedo ?? false }
}

/// 透明 Pencil 画布（盖在卡片内容上、跟着内容一起滚）
struct PencilCanvasView: UIViewRepresentable {
    let cardId: String
    let store: CardOverridesStore
    @Binding var tool: AnnotationTool
    @Binding var color: AnnotationColor
    let reloadToken: Int
    let width: CGFloat
    let handle: PencilCanvasHandle

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store, handle: handle)
    }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        // v2.3.1：.pencilOnly 只认 Apple Pencil 的触摸，未配对/没电的笔与第三方手写笔
        // 落笔不出墨（却能点按钮）；.anyInput 让笔、手指、任何手写笔都能画。
        canvas.drawingPolicy = .anyInput
        canvas.delegate = context.coordinator
        canvas.tool = tool.pkTool(color: color.uiColor)
        context.coordinator.noteAppliedTool(tool, color: color)
        handle.canvas = canvas
        let coordinator = context.coordinator
        handle.onFlush = { [weak coordinator] in coordinator?.flush() }
        coordinator.attach(canvas: canvas, cardId: cardId, token: reloadToken, width: width)
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        context.coordinator.sync(canvas: uiView, cardId: cardId, token: reloadToken,
                                 tool: tool, color: color, width: width)
    }

    /// 画布的 delegate 与保存逻辑都跑在主线程（UIViewRepresentable 本身就是 @MainActor），
    /// 所以 Coordinator 也标 @MainActor，调 CardOverridesStore 时隔离正确。
    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let store: CardOverridesStore
        let handle: PencilCanvasHandle
        private weak var canvas: PKCanvasView?
        private var loadedCardId: String?
        private var loadedToken: Int = -1
        private var currentWidth: CGFloat = 0
        private var appliedTool: AnnotationTool?
        private var appliedColor: AnnotationColor?
        private var saveWorkItem: DispatchWorkItem?

        init(store: CardOverridesStore, handle: PencilCanvasHandle) {
            self.store = store
            self.handle = handle
        }

        /// 记下当前已赋给画布的工具；sync 只在工具/颜色真换了才重新赋值——落笔中途
        /// 绝不碰 canvas.tool，否则正在画的笔画会被打断（v2.3.1）。
        func noteAppliedTool(_ tool: AnnotationTool, color: AnnotationColor) {
            appliedTool = tool
            appliedColor = color
        }

        deinit {
            // 画布销毁时丢弃未落盘的防抖保存（取消操作靠它丢弃最近 1s 内的笔触）
            saveWorkItem?.cancel()
        }

        func attach(canvas: PKCanvasView, cardId: String, token: Int, width: CGFloat) {
            self.canvas = canvas
            load(canvas: canvas, cardId: cardId, token: token, width: width)
        }

        func sync(canvas: PKCanvasView, cardId: String, token: Int,
                  tool: AnnotationTool, color: AnnotationColor, width: CGFloat) {
            // 工具/颜色真换了才赋值；每来一次 SwiftUI 更新就重建 PKInkingTool 赋值，
            // 会把正在画的笔画打断（v2.3.1）。
            if appliedTool != tool || appliedColor != color {
                canvas.tool = tool.pkTool(color: color.uiColor)
                noteAppliedTool(tool, color: color)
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
            guard let canvas, let cardId = loadedCardId else { return }
            store.saveDrawing(canvas.drawing, cardId: cardId, width: currentWidth)
        }

        // MARK: PKCanvasViewDelegate（落笔路径上只排队保存，不碰 SwiftUI 状态）

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            // v2.3.1：这里绝不调 handle.objectWillChange.send()——每来一个笔点就让整页
            // 重渲染、updateUIView 重设工具，笔画会被打断。只排队防抖保存。
            scheduleSave()
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            scheduleSave()
            handle.refresh()
        }
    }
}

// MARK: - 自定义竖排工具条（照片同款；只在标注模式出现，可拖到上下左右四边）

struct AnnotationToolbarView: View {
    @Binding var tool: AnnotationTool
    @Binding var color: AnnotationColor
    @ObservedObject var handle: PencilCanvasHandle
    let containerSize: CGSize

    @AppStorage("annotation.toolbarEdge") private var edgeRaw: String = ToolbarEdge.trailing.rawValue
    @AppStorage("annotation.toolbarAlong") private var along: Double = 0.5
    @GestureState private var dragOffset: CGSize = .zero

    private static let thickness: CGFloat = 52
    private static let length: CGFloat = 600

    private var edge: ToolbarEdge { ToolbarEdge(rawValue: edgeRaw) ?? .trailing }
    private var isVertical: Bool { edge == .leading || edge == .trailing }

    private var center: CGPoint {
        let halfT: CGFloat = Self.thickness / 2
        let margin: CGFloat = 8
        let halfL: CGFloat = Self.length / 2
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

    var body: some View {
        Group {
            if isVertical {
                VStack(spacing: 4) { toolbarContent }
            } else {
                HStack(spacing: 4) { toolbarContent }
            }
        }
        .padding(8)
        .frame(width: isVertical ? Self.thickness : Self.length,
               height: isVertical ? Self.length : Self.thickness)
        .background(AppTheme.cardBackground)
        .cornerRadius(26)
        .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 2)
        .position(CGPoint(x: center.x + dragOffset.width, y: center.y + dragOffset.height))
        .gesture(
            DragGesture()
                .updating($dragOffset) { value, state, _ in state = value.translation }
                .onEnded { value in
                    snap(to: CGPoint(x: center.x + value.translation.width,
                                     y: center.y + value.translation.height))
                }
        )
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
        ForEach(AnnotationTool.allCases) { t in
            toolButton(t)
        }
        Divider()
        ForEach(AnnotationColor.allCases) { c in
            colorDot(c)
        }
        Divider()
        Button(action: { handle.undo() }) {
            Image(systemName: "arrow.uturn.backward")
                .appFont(16, .semibold)
                .foregroundColor(handle.canUndo ? .primary : AppTheme.secondaryText)
                .frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
        .disabled(!handle.canUndo)
        .opacity(handle.canUndo ? 1 : 0.35)
        Button(action: { handle.redo() }) {
            Image(systemName: "arrow.uturn.forward")
                .appFont(16, .semibold)
                .foregroundColor(handle.canRedo ? .primary : AppTheme.secondaryText)
                .frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
        .disabled(!handle.canRedo)
        .opacity(handle.canRedo ? 1 : 0.35)
    }

    private func toolButton(_ t: AnnotationTool) -> some View {
        Button(action: { tool = t }) {
            Image(systemName: t.systemImage)
                .appFont(17, .semibold)
                .foregroundColor(tool == t ? .white : .primary)
                .frame(width: 36, height: 36)
                .background(Circle().fill(tool == t ? AppTheme.blue : Color.clear))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t.label)
    }

    private func colorDot(_ c: AnnotationColor) -> some View {
        Button(action: { color = c }) {
            Circle()
                .fill(c.color)
                .frame(width: 26, height: 26)
                .overlay(
                    Circle()
                        .stroke(color == c ? AppTheme.blue : Color.clear, lineWidth: 2)
                        .frame(width: 32, height: 32)
                )
                .frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(c.id)
    }
}
