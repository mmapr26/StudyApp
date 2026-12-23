import SwiftUI

// MARK: - v2.2.2 详情页翻页器
///
/// v2.3.0：详情页加“编辑”——文字编辑（教基+体育，字段级本机覆盖）与 iPad Pencil 标注
///   （自定义竖排工具条，点了编辑进标注模式才出现；自测已在 v2.3.0 删除）
///
/// 详情页不再是单张卡，而是一个翻页器：同章内按顺序切卡，翻页顺序与章内分组显示顺序一致
/// （树展平顺序）；
///
/// - 顶部「< 上一张 / 下一张 >」按钮 + 左右滑动都能切卡；
/// - 切卡只在详情页内部换内容，不动导航栈 —— 返回永远回到进入详情页之前的界面；
/// - v2.2.2 起详情页不收起：全文直接显示（分节 + 口诀 + 易错点），没有展开/收起按钮，
///   背过跟着每张卡走；
/// - 切换动画是原生转场（0.22s），内容已在内存里、切换时不解码图片不重算布局，ProMotion 上按 120Hz 走；
/// - 左右滑动翻页阈值：拖 100pt 或预测 220pt 才翻（v2.2.2 之前是 60/140，轻轻一碰就翻容易误触）。

/// 详情内容尺寸（量给 Pencil 画布用：画布与内容同高、跟着一起滚）
private struct ContentSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

/// 详情内容的滚动偏移（v2.4.3：画布盖在 ScrollView 上面当独立层，偏移同步给它，墨迹始终对齐正文；
/// 未滚动时为 0，往下滚多少就为负多少）
private struct ScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// v2.4.7：滚动偏移改走 onScrollGeometryChange（iOS 18+）。
/// 根因：ScrollOffsetKey 是 GeometryReader + PreferenceKey，GeometryReader 只在 SwiftUI
/// 排版时算一次；滚动是 UIKit 层的 contentOffset 变化，不触发 SwiftUI 排版，
/// 所以 PreferenceKey 在滚动时永远不更新，scrollMinY 恒为 0，画布从不跟着动，
/// 墨迹就钉死在屏幕上、正文在底下滚（v2.4.6 用户视频）。contentSize 恒为 0 也是同一条链。
/// onScrollGeometryChange 是系统专门用来跟滚动几何的接口，滚动中会持续回调。
/// 注意它要 iOS 18.0+（Xcode 16.4 的 iOS 18 SDK 里才有），iOS 16/17 回退到
/// PreferenceKey（排版时那一次的值，聊胜于无）；用户 iOS 18 不受影响。
private extension View {
    @ViewBuilder
    func trackCardScrollOffset(_ onChange: @escaping (CGFloat) -> Void) -> some View {
        if #available(iOS 18.0, *) {
            self.onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, newY in
                onChange(newY)
            }
        } else {
            self
        }
    }
}

// MARK: - 上一张 / 下一张栏

struct PrevNextBar: View {
    let index: Int
    let total: Int
    let onPrev: () -> Void
    let onNext: () -> Void

    var body: some View {
        HStack {
            Button("< 上一张", action: onPrev)
                .appFont(14, .semibold)
                .foregroundColor(AppTheme.blue)
                .disabled(index <= 0)
                .opacity(index <= 0 ? 0.35 : 1)
            Spacer()
            Text("\(index + 1) / \(total)")
                .appFont(13, .medium)
                .foregroundColor(AppTheme.secondaryText)
            Spacer()
            Button("下一张 >", action: onNext)
                .appFont(14, .semibold)
                .foregroundColor(AppTheme.blue)
                .disabled(index >= total - 1)
                .opacity(index >= total - 1 ? 0.35 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.cardBackground)
    }
}

// MARK: - 教基卡片详情翻页器

struct BeisongCardPagerView: View {
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    @EnvironmentObject var overrides: CardOverridesStore
    let chapter: BeisongChapter
    @Binding var currentCardId: String?

    @State private var index: Int
    @State private var dragOffset: CGFloat = 0
    /// 本次滑动手势开始时的落笔序号（v2.5.1 翻页防误触：序号变了说明笔在画，不翻页）
    @State private var dragStrokeSerial: Int? = nil
    @State private var slideEdge: Edge = .trailing

    // MARK: v2.3.0 编辑状态（文字编辑 + iPad Pencil 标注）
    @State private var isEditing = false
    @State private var editSegment = 0 // 0 文字，1 标注（标注只 iPad）
    @State private var draft: [String: String] = [:]
    @State private var showOriginalSheet = false
    @State private var contentSize: CGSize = .zero
    @State private var scrollMinY: CGFloat = 0
    @StateObject private var annotationHandle = PencilCanvasHandle()
    @StateObject private var annotationSettings = AnnotationSettingsStore()
    @StateObject private var overlayState = AnnotationOverlayState()
    @State private var reloadToken = 0

    private var isPad: Bool { DeviceInfo.isPad }
    private var isAnnotating: Bool { isEditing && editSegment == 1 && isPad }

    /// 虚线/点线笔画：PencilKit 不支持，走覆盖层自绘（拦截层盖在画布上接手势）
    private var isDashedStrokeMode: Bool {
        isAnnotating && annotationSettings.currentTool.isInk
            && annotationSettings.currentPen.lineStyle != .solid
    }

    /// 自定义擦除：仅擦荧光笔 / 压感橡皮 / 擦除胶带其一开时，拦截层接手势（系统橡皮做不了）
    private var isCustomErase: Bool {
        guard isAnnotating, annotationSettings.currentTool == .eraser else { return false }
        let e = annotationSettings.settings.eraser
        return e.mode != .lasso && (e.onlyHighlighter || e.pressureSensitive || e.erasesOverlay)
    }

    private var eraseOptions: EraseOptions {
        let e = annotationSettings.settings.eraser
        return EraseOptions(onlyHighlighter: e.onlyHighlighter, erasesOverlay: e.erasesOverlay,
                            pressureSensitive: e.pressureSensitive, sensitivity: e.sensitivity,
                            pixelMode: e.mode == .pixel)
    }
    private var editFields: [EditableField] { beisongEditableFields(card, store: overrides) }
    private var overriddenRows: [(label: String, base: String, edited: String)] {
        editFields.compactMap { field in
            guard let edited = overrides.text(cardId: card.id, field: field.key) else { return nil }
            return (label: field.label, base: field.base, edited: edited)
        }
    }

    /// 翻页顺序与章内分组显示顺序一致（树展平顺序）；没有树时退回原顺序。
    private var cards: [BeisongCard] { chapter.displayCards }
    private var card: BeisongCard { cards[index] }

    init(chapter: BeisongChapter, initialCardId: String, currentCardId: Binding<String?>) {
        self.chapter = chapter
        self._currentCardId = currentCardId
        self._index = State(initialValue: chapter.displayCards.firstIndex(where: { $0.id == initialCardId }) ?? 0)
    }

    var body: some View {
        if cards.isEmpty {
            Text("本章没有卡片")
                .appFont(15, .medium)
                .foregroundColor(AppTheme.secondaryText)
                .navigationTitle(chapter.title)
                .navigationBarTitleDisplayMode(.inline)
        } else {
            GeometryReader { geo in
                ZStack {
                    VStack(spacing: 0) {
                        PrevNextBar(index: index, total: cards.count,
                                    onPrev: { goTo(index - 1) }, onNext: { goTo(index + 1) })
                            .disabled(isEditing && !isAnnotating)
                        ScrollView {
                            if isEditing && editSegment == 0 {
                                CardTextEditForm(fields: editFields, draft: $draft)
                            } else {
                                VStack(alignment: .leading, spacing: 16) {
                                    header
                                    answerBody
                                }
                                .appTextColor()
                                .padding(16)
                                .background(
                                    GeometryReader { g in
                                        Color.clear
                                            .preference(key: ContentSizeKey.self, value: g.size)
                                            .preference(key: ScrollOffsetKey.self, value: g.frame(in: .named("cardScroll")).minY)
                                    }
                                )
                            }
                        }
                        .coordinateSpace(name: "cardScroll")
                        .accessibilityIdentifier("beisong.detailScroll")
                        .id(index)
                        .transition(.asymmetric(insertion: .move(edge: slideEdge).combined(with: .opacity),
                                                removal: .opacity))
                        .animation(.easeOut(duration: 0.22), value: index)
                        .offset(x: dragOffset)
                        .simultaneousGesture(drag, including: (isEditing && !isAnnotating) ? .none : .all)
                        .background(AppTheme.pageBackground)
                        .onPreferenceChange(ContentSizeKey.self) { contentSize = $0 }
                        .onPreferenceChange(ScrollOffsetKey.self) { scrollMinY = $0 }
                        .trackCardScrollOffset { scrollMinY = -$0 }
                        // v2.4.3：画布不再嵌在 ScrollView 里——它以 .overlay 盖在滚动视图上面当独立层，
                        // 触摸不再经过滚动视图；滚动偏移同步给它，墨迹始终对齐正文。
                        // 必须用 .overlay 而不是再包一层 ZStack：ZStack 会按最矮的孩子定高，
                        // 画布（内容同高）会把整页撑到 1500pt、滚动视图就不滚动了；.overlay 不参与父视图定高。
                        // 之前两版修法都没打中真凶（drawingPolicy / ScrollView 配置器）：
                        // 用户画的时候卡片也不滚动，说明触摸根本没到画布，也不是滚动视图在抢。
                        .overlay(alignment: .topLeading) {
                            if isAnnotating || overrides.hasAnnotation(card.id) {
                                let canvasSize = contentSize.width > 0 ? contentSize : geo.size
                                ZStack(alignment: .topLeading) {
                                    if isAnnotating {
                                        PencilCanvasView(cardId: card.id, store: overrides,
                                                         settings: annotationSettings, overlayState: overlayState,
                                                         reloadToken: reloadToken, width: canvasSize.width,
                                                         handle: annotationHandle,
                                                         onSwipeFlip: { next in goTo(next ? index + 1 : index - 1) })
                                            .frame(width: canvasSize.width, height: canvasSize.height)
                                        AnnotationOverlayView(state: overlayState, interactive: true)
                                    }
                                    if isAnnotating && (overlayState.creation != .none || isDashedStrokeMode) {
                                        OverlayCreationView(state: overlayState, settings: annotationSettings, size: canvasSize)
                                            .frame(width: canvasSize.width, height: canvasSize.height)
                                    }
                                    if isAnnotating && isCustomErase {
                                        EraseInterceptorView(handle: annotationHandle, options: eraseOptions, size: canvasSize)
                                            .frame(width: canvasSize.width, height: canvasSize.height)
                                    }
                                    // v2.4.0：阅读态也展示墨迹和覆盖层，不只在编辑页出现
                                    if !isAnnotating && overrides.hasAnnotation(card.id) {
                                        InkDisplayView(cardId: card.id, store: overrides,
                                                       width: canvasSize.width, reloadToken: reloadToken)
                                            .frame(width: canvasSize.width, height: canvasSize.height)
                                        AnnotationOverlayView(state: overlayState, interactive: false)
                                    }
                                }
                                // x 方向不用再偏：overlay 跟着 ScrollView 自身的 .offset(x: dragOffset) 一起走；
                                // y 方向按滚动偏移同步，墨迹对齐正文
                                .offset(y: scrollMinY)
                            }
                        }
                        .clipped()
                    }
                    .background(AppTheme.pageBackground)
                    if isAnnotating {
                        AnnotationToolbarView(settings: annotationSettings, overlayState: overlayState,
                                              handle: annotationHandle, containerSize: geo.size)
                    }
                    // 测试钩子（v2.4.7）：scrollMinY 暴露给 UI 测试，滚卡后应变负
                    Text("\(Int(scrollMinY))")
                        .font(.system(size: 1))
                        .opacity(0)
                        .accessibilityIdentifier("annotation.scrollOffset")
                }
            }
            .background(AppTheme.pageBackground)
            .navigationTitle(card.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isEditing {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("取消") { cancelEdit() }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("完成") { saveEdit() }
                            .appFont(14, .semibold)
                            .foregroundColor(AppTheme.blue)
                    }
                } else {
                    if isPad {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("编辑") { startEdit() }
                                .appFont(14, .semibold)
                                .foregroundColor(AppTheme.blue)
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        CompareToggleButton(ref: .beisong(card))
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        CheckButton(checked: progressStore.isChecked(card.id)) {
                            progressStore.toggle(card.id)
                        }
                    }
                }
            }
            .onAppear {
                currentCardId = card.id
                annotationHandle.overlayState = overlayState
                overlayState.load(cardId: card.id, width: contentSize.width, store: overrides)
            }
            .onChange(of: index) { _ in
                resetForNewCard()
                currentCardId = card.id
                overlayState.load(cardId: card.id, width: contentSize.width, store: overrides)
            }
            .onChange(of: contentSize) { _ in
                // 旋转改宽度：覆盖层按比例缩放（墨迹由画布 sync 自己缩放）
                overlayState.load(cardId: card.id, width: contentSize.width, store: overrides)
            }
            .onChange(of: editSegment) { _ in
                // 离开标注段先落盘（画布随即销毁，防抖保存来不及）
                if editSegment != 1 {
                    annotationHandle.flush()
                    overlayState.flush()
                } else {
                    overlayState.load(cardId: card.id, width: contentSize.width, store: overrides)
                }
            }
            .sheet(isPresented: $showOriginalSheet) {
                EditedOriginalSheet(rows: overriddenRows) {
                    overrides.clearTextOverrides(cardId: card.id)
                }
            }
        }
    }

    /// 编辑模式顶部切换（iPad：文字/标注； iPhone：只有文字编辑）
    private var editSegmentBar: some View {
        Group {
            if isPad {
                Picker("编辑模式", selection: $editSegment) {
                    Text("文字").tag(0)
                    Text("标注").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(AppTheme.cardBackground)
            } else {
                Text("文字编辑")
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(AppTheme.cardBackground)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                StarBadge(stars: card.level)
                AutoFreqKnowledgeBadge(knowledgeId: card.webKey,
                                       accessibilityId: "autofreq.knowledge.\(card.id)",
                                       jumpTitle: card.title)
                Text(card.exam)
                    .appFont(12, .medium)
                    .foregroundColor(AppTheme.secondaryText)
                if overrides.hasTextOverride(card.id) {
                    Button("已编辑") { showOriginalSheet = true }
                        .appFont(12, .semibold)
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange)
                        .cornerRadius(6)
                }
                Spacer()
                Text(chapter.title)
                    .appFont(12, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            }
            Text(card.title)
                .appFont(20, .bold)
        }
    }

    /// 答案区：v2.2.2 起全文直接显示（分节 + 口诀 + 易混），不收起。
    /// v2.3.0：读“原文 + 本机覆盖”，改过的卡显示改后的字。
    @ViewBuilder
    private var answerBody: some View {
        if let mm = card.mindmap {
            MindmapSectionsView(block: overrides.effectiveMindmap(mm, cardId: card.id))
            if let koujue = overrides.effectiveKoujue(card), !koujue.isEmpty {
                NoteBlock(title: "口诀", text: koujue)
            }
            if let yihun = overrides.effectiveYihun(card), !yihun.isEmpty {
                NoteBlock(title: "易混", text: yihun)
            }
        } else {
            // 短卡（无导图）：全文直接显示，不设展开按钮（和网页同款）
            let detail = overrides.effectiveDetail(card)
            if !detail.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(detail.indices, id: \.self) { di in
                        HStack(alignment: .top, spacing: 6) {
                            Text("•").foregroundColor(AppTheme.blue)
                            Text(detail[di]).appFontSerif(15, .semibold)
                        }
                    }
                }
            }
            Text(overrides.effectiveBody(card))
                .appFontSerif(16, .semibold)
                .lineSpacing(4)
            if let yihun = overrides.effectiveYihun(card), !yihun.isEmpty {
                NoteBlock(title: "易混", text: yihun)
            }
            if let koujue = overrides.effectiveKoujue(card), !koujue.isEmpty {
                NoteBlock(title: "口诀", text: koujue)
            }
        }
    }

    // MARK: 翻页

    private func resetForNewCard() {
        dragOffset = 0
    }

    private func goTo(_ newIndex: Int) {
        guard newIndex >= 0, newIndex < cards.count, newIndex != index else { return }
        // v2.5.1：标注态翻页不退出——离开当前卡前先把文字改动与墨迹落盘
        //（等于自动点了「完成」），换卡后仍留在标注态，文字草稿按新卡重建。
        let stayingAnnotating = isAnnotating
        if stayingAnnotating {
            saveTextDraft()
            annotationHandle.flush()
            overlayState.flush()
        }
        slideEdge = newIndex > index ? .trailing : .leading
        withAnimation(.easeOut(duration: 0.22)) {
            dragOffset = 0
            index = newIndex
        }
        if stayingAnnotating {
            draft = Dictionary(uniqueKeysWithValues: editFields.map { ($0.key, $0.current) })
        }
    }

    // MARK: v2.3.0 编辑

    private func startEdit() {
        // v2.5.2：文字编辑栏已按用户要求舍弃——点「编辑」直接进标注（iPad）。
        // editSegment 固定 1，文字表单分支（editSegment == 0）永不触发；
        // 以前留下的文字覆盖仍生效，卡片上的「已编辑」可查看/恢复原文。
        editSegment = 1
        isEditing = true
    }

    /// 文字草稿落盘（与原文相同的字段不存覆盖；留空的字段按恢复原文处理）
    private func saveTextDraft() {
        for field in editFields {
            let value = draft[field.key] ?? field.current
            if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || value == field.base {
                overrides.setText(nil, cardId: card.id, field: field.key)
            } else {
                overrides.setText(value, cardId: card.id, field: field.key)
            }
        }
    }

    /// 完成：草稿落盘 + 墨迹立即落盘，然后退出编辑
    private func saveEdit() {
        saveTextDraft()
        annotationHandle.flush()
        overlayState.flush()
        isEditing = false
    }

    /// 取消：丢弃文字草稿；墨迹只丢弃最近 1s 内还没自动保存的笔触（已自动保存的留着）
    private func cancelEdit() {
        draft = [:]
        reloadToken += 1
        isEditing = false
    }

    /// 左右滑动：横向为主才接（竖向留给滚动）；左缘 30pt 内不接，让系统返回手势优先。
    /// v2.5.1：标注态也接这套滑动（手指横滑直接翻卡继续标注，不用点完成）。
    /// 笔的横向笔画也会走到这个手势，所以加落笔门闩：落笔序号在落笔瞬间就涨、
    /// 手指滑动涨不了——手势全程序号对不上或正在落笔，一律不翻页、不跟随偏移。
    /// 不依赖抬笔回调的时机（DidEndUsingTool 未必按时触发，见 PencilCanvasView 的补注）。
    private var drag: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .local)
            .onChanged { value in
                guard value.startLocation.x > 30 else { return }
                if dragStrokeSerial == nil { dragStrokeSerial = annotationHandle.strokeSerial }
                guard !annotationHandle.isDrawing,
                      annotationHandle.strokeSerial == dragStrokeSerial else {
                    dragOffset = 0
                    return
                }
                let dx = value.translation.width
                guard abs(dx) > abs(value.translation.height) else { return }
                dragOffset = dx
            }
            .onEnded { value in
                let serialAtStart = dragStrokeSerial
                dragStrokeSerial = nil
                guard value.startLocation.x > 30,
                      !annotationHandle.isDrawing,
                      annotationHandle.strokeSerial == serialAtStart else {
                    withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                    return
                }
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                if (dx < -100 || predicted < -220) && index < cards.count - 1 {
                    goTo(index + 1)
                } else if (dx > 100 || predicted > 220) && index > 0 {
                    goTo(index - 1)
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                }
            }
    }
}

// MARK: - 体育卡片详情翻页器（与教基翻页器同款：上一张/下一张 + 左右滑动）

struct TiyuCardPagerView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var progressStore: ProgressStore
    @EnvironmentObject var display: DisplaySettings
    @EnvironmentObject var overrides: CardOverridesStore
    let cards: [TiyuCard]
    @Binding var currentCardId: String?

    @State private var index: Int
    @State private var dragOffset: CGFloat = 0
    /// 本次滑动手势开始时的落笔序号（v2.5.1 翻页防误触：序号变了说明笔在画，不翻页）
    @State private var dragStrokeSerial: Int? = nil
    @State private var slideEdge: Edge = .trailing

    // MARK: v2.3.0 编辑状态（文字编辑 + iPad Pencil 标注，与教基翻页器同款）
    @State private var isEditing = false
    @State private var editSegment = 0 // 0 文字，1 标注（标注只 iPad）
    @State private var draft: [String: String] = [:]
    @State private var showOriginalSheet = false
    @State private var contentSize: CGSize = .zero
    @State private var scrollMinY: CGFloat = 0
    @StateObject private var annotationHandle = PencilCanvasHandle()
    @StateObject private var annotationSettings = AnnotationSettingsStore()
    @StateObject private var overlayState = AnnotationOverlayState()
    @State private var reloadToken = 0

    private var isPad: Bool { DeviceInfo.isPad }
    private var isAnnotating: Bool { isEditing && editSegment == 1 && isPad }

    /// 虚线/点线笔画：PencilKit 不支持，走覆盖层自绘（拦截层盖在画布上接手势）
    private var isDashedStrokeMode: Bool {
        isAnnotating && annotationSettings.currentTool.isInk
            && annotationSettings.currentPen.lineStyle != .solid
    }

    /// 自定义擦除：仅擦荧光笔 / 压感橡皮 / 擦除胶带其一开时，拦截层接手势（系统橡皮做不了）
    private var isCustomErase: Bool {
        guard isAnnotating, annotationSettings.currentTool == .eraser else { return false }
        let e = annotationSettings.settings.eraser
        return e.mode != .lasso && (e.onlyHighlighter || e.pressureSensitive || e.erasesOverlay)
    }

    private var eraseOptions: EraseOptions {
        let e = annotationSettings.settings.eraser
        return EraseOptions(onlyHighlighter: e.onlyHighlighter, erasesOverlay: e.erasesOverlay,
                            pressureSensitive: e.pressureSensitive, sensitivity: e.sensitivity,
                            pixelMode: e.mode == .pixel)
    }
    private var editFields: [EditableField] { tiyuEditableFields(card, store: overrides) }
    private var overriddenRows: [(label: String, base: String, edited: String)] {
        editFields.compactMap { field in
            guard let edited = overrides.text(cardId: card.id, field: field.key) else { return nil }
            return (label: field.label, base: field.base, edited: edited)
        }
    }

    private var card: TiyuCard { cards[index] }

    init(cards: [TiyuCard], initialCardId: String, currentCardId: Binding<String?>) {
        self.cards = cards
        self._currentCardId = currentCardId
        self._index = State(initialValue: cards.firstIndex(where: { $0.id == initialCardId }) ?? 0)
    }

    /// 给一张卡建翻页器：翻页范围是该卡所在小节的全部卡（文件顺序）。
    static func pager(for card: TiyuCard, contentStore: ContentStore, currentCardId: Binding<String?>) -> TiyuCardPagerView {
        TiyuCardPagerView(cards: contentStore.tiyuCards(subject: card.subject, subchapter: card.subchapter),
                          initialCardId: card.id, currentCardId: currentCardId)
    }

    /// TK-1031 这类判断题：答案在题干末尾的 √ / ×
    private var judgeMark: Bool? {
        guard card.kind == "tk_jdg" else { return nil }
        if card.title.hasSuffix("√") { return true }
        if card.title.hasSuffix("×") { return false }
        return nil
    }

    private var judgeStatement: String {
        var t = card.title
        if t.hasSuffix("√") || t.hasSuffix("×") { t = String(t.dropLast()) }
        return t
    }

    var body: some View {
        if cards.isEmpty {
            Text("本小节没有卡片")
                .appFont(15, .medium)
                .foregroundColor(AppTheme.secondaryText)
                .navigationTitle("学科体育")
                .navigationBarTitleDisplayMode(.inline)
        } else {
            GeometryReader { geo in
                ZStack {
                    VStack(spacing: 0) {
                        PrevNextBar(index: index, total: cards.count,
                                    onPrev: { goTo(index - 1) }, onNext: { goTo(index + 1) })
                            .disabled(isEditing && !isAnnotating)
                        ScrollView {
                            if isEditing && editSegment == 0 {
                                CardTextEditForm(fields: editFields, draft: $draft)
                            } else {
                                VStack(alignment: .leading, spacing: 16) {
                                    header
                                    answerBody
                                }
                                .appTextColor()
                                .padding(16)
                                .background(
                                    GeometryReader { g in
                                        Color.clear
                                            .preference(key: ContentSizeKey.self, value: g.size)
                                            .preference(key: ScrollOffsetKey.self, value: g.frame(in: .named("cardScroll")).minY)
                                    }
                                )
                            }
                        }
                        .coordinateSpace(name: "cardScroll")
                        .accessibilityIdentifier("tiyu.detailScroll")
                        .id(index)
                        .transition(.asymmetric(insertion: .move(edge: slideEdge).combined(with: .opacity),
                                                removal: .opacity))
                        .animation(.easeOut(duration: 0.22), value: index)
                        .offset(x: dragOffset)
                        .simultaneousGesture(drag, including: (isEditing && !isAnnotating) ? .none : .all)
                        .background(AppTheme.pageBackground)
                        .onPreferenceChange(ContentSizeKey.self) { contentSize = $0 }
                        .onPreferenceChange(ScrollOffsetKey.self) { scrollMinY = $0 }
                        .trackCardScrollOffset { scrollMinY = -$0 }
                        // v2.4.3：画布不再嵌在 ScrollView 里——它以 .overlay 盖在滚动视图上面当独立层，
                        // 触摸不再经过滚动视图；滚动偏移同步给它，墨迹始终对齐正文。
                        // 必须用 .overlay 而不是再包一层 ZStack：ZStack 会按最矮的孩子定高，
                        // 画布（内容同高）会把整页撑到 1500pt、滚动视图就不滚动了；.overlay 不参与父视图定高。
                        // 之前两版修法都没打中真凶（drawingPolicy / ScrollView 配置器）：
                        // 用户画的时候卡片也不滚动，说明触摸根本没到画布，也不是滚动视图在抢。
                        .overlay(alignment: .topLeading) {
                            if isAnnotating || overrides.hasAnnotation(card.id) {
                                let canvasSize = contentSize.width > 0 ? contentSize : geo.size
                                ZStack(alignment: .topLeading) {
                                    if isAnnotating {
                                        PencilCanvasView(cardId: card.id, store: overrides,
                                                         settings: annotationSettings, overlayState: overlayState,
                                                         reloadToken: reloadToken, width: canvasSize.width,
                                                         handle: annotationHandle,
                                                         onSwipeFlip: { next in goTo(next ? index + 1 : index - 1) })
                                            .frame(width: canvasSize.width, height: canvasSize.height)
                                        AnnotationOverlayView(state: overlayState, interactive: true)
                                    }
                                    if isAnnotating && (overlayState.creation != .none || isDashedStrokeMode) {
                                        OverlayCreationView(state: overlayState, settings: annotationSettings, size: canvasSize)
                                            .frame(width: canvasSize.width, height: canvasSize.height)
                                    }
                                    if isAnnotating && isCustomErase {
                                        EraseInterceptorView(handle: annotationHandle, options: eraseOptions, size: canvasSize)
                                            .frame(width: canvasSize.width, height: canvasSize.height)
                                    }
                                    // v2.4.0：阅读态也展示墨迹和覆盖层，不只在编辑页出现
                                    if !isAnnotating && overrides.hasAnnotation(card.id) {
                                        InkDisplayView(cardId: card.id, store: overrides,
                                                       width: canvasSize.width, reloadToken: reloadToken)
                                            .frame(width: canvasSize.width, height: canvasSize.height)
                                        AnnotationOverlayView(state: overlayState, interactive: false)
                                    }
                                }
                                // x 方向不用再偏：overlay 跟着 ScrollView 自身的 .offset(x: dragOffset) 一起走；
                                // y 方向按滚动偏移同步，墨迹对齐正文
                                .offset(y: scrollMinY)
                            }
                        }
                        .clipped()
                    }
                    .background(AppTheme.pageBackground)
                    if isAnnotating {
                        AnnotationToolbarView(settings: annotationSettings, overlayState: overlayState,
                                              handle: annotationHandle, containerSize: geo.size)
                    }
                    // 测试钩子（v2.4.7）：scrollMinY 暴露给 UI 测试，滚卡后应变负
                    Text("\(Int(scrollMinY))")
                        .font(.system(size: 1))
                        .opacity(0)
                        .accessibilityIdentifier("annotation.scrollOffset")
                }
            }
            .background(AppTheme.pageBackground)
            .navigationTitle(card.type)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isEditing {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("取消") { cancelEdit() }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("完成") { saveEdit() }
                            .appFont(14, .semibold)
                            .foregroundColor(AppTheme.blue)
                    }
                } else {
                    if isPad {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("编辑") { startEdit() }
                                .appFont(14, .semibold)
                                .foregroundColor(AppTheme.blue)
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        CompareToggleButton(ref: .tiyu(card))
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        CheckButton(checked: progressStore.isChecked(card.id)) {
                            progressStore.toggle(card.id)
                        }
                    }
                }
            }
            .onAppear {
                currentCardId = card.id
                annotationHandle.overlayState = overlayState
                overlayState.load(cardId: card.id, width: contentSize.width, store: overrides)
            }
            .onChange(of: index) { _ in
                resetForNewCard()
                currentCardId = card.id
                overlayState.load(cardId: card.id, width: contentSize.width, store: overrides)
            }
            .onChange(of: contentSize) { _ in
                // 旋转改宽度：覆盖层按比例缩放（墨迹由画布 sync 自己缩放）
                overlayState.load(cardId: card.id, width: contentSize.width, store: overrides)
            }
            .onChange(of: editSegment) { _ in
                // 离开标注段先落盘（画布随即销毁，防抖保存来不及）
                if editSegment != 1 {
                    annotationHandle.flush()
                    overlayState.flush()
                } else {
                    overlayState.load(cardId: card.id, width: contentSize.width, store: overrides)
                }
            }
            .sheet(isPresented: $showOriginalSheet) {
                EditedOriginalSheet(rows: overriddenRows) {
                    overrides.clearTextOverrides(cardId: card.id)
                }
            }
        }
    }

    /// 编辑模式顶部切换（iPad：文字/标注； iPhone：只有文字编辑）
    private var editSegmentBar: some View {
        Group {
            if isPad {
                Picker("编辑模式", selection: $editSegment) {
                    Text("文字").tag(0)
                    Text("标注").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(AppTheme.cardBackground)
            } else {
                Text("文字编辑")
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(AppTheme.cardBackground)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                StarBadge(stars: card.stars)
                AutoFreqKnowledgeBadge(knowledgeId: card.id,
                                       accessibilityId: "autofreq.knowledge.\(card.id)",
                                       jumpTitle: card.displayTitle)
                Text(card.type)
                    .appFont(12, .medium)
                    .foregroundColor(AppTheme.secondaryText)
                if !card.freq.isEmpty {
                    Text(card.freq)
                        .appFont(12, .semibold)
                        .foregroundColor(card.freq == "高频" ? .red : AppTheme.secondaryText)
                }
                if overrides.hasTextOverride(card.id) {
                    Button("已编辑") { showOriginalSheet = true }
                        .appFont(12, .semibold)
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange)
                        .cornerRadius(6)
                }
                Spacer()
                Text("\(card.subject) · \(card.subchapter)")
                    .appFont(12, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            }
            Text(card.kind == "tk_jdg" ? judgeStatement : card.displayTitle)
                .appFont(18, .bold)
        }
    }

    /// 答案区：v2.2.2 起全文直接显示，不收起。
    /// 判断题的题干是题目本身。
    /// v2.3.0：读“原文 + 本机覆盖”，改过的卡显示改后的字。
    @ViewBuilder
    private var answerBody: some View {
        if card.kind == "pd" {
            Text(card.statement ?? "")
                .appFontSerif(16, .semibold)
            Text((card.correct ?? false) ? "√ 正确" : "× 错误")
                .appFont(16, .bold)
                .foregroundColor((card.correct ?? false) ? .green : .red)
            if let exp = overrides.effectiveExplanation(card), !exp.isEmpty {
                Text(exp)
                    .appFontSerif(15, .semibold)
                    .lineSpacing(4)
            }
            if let src = card.source, !src.isEmpty,
               let srcCard = contentStore.tiyuCard(id: src) {
                NavigationLink(destination: TiyuCardPagerView.pager(for: srcCard, contentStore: contentStore, currentCardId: .constant(nil))) {
                    Text("改编自：" + srcCard.displayTitle)
                        .appFont(13, .medium)
                        .foregroundColor(AppTheme.blue)
                }
            }
        } else if card.kind == "tk_jdg" {
            if let mark = judgeMark {
                Text(mark ? "√ 正确" : "× 错误")
                    .appFont(16, .bold)
                    .foregroundColor(mark ? .green : .red)
            }
        } else if let mm = card.mindmap {
            MindmapSectionsView(block: overrides.effectiveMindmap(mm, cardId: card.id))
            if let mnem = overrides.effectiveMnem(card), !mnem.isEmpty {
                NoteBlock(title: "口诀", text: mnem)
            }
        } else if let lines = card.lines, !lines.isEmpty {
            AnswerLinesView(lines: overrides.effectiveLines(lines, cardId: card.id))
        } else if !overrides.effectiveAnswer(card).isEmpty {
            Text(overrides.effectiveAnswer(card))
                .appFontSerif(16, .semibold)
                .lineSpacing(4)
        } else {
            Text("这道题的答案在原资料里就是空的（和网页上一样），等你用书核对后再补。")
                .appFont(13, .medium)
                .foregroundColor(AppTheme.secondaryText)
        }
        // 以下是不进答案区的附加块。
        if let warn = overrides.effectiveWarn(card), !warn.isEmpty {
            Text(warn)
                .appFontSerif(14, .semibold)
                .padding(12)
                .background(AppTheme.warnBackground)
                .cornerRadius(10)
        }
        if card.mindmap == nil,
           let mnem = overrides.effectiveMnem(card), !mnem.isEmpty {
            NoteBlock(title: "口诀", text: mnem)
        }
        if let pits = card.pitfalls, !pits.isEmpty {
            PitfallsView(pitfalls: pits)
        }
        if let kp = card.knowledgePoint, !kp.isEmpty {
            Text("知识点：" + kp)
                .appFontSerif(14, .semibold)
                .foregroundColor(AppTheme.secondaryText)
        }
        if let related = card.relatedIds, !related.isEmpty {
            relatedLinks(related)
        }
        // v2.13.11：运动解剖/生理卡嵌 3D 模型（默认折叠，不打扰背诵）
        if let atlasLink = AtlasCardLink.link(for: card) {
            AtlasCardEmbedView(link: atlasLink)
        }
    }

    private func relatedLinks(_ ids: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("相关主观题")
                .appFont(14, .bold)
            ForEach(ids, id: \.self) { rid in
                if let rc = contentStore.tiyuCard(id: "zg-" + rid) {
                    NavigationLink(destination: TiyuCardPagerView.pager(for: rc, contentStore: contentStore, currentCardId: .constant(nil))) {
                        Text(rc.title)
                            .appFont(13, .medium)
                            .foregroundColor(AppTheme.blue)
                    }
                }
            }
        }
    }

    // MARK: 翻页

    private func resetForNewCard() {
        dragOffset = 0
    }

    private func goTo(_ newIndex: Int) {
        guard newIndex >= 0, newIndex < cards.count, newIndex != index else { return }
        // v2.5.1：标注态翻页不退出——离开当前卡前先把文字改动与墨迹落盘
        //（等于自动点了「完成」），换卡后仍留在标注态，文字草稿按新卡重建。
        let stayingAnnotating = isAnnotating
        if stayingAnnotating {
            saveTextDraft()
            annotationHandle.flush()
            overlayState.flush()
        }
        slideEdge = newIndex > index ? .trailing : .leading
        withAnimation(.easeOut(duration: 0.22)) {
            dragOffset = 0
            index = newIndex
        }
        if stayingAnnotating {
            draft = Dictionary(uniqueKeysWithValues: editFields.map { ($0.key, $0.current) })
        }
    }

    // MARK: v2.3.0 编辑（与教基翻页器同款）

    private func startEdit() {
        // v2.5.2：文字编辑栏已按用户要求舍弃——点「编辑」直接进标注（iPad）。
        // editSegment 固定 1，文字表单分支（editSegment == 0）永不触发；
        // 以前留下的文字覆盖仍生效，卡片上的「已编辑」可查看/恢复原文。
        editSegment = 1
        isEditing = true
    }

    /// 文字草稿落盘（与原文相同的字段不存覆盖；留空的字段按恢复原文处理）
    private func saveTextDraft() {
        for field in editFields {
            let value = draft[field.key] ?? field.current
            if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || value == field.base {
                overrides.setText(nil, cardId: card.id, field: field.key)
            } else {
                overrides.setText(value, cardId: card.id, field: field.key)
            }
        }
    }

    /// 完成：草稿落盘 + 墨迹立即落盘，然后退出编辑
    private func saveEdit() {
        saveTextDraft()
        annotationHandle.flush()
        overlayState.flush()
        isEditing = false
    }

    /// 取消：丢弃文字草稿；墨迹只丢弃最近 1s 内还没自动保存的笔触（已自动保存的留着）
    private func cancelEdit() {
        draft = [:]
        reloadToken += 1
        isEditing = false
    }

    /// 左右滑动：横向为主才接（竖向留给滚动）；左缘 30pt 内不接，让系统返回手势优先。
    /// v2.5.1：标注态也接这套滑动（手指横滑直接翻卡继续标注，不用点完成）。
    /// 笔的横向笔画也会走到这个手势，所以加落笔门闩：落笔序号在落笔瞬间就涨、
    /// 手指滑动涨不了——手势全程序号对不上或正在落笔，一律不翻页、不跟随偏移。
    /// 不依赖抬笔回调的时机（DidEndUsingTool 未必按时触发，见 PencilCanvasView 的补注）。
    private var drag: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .local)
            .onChanged { value in
                guard value.startLocation.x > 30 else { return }
                if dragStrokeSerial == nil { dragStrokeSerial = annotationHandle.strokeSerial }
                guard !annotationHandle.isDrawing,
                      annotationHandle.strokeSerial == dragStrokeSerial else {
                    dragOffset = 0
                    return
                }
                let dx = value.translation.width
                guard abs(dx) > abs(value.translation.height) else { return }
                dragOffset = dx
            }
            .onEnded { value in
                let serialAtStart = dragStrokeSerial
                dragStrokeSerial = nil
                guard value.startLocation.x > 30,
                      !annotationHandle.isDrawing,
                      annotationHandle.strokeSerial == serialAtStart else {
                    withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                    return
                }
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                if (dx < -100 || predicted < -220) && index < cards.count - 1 {
                    goTo(index + 1)
                } else if (dx > 100 || predicted > 220) && index > 0 {
                    goTo(index - 1)
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                }
            }
    }
}

// MARK: - 人物详情翻页器（v2.2.1：与教基/体育翻页器同款：上一张/下一张 + 左右滑动）
//
// 人物详情此前是单页（FigureDetailView），无切换；v2.2.1 起按当前视图的列表翻页：
// 时间线按当前筛选后的列表、分类按该子类、流派按该组、iPad 网格按时间线列表。
// 人物没有背过勾选，切卡只换内容；返回只弹一层，回列表原位置。

struct FigureDetailPagerView: View {
    let figures: [Figure]
    @Binding var currentFigureId: String?

    @State private var index: Int
    @State private var dragOffset: CGFloat = 0
    @State private var slideEdge: Edge = .trailing

    private var figure: Figure { figures[index] }

    init(figures: [Figure], initialFigureId: String, currentFigureId: Binding<String?>) {
        self.figures = figures
        self._currentFigureId = currentFigureId
        self._index = State(initialValue: figures.firstIndex(where: { $0.id == initialFigureId }) ?? 0)
    }

    var body: some View {
        if figures.isEmpty {
            Text("没有人物")
                .appFont(15, .medium)
                .foregroundColor(AppTheme.secondaryText)
                .navigationTitle("人物总表")
                .navigationBarTitleDisplayMode(.inline)
        } else {
            VStack(spacing: 0) {
                PrevNextBar(index: index, total: figures.count,
                            onPrev: { goTo(index - 1) }, onNext: { goTo(index + 1) })
                FigureDetailView(figure: figure)
                    .id(index)
                    .transition(.asymmetric(insertion: .move(edge: slideEdge).combined(with: .opacity),
                                            removal: .opacity))
                    .animation(.easeOut(duration: 0.22), value: index)
                    .offset(x: dragOffset)
                    .simultaneousGesture(drag)
            }
            .background(AppTheme.pageBackground)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    CompareToggleButton(ref: .figure(figure))
                }
            }
            .onAppear { currentFigureId = figure.id }
            .onChange(of: index) { _ in
                dragOffset = 0
                currentFigureId = figure.id
            }
        }
    }

    private func goTo(_ newIndex: Int) {
        guard newIndex >= 0, newIndex < figures.count, newIndex != index else { return }
        slideEdge = newIndex > index ? .trailing : .leading
        withAnimation(.easeOut(duration: 0.22)) {
            dragOffset = 0
            index = newIndex
        }
    }

    /// 左右滑动：横向为主才接（竖向留给滚动）；左缘 30pt 内不接，让系统返回手势优先。
    private var drag: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .local)
            .onChanged { value in
                guard value.startLocation.x > 30 else { return }
                let dx = value.translation.width
                guard abs(dx) > abs(value.translation.height) else { return }
                dragOffset = dx
            }
            .onEnded { value in
                guard value.startLocation.x > 30 else {
                    withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                    return
                }
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                if (dx < -100 || predicted < -220) && index < figures.count - 1 {
                    goTo(index + 1)
                } else if (dx > 100 || predicted > 220) && index > 0 {
                    goTo(index - 1)
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { dragOffset = 0 }
                }
            }
    }
}
