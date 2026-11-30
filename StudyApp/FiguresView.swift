import SwiftUI

// MARK: - 人物总表（198 位）：时间线 / 分类 两种视图
// 肖像有图显示图，无图显示首字占位，绝不编图、不用 AI 图顶。
// 分类目录：网页 v18.6/18.7 同款——7 大类 + 21 子类；点类名跳到该类区块，
// 点子类名跳到该子类区块；搜人物时目录跟着过滤（无匹配的类/子类隐藏）。
// 纯 UI，不改 content.json 数据。

// MARK: - 分类目录共享状态（人物页 ↔ 教基侧栏）

/// 人物页是否正在显示、人物搜索词、目录跳转请求。
/// 由 BeisongView 持有（@StateObject），经 environmentObject 传给 FiguresView；
/// iPad 上目录放在教基左栏人物条目之下，点目录行靠它让右侧内容跳转。
final class FiguresDirectoryState: ObservableObject {
    @Published var searchText = ""
    @Published var figuresVisible = false
    @Published var jumpTarget: FigureJumpTarget?
    @Published var jumpNonce = 0

    func requestJump(_ target: FigureJumpTarget) {
        jumpTarget = target
        jumpNonce += 1
    }
}

struct FigureJumpTarget: Equatable {
    enum Kind { case category, subcategory }
    let kind: Kind
    let categoryId: String
    let subcategoryCode: String?

    /// 子类区块的滚动锚点（行 id，List 里滚动最稳）。
    var scrollId: String {
        switch kind {
        case .category: return "cat-\(categoryId)"
        case .subcategory: return "sub-\(categoryId)-\(subcategoryCode ?? "")"
        }
    }
}

// MARK: - 目录数据（与分类列表同一套过滤）

/// 子类显示名：content.json 里只有代码（1a/2b…），显示名是 UI 文案，
/// 来源与网页一致：figures_classified_v17 分类整理（21 个子类名，人数与数据核对过）。
private let figureSubcategoryNames: [String: String] = [
    "1a": "教育的本质与定义", "1b": "教育目的论", "1c": "教育功能与终身教育",
    "2a": "人性论与内发外铄之争", "2b": "认知发展与道德发展", "2c": "智力、个性与情绪智力",
    "3a": "教学思想与教学论", "3b": "课程理论", "3c": "教学组织形式与教学模式",
    "4a": "学习理论流派", "4b": "学习动机与归因", "4c": "学习迁移、学习策略与问题解决",
    "5a": "心理学流派", "5b": "认知过程", "5c": "情绪、情感与意志",
    "6a": "德育理论与德育方法", "6b": "道德发展与品德心理", "6c": "社会心理",
    "7a": "教师角色与专业发展", "7b": "师生关系与课堂管理", "7c": "班级管理与班主任",
]

struct FigureDirectorySubcategory: Identifiable {
    var id: String { code }
    let code: String
    let name: String
    let figures: [Figure]
    var count: Int { figures.count }
}

struct FigureDirectoryGroup: Identifiable {
    var id: String { category.categoryId }
    let category: FigureCategory
    let subcategories: [FigureDirectorySubcategory]
    var count: Int { subcategories.reduce(0) { $0 + $1.count } }
}

/// 人物是否命中查询词（姓名 / 关键词 / 身份）。
func figureMatches(_ figure: Figure, query q: String) -> Bool {
    figure.name.lowercased().contains(q)
        || figure.keywords.joined(separator: " ").lowercased().contains(q)
        || figure.identity.lowercased().contains(q)
}

/// 按查询词过滤后的分类目录：无匹配人物的类与子类直接去掉（与网页搜题过滤一致）。
/// 子类顺序按人物在数据里首次出现的顺序；分类列表与目录共用这一份数据。
func figureDirectoryGroups(content: StudyContent?, query: String) -> [FigureDirectoryGroup] {
    guard let categories = content?.figures.categories else { return [] }
    let q = query.lowercased().trimmingCharacters(in: .whitespaces)
    let searching = !q.isEmpty
    return categories.compactMap { cat in
        let figs = searching ? cat.figures.filter { figureMatches($0, query: q) } : cat.figures
        guard !figs.isEmpty else { return nil }
        var order: [String] = []
        var byCode: [String: [Figure]] = [:]
        for f in figs {
            if byCode[f.subcategory] == nil {
                order.append(f.subcategory)
                byCode[f.subcategory] = []
            }
            byCode[f.subcategory]!.append(f)
        }
        let subs = order.map { code in
            FigureDirectorySubcategory(code: code,
                                       name: figureSubcategoryNames[code] ?? code,
                                       figures: byCode[code] ?? [])
        }
        return FigureDirectoryGroup(category: cat, subcategories: subs)
    }
}

// MARK: - 分类目录视图

/// 分类目录：7 大类（类名 + 人数 + 子类名），点类名跳到该类区块，点子类名跳到该子类区块。
/// iPhone 上是分类视图顶部的可折叠区块；iPad 上放在教基左栏人物条目之下。
/// 搜人物时跟随过滤：无匹配的类/子类不显示。子类 chips 自动换行，窄栏也不会溢出。
struct FiguresDirectoryView: View {
    let groups: [FigureDirectoryGroup]
    let onJump: (FigureJumpTarget) -> Void

    var body: some View {
        if groups.isEmpty {
            Text("没有匹配的分类")
                .font(.system(size: 13))
                .foregroundColor(AppTheme.secondaryText)
        } else {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        onJump(FigureJumpTarget(kind: .category, categoryId: group.category.categoryId, subcategoryCode: nil))
                    } label: {
                        Text("\(group.category.name) · \(group.count) 人")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(AppTheme.blue)
                    }
                    .buttonStyle(.plain)
                    FlowLayout(spacing: 6) {
                        ForEach(group.subcategories) { sub in
                            Button {
                                onJump(FigureJumpTarget(kind: .subcategory, categoryId: group.category.categoryId, subcategoryCode: sub.code))
                            } label: {
                                Text("\(sub.code) \(sub.name)")
                                    .font(.system(size: 13))
                                    .foregroundColor(AppTheme.secondaryText)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(AppTheme.noteBackground)
                                    .cornerRadius(9)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

/// 简易流式布局：子视图按行排列，超宽自动换行（分类目录的子类 chips 用）。
/// iOS 16+ Layout 协议；行高取本行最高的子视图。
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0, x + spacing + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            lineHeight = max(lineHeight, size.height)
            x += (x > 0 ? spacing : 0) + size.width
        }
        return CGSize(width: width, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > bounds.minX, x + spacing + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + spacing
                lineHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: .unspecified)
            lineHeight = max(lineHeight, size.height)
            x += size.width + spacing
        }
    }
}

// MARK: - 人物总表

struct FiguresView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var dirState: FiguresDirectoryState
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var mode = 0 // 0=时间线，1=分类
    @State private var directoryExpanded = true
    @State private var pendingJump: FigureJumpTarget?

    /// iPad（regular 宽度）：目录放左栏，内容区不再重复放顶部目录。
    private var isPad: Bool { sizeClass == .regular }
    private var searching: Bool { !dirState.searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    /// 与分类列表同一份过滤后数据，目录与列表共用。
    private var directoryGroups: [FigureDirectoryGroup] {
        figureDirectoryGroups(content: contentStore.content, query: dirState.searchText)
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("视图", selection: $mode) {
                Text("时间线").tag(0)
                Text("分类").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            if mode == 0 {
                timelineView
            } else {
                classificationView
            }
        }
        .background(AppTheme.pageBackground)
        .navigationTitle("人物总表 · 198 位")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $dirState.searchText, prompt: "搜人物姓名或关键词")
        .onAppear { dirState.figuresVisible = true }
        .onDisappear { dirState.figuresVisible = false }
        .onChange(of: dirState.jumpNonce) { _ in
            // 时间线下点目录：先切分类视图，跳转等列表出现后在 onAppear 里做
            guard let target = dirState.jumpTarget else { return }
            if mode != 1 {
                pendingJump = target
                mode = 1
            }
        }
    }

    private var filteredFigures: [Figure] {
        let figs = contentStore.allFigures
        guard searching else { return figs }
        let q = dirState.searchText.lowercased()
        return figs.filter { figureMatches($0, query: q) }
    }

    // MARK: 时间线

    private var timelineView: some View {
        List {
            ForEach(filteredFigures) { figure in
                NavigationLink(destination: FigureDetailView(figure: figure)) {
                    FigureRow(figure: figure)
                }
            }
        }
        .listStyle(.plain)
    }

    // MARK: 分类

    private var classificationView: some View {
        ScrollViewReader { proxy in
            List {
                if !isPad {
                    Section {
                        DisclosureGroup(isExpanded: $directoryExpanded) {
                            FiguresDirectoryView(groups: directoryGroups, onJump: { dirState.requestJump($0) })
                        } label: {
                            Text("分类目录 · \(directoryGroups.count) 类 \(directoryGroups.reduce(0) { $0 + $1.subcategories.count }) 子类")
                                .font(.system(size: 14, weight: .semibold))
                        }
                    }
                }
                ForEach(directoryGroups) { group in
                    Section {
                        if !group.category.basis.isEmpty {
                            Text(group.category.basis)
                                .font(.system(size: 13))
                                .foregroundColor(AppTheme.secondaryText)
                        }
                        ForEach(group.subcategories) { sub in
                            Text("\(sub.code) · \(sub.name)")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(AppTheme.secondaryText)
                                .id("sub-\(group.category.categoryId)-\(sub.code)")
                            ForEach(sub.figures) { figure in
                                NavigationLink(destination: FigureDetailView(figure: figure)) {
                                    FigureRow(figure: figure)
                                }
                            }
                        }
                        if let confusables = group.category.confusables, !confusables.isEmpty {
                            ForEach(confusables, id: \.pair) { conf in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("易混：" + conf.pair)
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(conf.difference)
                                        .font(.system(size: 13))
                                        .foregroundColor(AppTheme.secondaryText)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    } header: {
                        Text("\(group.category.name) · \(group.count) 人")
                            .id("cat-\(group.category.categoryId)")
                    }
                }
            }
            .listStyle(.plain)
            .onChange(of: dirState.jumpNonce) { _ in
                // 已在分类视图：直接滚到目标区块
                guard let target = dirState.jumpTarget,
                      let scrollId = scrollId(for: target) else { return }
                DispatchQueue.main.async {
                    withAnimation { proxy.scrollTo(scrollId, anchor: .top) }
                }
            }
            .onAppear {
                // 从时间线切过来：等列表出现后再滚
                if let target = pendingJump {
                    pendingJump = nil
                    if let scrollId = scrollId(for: target) {
                        DispatchQueue.main.async {
                            withAnimation { proxy.scrollTo(scrollId, anchor: .top) }
                        }
                    }
                }
            }
        }
    }

    /// 跳转落点：子类直接用子类行 id；类跳转用该类第一个子类行 id
    /// （行 id 在 List 里滚动最稳；类标题是吸顶 header，滚到首行时正好顶在下面）。
    private func scrollId(for target: FigureJumpTarget) -> String? {
        switch target.kind {
        case .subcategory:
            return target.scrollId
        case .category:
            guard let group = directoryGroups.first(where: { $0.category.categoryId == target.categoryId }),
                  let first = group.subcategories.first else { return nil }
            return "sub-\(target.categoryId)-\(first.code)"
        }
    }
}

struct FigureRow: View {
    let figure: Figure

    var body: some View {
        HStack(spacing: 12) {
            PortraitImage(name: figure.name, portrait: figure.portrait, size: 56)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(figure.name)
                        .font(.system(size: 16, weight: .semibold))
                    if !figure.years.isEmpty {
                        Text(figure.years)
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.secondaryText)
                    }
                }
                Text(figure.identity)
                    .font(.system(size: 13))
                    .foregroundColor(AppTheme.secondaryText)
                    .lineLimit(2)
                if !figure.keywords.isEmpty {
                    Text(figure.keywords.prefix(4).joined(separator: " · "))
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.blue)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 3)
    }
}

// MARK: - 人物详情

struct FigureDetailView: View {
    let figure: Figure

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    PortraitImage(name: figure.name, portrait: figure.portrait, size: 88)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(figure.name)
                            .font(.system(size: 22, weight: .bold))
                        if !figure.years.isEmpty {
                            Text(figure.years)
                                .font(.system(size: 14))
                                .foregroundColor(AppTheme.secondaryText)
                        }
                        if !figure.country.isEmpty {
                            Text(figure.country)
                                .font(.system(size: 14))
                                .foregroundColor(AppTheme.secondaryText)
                        }
                        if !figure.school.isEmpty {
                            Text(figure.school)
                                .font(.system(size: 13))
                                .foregroundColor(AppTheme.blue)
                        }
                    }
                }
                if figure.portrait == nil {
                    Text("暂无可核实的肖像，显示首字占位，不用 AI 图顶替。")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.secondaryText)
                }
                Text(figure.identity)
                    .font(.system(size: 15))
                    .lineSpacing(4)
                detailSection(title: "主要观点", items: figure.points)
                if !figure.keywords.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("关键词")
                            .font(.system(size: 15, weight: .bold))
                        FlowChips(items: figure.keywords)
                    }
                }
                detailSection(title: "常考角度", items: figure.examAngles)
                detailSection(title: "答题可用表述", items: figure.answerPhrases)
                detailSection(title: "注意点", items: figure.notes)
                if !figure.alsoIn.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("亦见")
                            .font(.system(size: 15, weight: .bold))
                        Text(figure.alsoIn.joined(separator: "、"))
                            .font(.system(size: 14))
                            .foregroundColor(AppTheme.secondaryText)
                    }
                }
            }
            .padding(16)
        }
        .background(AppTheme.pageBackground)
        .navigationTitle(figure.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func detailSection(title: String, items: [String]) -> some View {
        Group {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 15, weight: .bold))
                    ForEach(items.indices, id: \.self) { ii in
                        HStack(alignment: .top, spacing: 6) {
                            Text("•").foregroundColor(AppTheme.blue)
                            Text(items[ii]).font(.system(size: 14))
                        }
                    }
                }
            }
        }
    }
}

/// 关键词横向流式排列
struct FlowChips: View {
    let items: [String]

    var body: some View {
        // 简化流式：用横向滚动代替自动换行，保证不溢出
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items.indices, id: \.self) { ii in
                    let item = items[ii]
                    Text(item)
                        .font(.system(size: 13))
                        .foregroundColor(AppTheme.blue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(AppTheme.noteBackground)
                        .cornerRadius(12)
                }
            }
        }
    }
}
