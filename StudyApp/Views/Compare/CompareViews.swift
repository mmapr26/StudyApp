import SwiftUI
import UniformTypeIdentifiers

// MARK: - 卡片对比（用户 2026-12-10 拍板方案 + 两次改定）
//
// 入口：卡片右上角/行内「对比」小图标加入对比篮（上限 6 张），底部浮动细栏
// 显示已选，选够 2 张点「开始对比」进对比页；篮子退出对比页后保留。
// 对比页两种排列，右上角段控切换、选择记住：
// - 分栏（默认）：等宽分栏横滑带——2 张拉宽占满、3 张平分、4–6 张每栏约
//   340pt 横向滑动；栏头吸顶固定；分节按并集对位，缺的分节标「无此项」；
//   同步滚动开关默认开（关掉后各栏独立滚）。窄屏（iPhone 竖屏）改顶部
//   页签 + 左右滑动切换，分节顺序仍按并集对位。
// - 网格：卡片平铺成格（宽屏 2 张 1×2、3 张一行 3 列、4 张 2×2、5–6 张
//   3×2；窄屏 2 列上下滚），每格独立滚动看全文，不做同步与对位。
// 栏头操作：× 移出、点名字换卡、长按拖动换位。只用卡片原文，不生成内容。

enum CompareLayoutMode: String {
    case columns
    case grid
}

// MARK: - 对比小图标按钮（卡片/行/搜索结果共用）

struct CompareToggleButton: View {
    @EnvironmentObject var basket: CompareBasketStore
    @EnvironmentObject var contentStore: ContentStore
    let ref: CompareItemRef

    private var inBasket: Bool { basket.contains(ref) }

    var body: some View {
        Button {
            contentStore.ensureFullContent()
            basket.toggle(ref)
        } label: {
            Image(systemName: inBasket ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
                .appFont(17, .semibold)
                .foregroundColor(inBasket ? AppTheme.blue : AppTheme.secondaryText)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("compare.toggle.\(ref.refKey)")
        .accessibilityLabel(inBasket ? "移出对比" : "加入对比")
    }
}

// MARK: - 底部浮动对比篮细栏

struct CompareBasketBar: View {
    @EnvironmentObject var basket: CompareBasketStore
    let onStart: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "rectangle.split.2x1")
                .appFont(15, .semibold)
                .foregroundColor(AppTheme.blue)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(basket.refs) { ref in
                        HStack(spacing: 4) {
                            Text(ref.title)
                                .appFont(13, .semibold)
                                .lineLimit(1)
                            Button {
                                basket.remove(refKey: ref.refKey)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .appFont(13, .semibold)
                                    .foregroundColor(AppTheme.secondaryText)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("compare.chip.remove.\(ref.refKey)")
                            .accessibilityLabel("移出 \(ref.title)")
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(AppTheme.noteBackground)
                        .cornerRadius(10)
                    }
                }
            }
            Text("\(basket.refs.count)/\(CompareBasketStore.maxCount)")
                .appFont(12, .medium)
                .foregroundColor(AppTheme.secondaryText)
            Button(action: onStart) {
                Text("开始对比")
                    .appFont(14, .bold)
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(basket.refs.count >= 2 ? AppTheme.blue : AppTheme.secondaryText.opacity(0.5))
                    .cornerRadius(10)
            }
            .buttonStyle(.plain)
            .disabled(basket.refs.count < 2)
            .accessibilityIdentifier("compare.start")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(AppTheme.cardBackground)
        .cornerRadius(14)
        .shadow(color: Color.black.opacity(0.18), radius: 10, x: 0, y: 3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("compare.basketBar")
    }
}

// MARK: - 对比页

struct CompareView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var basket: CompareBasketStore
    @EnvironmentObject var overrides: CardOverridesStore
    @EnvironmentObject var savedCompares: SavedCompareStore
    @Environment(\.dismiss) private var dismiss

    /// 排列模式（记住上次选择，下次进对比页保持）。
    @AppStorage("compare.layoutMode") private var layoutModeRaw = CompareLayoutMode.columns.rawValue
    /// 同步滚动（仅分栏模式；默认开）。
    @State private var syncScroll = true
    /// 正在换卡的栏下标（nil = 没在换卡）。
    @State private var replaceIndex: Int?
    /// 窄屏页签模式当前看的卡。
    @State private var tabRefKey: String?
    /// 保存对比表单（自动名预填，可改名）。
    @State private var showSaveSheet = false
    @State private var saveName = ""

    private var layoutMode: CompareLayoutMode {
        CompareLayoutMode(rawValue: layoutModeRaw) ?? .columns
    }

    private var cards: [CompareCardContent] {
        basket.refs.compactMap {
            resolveCompareContent(ref: $0, contentStore: contentStore, overrides: overrides)
        }
    }

    private var headings: [String] { compareAlignedHeadings(cards) }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            content
        }
        .background(AppTheme.pageBackground)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("compare.page")
        .onAppear { contentStore.ensureFullContent() }
        .sheet(isPresented: $showSaveSheet) {
            NavigationStack {
                Form {
                    Section("对比名字") {
                        TextField("名字", text: $saveName)
                            .accessibilityIdentifier("compare.saveNameField")
                    }
                    Section {
                        Text(basket.refs.map { $0.title }.joined(separator: " · "))
                            .appFont(13, .medium)
                            .foregroundColor(AppTheme.secondaryText)
                        Text("排列模式：\(layoutMode == .grid ? "网格" : "分栏")")
                            .appFont(13, .medium)
                            .foregroundColor(AppTheme.secondaryText)
                    } header: {
                        Text("本次对比")
                    }
                }
                .navigationTitle("保存此次对比")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showSaveSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            savedCompares.save(name: saveName, refs: basket.refs, modeRaw: layoutModeRaw)
                            showSaveSheet = false
                        }
                        .accessibilityIdentifier("compare.saveConfirm")
                    }
                }
            }
        }
        .sheet(item: Binding(
            get: { replaceIndex.map { ReplaceTarget(index: $0) } },
            set: { replaceIndex = $0?.index }
        )) { target in
            if basket.refs.indices.contains(target.index) {
                CompareReplacePicker(kind: basket.refs[target.index].kind) { newRef in
                    basket.replace(at: target.index, with: newRef)
                }
            }
        }
    }

    private struct ReplaceTarget: Identifiable {
        let index: Int
        var id: Int { index }
    }

    // MARK: 顶栏（完成 / 标题 / 同步滚动 / 分栏-网格段控）

    private var topBar: some View {
        HStack(spacing: 10) {
            Button("完成") { dismiss() }
                .appFont(15, .semibold)
                .foregroundColor(AppTheme.blue)
                .accessibilityIdentifier("compare.close")
            Text("卡片对比")
                .appFont(17, .bold)
            Spacer()
            // 同步滚动只对分栏横滑带（宽屏）有意义；窄屏页签模式不显示，
            // 也免得 iPhone 顶栏挤爆。
            if layoutMode == .columns && DeviceInfo.isPad {
                HStack(spacing: 6) {
                    Text("同步滚动")
                        .appFont(13, .medium)
                        .foregroundColor(AppTheme.secondaryText)
                    Toggle("同步滚动", isOn: $syncScroll)
                        .labelsHidden()
                        .accessibilityIdentifier("compare.syncToggle")
                }
            }
            FontSettingsButton()
            Button("保存") {
                saveName = SavedCompareStore.autoName(for: basket.refs)
                showSaveSheet = true
            }
            .appFont(15, .semibold)
            .foregroundColor(AppTheme.blue)
            .disabled(basket.refs.count < 2)
            .accessibilityIdentifier("compare.save")
            Picker("排列", selection: Binding(
                get: { layoutMode },
                set: { layoutModeRaw = $0.rawValue }
            )) {
                Text("分栏").tag(CompareLayoutMode.columns)
                Text("网格").tag(CompareLayoutMode.grid)
            }
            .pickerStyle(.segmented)
            .frame(width: 118)
            .accessibilityIdentifier("compare.modePicker")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.cardBackground)
    }

    // MARK: 主体（按模式与宽度分发）

    @ViewBuilder
    private var content: some View {
        if cards.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "rectangle.split.2x1")
                    .appFont(34)
                    .foregroundColor(AppTheme.secondaryText)
                Text(basket.refs.isEmpty ? "对比篮是空的" : "卡片内容加载中…")
                    .appFont(15, .medium)
                    .foregroundColor(AppTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { geo in
                if layoutMode == .grid {
                    gridLayout(geo: geo)
                } else if geo.size.width >= 600 {
                    stripLayout(geo: geo)
                } else {
                    tabLayout
                }
            }
        }
    }

    // MARK: 分栏模式（等宽横滑带 + 吸顶栏头）

    private func columnWidth(viewport: CGFloat, count: Int, spacing: CGFloat) -> CGFloat {
        if count <= 3 {
            return max(200, (viewport - 32 - spacing * CGFloat(count - 1)) / CGFloat(count))
        }
        return 340
    }

    private func stripLayout(geo: GeometryProxy) -> some View {
        let spacing: CGFloat = 12
        let count = cards.count
        let colW = columnWidth(viewport: geo.size.width, count: count, spacing: spacing)
        let totalW = 32 + colW * CGFloat(count) + spacing * CGFloat(count - 1)
        return ScrollView(.horizontal, showsIndicators: false) {
            VStack(spacing: 0) {
                headerRow(colW: colW, spacing: spacing)
                Divider()
                if syncScroll {
                    ScrollView {
                        sectionRows(colW: colW, spacing: spacing)
                    }
                } else {
                    HStack(alignment: .top, spacing: spacing) {
                        ForEach(cards) { card in
                            independentColumn(card: card, colW: colW)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .frame(width: max(totalW, geo.size.width), height: geo.size.height)
        }
        .background(AppTheme.pageBackground)
    }

    /// 吸顶栏头行：名字（点按换卡）+ 星级 + ×；长按拖动换位。
    private func headerRow(colW: CGFloat, spacing: CGFloat) -> some View {
        HStack(alignment: .top, spacing: spacing) {
            ForEach(cards.indices, id: \.self) { idx in
                headerCell(card: cards[idx], index: idx)
                    .frame(width: colW)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(AppTheme.cardBackground)
    }

    private func headerCell(card: CompareCardContent, index: Int) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Button {
                replaceIndex = index
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(card.title)
                        .appFont(15, .bold)
                        .foregroundColor(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    StarBadge(stars: card.stars)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("compare.columnReplace.\(card.ref.refKey)")
            .accessibilityLabel("换一张卡，当前 \(card.title)")
            Spacer(minLength: 0)
            Button {
                basket.remove(refKey: card.ref.refKey)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .appFont(17, .semibold)
                    .foregroundColor(AppTheme.secondaryText)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("compare.columnRemove.\(card.ref.refKey)")
            .accessibilityLabel("移出 \(card.title)")
        }
        .onDrag {
            NSItemProvider(object: card.ref.refKey as NSString)
        }
        .onDrop(of: [.text], delegate: CompareColumnDropDelegate(targetIndex: index, basket: basket))
    }

    /// 同步滚动时的对位分节行：一节一行，节标题通栏，下面各卡该节内容并排。
    private func sectionRows(colW: CGFloat, spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(headings, id: \.self) { heading in
                VStack(alignment: .leading, spacing: 8) {
                    Text(heading)
                        .appFont(14, .bold)
                        .foregroundColor(AppTheme.blue)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(alignment: .top, spacing: spacing) {
                        ForEach(cards) { card in
                            sectionCell(card: card, heading: heading)
                                .frame(width: colW, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                Divider()
            }
        }
    }

    /// 独立滚动的单栏（同步关时）：分节按并集顺序在本栏内纵排，缺的标无此项。
    private func independentColumn(card: CompareCardContent, colW: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(headings, id: \.self) { heading in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(heading)
                            .appFont(14, .bold)
                            .foregroundColor(AppTheme.blue)
                        sectionCell(card: card, heading: heading)
                    }
                }
            }
            .frame(width: colW, alignment: .leading)
            .padding(.vertical, 10)
        }
    }

    /// 一格内容：该卡该节的原文行；没有这一节 → 「无此项」。
    @ViewBuilder
    private func sectionCell(card: CompareCardContent, heading: String) -> some View {
        if let lines = card.lines(for: heading), !lines.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(lines.indices, id: \.self) { i in
                    Text(lines[i])
                        .appFontSerif(14, .semibold)
                        .lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else {
            Text("无此项")
                .appFont(13, .medium)
                .foregroundColor(AppTheme.secondaryText)
        }
    }

    // MARK: 窄屏页签模式（顶部页签 + 左右滑动；分节按并集对位）

    private var tabLayout: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(cards) { card in
                        let selected = (tabRefKey ?? cards.first?.ref.refKey) == card.ref.refKey
                        Button {
                            tabRefKey = card.ref.refKey
                        } label: {
                            Text(card.title)
                                .appFont(14, .semibold)
                                .foregroundColor(selected ? .white : AppTheme.blue)
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selected ? AppTheme.blue : AppTheme.noteBackground)
                                .cornerRadius(12)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("compare.tab.\(card.ref.refKey)")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            TabView(selection: Binding(
                get: { tabRefKey ?? cards.first?.ref.refKey ?? "" },
                set: { tabRefKey = $0 }
            )) {
                ForEach(cards) { card in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 8) {
                                Text(card.title)
                                    .appFont(16, .bold)
                                StarBadge(stars: card.stars)
                                Spacer()
                                Button {
                                    basket.remove(refKey: card.ref.refKey)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .appFont(17, .semibold)
                                        .foregroundColor(AppTheme.secondaryText)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("compare.columnRemove.\(card.ref.refKey)")
                                .accessibilityLabel("移出 \(card.title)")
                            }
                            ForEach(headings, id: \.self) { heading in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(heading)
                                        .appFont(14, .bold)
                                        .foregroundColor(AppTheme.blue)
                                    sectionCell(card: card, heading: heading)
                                }
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .tag(card.ref.refKey)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
    }

    // MARK: 网格模式（平铺；每格独立滚动看全文，不对位）

    private func gridLayout(geo: GeometryProxy) -> some View {
        let count = cards.count
        if geo.size.width >= 600 {
            // 宽屏：2 张 1×2、3 张一行 3 列、4 张 2×2、5–6 张 3 列 2 行，铺满整屏不外滚
            let cols = count <= 3 ? count : (count == 4 ? 2 : 3)
            let rows = Int(ceil(Double(count) / Double(cols)))
            return AnyView(
                VStack(spacing: 12) {
                    ForEach(0..<rows, id: \.self) { row in
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(0..<cols, id: \.self) { col in
                                let idx = row * cols + col
                                if idx < count {
                                    gridCell(card: cards[idx], index: idx)
                                } else {
                                    Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
                .padding(16)
            )
        }
        // 窄屏：2 列，整页上下滚；每格固定高、格内独立滚
        return AnyView(
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(cards.indices, id: \.self) { idx in
                        gridCell(card: cards[idx], index: idx)
                            .frame(height: 320)
                    }
                }
                .padding(16)
            }
        )
    }

    private func gridCell(card: CompareCardContent, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            headerCell(card: card, index: index)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(card.sections) { section in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(section.heading)
                                .appFont(13, .bold)
                                .foregroundColor(AppTheme.blue)
                            ForEach(section.lines.indices, id: \.self) { i in
                                Text(section.lines[i])
                                    .appFontSerif(14, .semibold)
                                    .lineSpacing(3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .studyCard()
        .accessibilityIdentifier("compare.gridCell.\(card.ref.refKey)")
    }
}

// MARK: - 栏头拖动换位

struct CompareColumnDropDelegate: DropDelegate {
    let targetIndex: Int
    let basket: CompareBasketStore

    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let key = object as? String else { return }
            DispatchQueue.main.async {
                if let from = basket.refs.firstIndex(where: { $0.refKey == key }) {
                    basket.move(from: from, to: targetIndex)
                }
            }
        }
        return true
    }
}

// MARK: - 「对比」目录入口（目录侧栏顶部：搜索框下方、章节列表上方）
//
// 教基/体育目录共用同一个已保存对比目录（跨板块混选也存这里）。

struct SavedComparesEntry: View {
    @EnvironmentObject var savedCompares: SavedCompareStore
    @State private var showList = false

    var body: some View {
        Button {
            showList = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.split.2x1")
                    .appFont(14, .semibold)
                    .foregroundColor(AppTheme.blue)
                Text("对比")
                    .appFont(15, .semibold)
                    .foregroundColor(.primary)
                Spacer()
                Text(savedCompares.items.isEmpty ? "暂无保存" : "\(savedCompares.items.count) 条")
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.secondaryText)
                Image(systemName: "chevron.right")
                    .appFont(12, .semibold)
                    .foregroundColor(AppTheme.secondaryText)
            }
            // 目录连续排布：不再是蓝底圆角块，与章节行同款连续行
            // ——同边距由调用方给，内容高补到 28 保点按区、无额外空白。
            .frame(minHeight: 28)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("compare.savedEntry")
        .sheet(isPresented: $showList) {
            SavedComparesView()
        }
    }
}

// MARK: - 已保存对比列表（点一条恢复当时的组合 + 模式；可删除/改名）

struct SavedComparesView: View {
    @EnvironmentObject var savedCompares: SavedCompareStore
    @EnvironmentObject var basket: CompareBasketStore
    @Environment(\.dismiss) private var dismiss
    @State private var renaming: SavedCompare?
    @State private var renameText = ""

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var body: some View {
        NavigationStack {
            Group {
                if savedCompares.items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "rectangle.split.2x1")
                            .appFont(34)
                            .foregroundColor(AppTheme.secondaryText)
                        Text("还没有保存的对比")
                            .appFont(15, .semibold)
                        Text("在对比页点「保存」，就能把这次对比存到这里，下次点开直接接着看。")
                            .appFont(13, .medium)
                            .foregroundColor(AppTheme.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(savedCompares.items) { item in
                            Button {
                                restore(item)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name)
                                        .appFont(15, .semibold)
                                        .foregroundColor(.primary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text("\(item.refs.count) 张卡 · \(item.modeRaw == CompareLayoutMode.grid.rawValue ? "网格" : "分栏") · \(Self.dateFormatter.string(from: item.createdAt))")
                                        .appFont(12, .medium)
                                        .foregroundColor(AppTheme.secondaryText)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("compare.saved.row.\(item.id.uuidString)")
                            .swipeActions(edge: .trailing) {
                                Button("删除", role: .destructive) {
                                    savedCompares.delete(id: item.id)
                                }
                                Button("改名") {
                                    renameText = item.name
                                    renaming = item
                                }
                                .tint(AppTheme.blue)
                            }
                        }
                    }
                    .pageListStyle()
                }
            }
            .navigationTitle("对比")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .alert("改名", isPresented: Binding(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } }
            )) {
                TextField("名字", text: $renameText)
                Button("保存") {
                    if let renaming {
                        savedCompares.rename(id: renaming.id, name: renameText)
                    }
                    renaming = nil
                }
                Button("取消", role: .cancel) { renaming = nil }
            }
        }
    }

    /// 恢复：先关本列表，等关闭动画走完再让 ContentView 打开对比页（防双层呈现冲突）。
    private func restore(_ item: SavedCompare) {
        dismiss()
        let refs = item.refs
        let modeRaw = item.modeRaw
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            basket.restore(refs: refs, modeRaw: modeRaw)
        }
    }
}

// MARK: - 换卡选择器（点栏头名字打开；只列同类卡，带搜索）

struct CompareReplacePicker: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var basket: CompareBasketStore
    @Environment(\.dismiss) private var dismiss
    let kind: CompareItemKind
    let onPick: (CompareItemRef) -> Void
    @State private var query = ""

    private var q: String { query.lowercased().trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            List {
                switch kind {
                case .figure:
                    ForEach(contentStore.allFigures.filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.identity.lowercased().contains(q) }) { figure in
                        row(ref: .figure(figure), subtitle: figure.identity)
                    }
                case .beisong:
                    ForEach(contentStore.content?.beisong.chapters ?? []) { chapter in
                        let matched = chapter.cards.filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.body.lowercased().contains(q) }
                        if !matched.isEmpty {
                            Section(chapter.title) {
                                ForEach(matched) { card in
                                    row(ref: .beisong(card), subtitle: card.exam)
                                }
                            }
                        }
                    }
                case .tiyu:
                    ForEach(contentStore.content?.tiyu.subjects ?? []) { subject in
                        ForEach(subject.subchapters) { sub in
                            let matched = contentStore.tiyuCards(ids: sub.cardIds)
                                .filter { q.isEmpty || $0.displayTitle.lowercased().contains(q) }
                            if !matched.isEmpty {
                                Section("\(subject.name) · \(sub.name)") {
                                    ForEach(matched) { card in
                                        row(ref: .tiyu(card), subtitle: card.type)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .pageListStyle()
            .navigationTitle("换一张卡")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "搜卡片")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear { contentStore.ensureFullContent() }
        }
    }

    private func row(ref: CompareItemRef, subtitle: String) -> some View {
        let alreadyIn = basket.contains(ref)
        return Button {
            onPick(ref)
            dismiss()
        } label: {
            HStack(spacing: 8) {
                StarBadge(stars: ref.stars)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ref.title)
                        .appFont(15, .semibold)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .appFont(12, .medium)
                            .foregroundColor(AppTheme.secondaryText)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if alreadyIn {
                    Text("已在对比中")
                        .appFont(12, .medium)
                        .foregroundColor(AppTheme.secondaryText)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(alreadyIn)
    }
}
