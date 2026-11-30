import SwiftUI

// MARK: - 人物总表（198 位）：时间线 / 分类 / 流派 三种视图（网页 v18.8 同款）
// 肖像有图显示图，无图显示首字占位，绝不编图、不用 AI 图顶。
// 分类目录：与章节目录同款——7 大类行（类名 + 人数，点跳转、当前高亮），
// 每类下缩进子类行；默认全折叠，点类名展开并跳转，当前查看的类自动展开。
// 子类名一律从 content.json 读（34 个），标题只显示名字，abc 编号只作内部 ID，绝不显示。
// 流派视图只含来源有 school 字段的 86 人，112 位无流派的不进，绝不编造归属。
// 纯 UI，不改 content.json 数据。

// MARK: - 分类目录共享状态（人物页 ↔ 教基侧栏）

/// 人物页是否正在显示、人物搜索词、星级过滤、目录跳转请求、目录折叠状态。
/// 由 BeisongView 持有（@StateObject），经 environmentObject 传给 FiguresView；
/// iPad 上目录放在教基左栏人物条目之下，点目录行靠它让右侧内容跳转。
final class FiguresDirectoryState: ObservableObject {
    @Published var searchText = ""
    /// 星级过滤：0=全部，1=★，2=★★，3=★★★（按人物 importance）
    @Published var starFilter = 0
    @Published var figuresVisible = false
    @Published var jumpTarget: FigureJumpTarget?
    @Published var jumpNonce = 0
    /// 目录里已展开的大类（默认全折叠；点类名展开，跳转到的类自动展开）
    @Published var expandedCategoryIds: Set<String> = []
    /// 当前查看的大类（跳转到的类；目录里高亮显示）
    @Published var currentCategoryId: String?

    func requestJump(_ target: FigureJumpTarget) {
        jumpTarget = target
        jumpNonce += 1
        currentCategoryId = target.categoryId
        expandedCategoryIds.insert(target.categoryId)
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

/// 流派组（school 视图用）：members 是姓名，解析成人物对象。
struct FigureSchoolGroup: Identifiable {
    var id: String { school.id }
    let school: FigureSchool
    let figures: [Figure]
    var count: Int { figures.count }
}

/// 人物是否命中查询词（姓名 / 关键词 / 身份）。
func figureMatches(_ figure: Figure, query q: String) -> Bool {
    figure.name.lowercased().contains(q)
        || figure.keywords.joined(separator: " ").lowercased().contains(q)
        || figure.identity.lowercased().contains(q)
}

/// 人物是否通过当前过滤（查询词 + 星级）；查询词与星级同时起作用。
func figureVisible(_ figure: Figure, query: String, starFilter: Int) -> Bool {
    let q = query.lowercased().trimmingCharacters(in: .whitespaces)
    let queryOK = q.isEmpty || figureMatches(figure, query: q)
    let starOK = starFilter == 0 || figure.importanceStars == starFilter
    return queryOK && starOK
}

/// 按查询词 + 星级过滤后的分类目录：无匹配人物的类与子类直接去掉（与网页搜题过滤一致）。
/// 子类名以 content.json 为准（34 个），顺序按数据里的子类顺序；分类列表与目录共用这一份数据。
func figureDirectoryGroups(content: StudyContent?, query: String, starFilter: Int = 0) -> [FigureDirectoryGroup] {
    guard let categories = content?.figures.categories else { return [] }
    return categories.compactMap { cat in
        let figs = cat.figures.filter { figureVisible($0, query: query, starFilter: starFilter) }
        guard !figs.isEmpty else { return nil }
        let nameByCode: [String: String] = Dictionary(
            uniqueKeysWithValues: (cat.subcategories ?? []).map { ($0.code, $0.name) })
        var byCode: [String: [Figure]] = [:]
        for f in figs { byCode[f.subcategory, default: []].append(f) }
        // 先按数据里的子类顺序排；数据里没有的 code（旧缓存）按首次出现顺序补在后面
        var codes = (cat.subcategories ?? []).map { $0.code }.filter { byCode[$0] != nil }
        for f in figs where !codes.contains(f.subcategory) { codes.append(f.subcategory) }
        let subs = codes.map { code in
            FigureDirectorySubcategory(code: code,
                                       name: nameByCode[code] ?? code,
                                       figures: byCode[code] ?? [])
        }
        return FigureDirectoryGroup(category: cat, subcategories: subs)
    }
}

/// 按查询词 + 星级过滤后的流派组：只含来源有 school 字段的人物（86 位），
/// members 按来源顺序解析；无流派的 112 位不进，绝不编造。
func figureSchoolGroups(content: StudyContent?, query: String, starFilter: Int = 0) -> [FigureSchoolGroup] {
    guard let schools = content?.figures.schools else { return [] }
    let all = content?.figures.categories.flatMap { $0.figures } ?? []
    let byName: [String: Figure] = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })
    return schools.compactMap { school in
        let figs = school.members.compactMap { byName[$0] }
            .filter { figureVisible($0, query: query, starFilter: starFilter) }
        guard !figs.isEmpty else { return nil }
        return FigureSchoolGroup(school: school, figures: figs)
    }
}

// MARK: - 分类目录视图（与章节目录同款的行式目录）

/// 分类目录：7 大类行（类名 + 人数，点跳转、当前高亮），每类下缩进子类行。
/// 默认全折叠；点类名展开并跳转，当前查看的类自动展开；点 ▸/▾ 只切换折叠不跳转。
/// iPhone 上是分类视图顶部的可折叠区块；iPad 上放在教基左栏人物条目之下。
/// 搜人物 / 星级过滤时跟随过滤：无匹配的类/子类不显示。
struct FiguresDirectoryView: View {
    let groups: [FigureDirectoryGroup]
    @ObservedObject var dirState: FiguresDirectoryState
    let onJump: (FigureJumpTarget) -> Void

    var body: some View {
        if groups.isEmpty {
            Text("没有匹配的分类")
                .font(.system(size: 13))
                .foregroundColor(AppTheme.secondaryText)
        } else {
            ForEach(groups) { group in
                let categoryId = group.category.categoryId
                let expanded = dirState.expandedCategoryIds.contains(categoryId)
                let isCurrent = dirState.currentCategoryId == categoryId
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        // 折叠开关：只切换折叠，不跳转
                        Button {
                            if expanded {
                                dirState.expandedCategoryIds.remove(categoryId)
                            } else {
                                dirState.expandedCategoryIds.insert(categoryId)
                            }
                        } label: {
                            Image(systemName: expanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(AppTheme.secondaryText)
                                .frame(width: 20, height: 28)
                        }
                        .buttonStyle(.plain)
                        // 类名行：点跳转（并展开该类、标为当前）
                        Button {
                            onJump(FigureJumpTarget(kind: .category, categoryId: categoryId, subcategoryCode: nil))
                        } label: {
                            HStack(spacing: 6) {
                                Text(group.category.name)
                                    .font(.system(size: 14, weight: isCurrent ? .semibold : .regular))
                                    .foregroundColor(isCurrent ? AppTheme.blue : .primary)
                                Spacer()
                                Text("\(group.count) 人")
                                    .font(.system(size: 13))
                                    .foregroundColor(AppTheme.secondaryText)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    if expanded {
                        ForEach(group.subcategories) { sub in
                            Button {
                                onJump(FigureJumpTarget(kind: .subcategory, categoryId: categoryId, subcategoryCode: sub.code))
                            } label: {
                                HStack(spacing: 6) {
                                    Text(sub.name)
                                        .font(.system(size: 13))
                                        .foregroundColor(.primary)
                                    Spacer()
                                    Text("\(sub.count) 人")
                                        .font(.system(size: 12))
                                        .foregroundColor(AppTheme.secondaryText)
                                }
                                .padding(.leading, 24)
                                .padding(.vertical, 5)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

// MARK: - 人物总表

struct FiguresView: View {
    @EnvironmentObject var contentStore: ContentStore
    @EnvironmentObject var dirState: FiguresDirectoryState
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var mode = 0 // 0=时间线，1=分类，2=流派
    @State private var directoryExpanded = true
    @State private var pendingJump: FigureJumpTarget?

    /// iPad（regular 宽度）：目录放左栏，内容区不再重复放顶部目录。
    private var isPad: Bool { sizeClass == .regular }
    private var searching: Bool { !dirState.searchText.trimmingCharacters(in: .whitespaces).isEmpty }
    private var filtering: Bool { searching || dirState.starFilter != 0 }

    /// 与分类列表同一份过滤后数据，目录与列表共用。
    private var directoryGroups: [FigureDirectoryGroup] {
        figureDirectoryGroups(content: contentStore.content,
                              query: dirState.searchText,
                              starFilter: dirState.starFilter)
    }

    /// 流派视图的过滤后数据（只含 86 位有流派的人物）。
    private var schoolGroups: [FigureSchoolGroup] {
        figureSchoolGroups(content: contentStore.content,
                           query: dirState.searchText,
                           starFilter: dirState.starFilter)
    }

    /// 当前视图下的人物数（标题计数随视图与过滤变）。
    private var visibleCount: Int {
        switch mode {
        case 1: return directoryGroups.reduce(0) { $0 + $1.count }
        case 2: return schoolGroups.reduce(0) { $0 + $1.count }
        default: return filteredFigures.count
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("视图", selection: $mode) {
                Text("时间线").tag(0)
                Text("分类").tag(1)
                Text("流派").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            Picker("重要度", selection: $dirState.starFilter) {
                Text("全部").tag(0)
                Text("★★★").tag(3)
                Text("★★").tag(2)
                Text("★").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            if mode == 0 {
                timelineView
            } else if mode == 1 {
                classificationView
            } else {
                schoolView
            }
        }
        .background(AppTheme.pageBackground)
        .navigationTitle("人物总表 · \(visibleCount) 位")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $dirState.searchText, prompt: "搜人物姓名或关键词")
        .onAppear { dirState.figuresVisible = true }
        .onDisappear { dirState.figuresVisible = false }
        .onChange(of: dirState.jumpNonce) { _ in
            // 目录点行：不在分类视图时先切分类视图，跳转等列表出现后在 onAppear 里做
            guard let target = dirState.jumpTarget else { return }
            if mode != 1 {
                pendingJump = target
                mode = 1
            }
        }
    }

    private var filteredFigures: [Figure] {
        let figs = contentStore.allFigures
        guard filtering else { return figs }
        return figs.filter {
            figureVisible($0, query: dirState.searchText, starFilter: dirState.starFilter)
        }
    }

    // MARK: 时间线

    private var timelineView: some View {
        Group {
            if filteredFigures.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(filteredFigures) { figure in
                        NavigationLink(destination: FigureDetailView(figure: figure)) {
                            FigureRow(figure: figure)
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    // MARK: 分类

    private var classificationView: some View {
        ScrollViewReader { proxy in
            List {
                if !isPad {
                    Section {
                        DisclosureGroup(isExpanded: $directoryExpanded) {
                            FiguresDirectoryView(groups: directoryGroups,
                                                 dirState: dirState,
                                                 onJump: { dirState.requestJump($0) })
                        } label: {
                            Text("人物目录 · \(directoryGroups.count) 类 \(directoryGroups.reduce(0) { $0 + $1.subcategories.count }) 子类")
                                .font(.system(size: 14, weight: .semibold))
                        }
                    }
                }
                if directoryGroups.isEmpty {
                    emptyState
                } else {
                    ForEach(directoryGroups) { group in
                        Section {
                            if !group.category.basis.isEmpty {
                                Text(group.category.basis)
                                    .font(.system(size: 13))
                                    .foregroundColor(AppTheme.secondaryText)
                            }
                            ForEach(group.subcategories) { sub in
                                // 子类标题只显示名字，abc 编号只作内部 ID，绝不显示
                                Text(sub.name)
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
                // 从时间线/流派切过来：等列表出现后再滚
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

    // MARK: 流派

    private var schoolView: some View {
        Group {
            if contentStore.content?.figures.schools == nil {
                // 旧缓存没有流派数据：提示更新内容，不编造
                VStack(spacing: 10) {
                    Text("流派数据随内容更新提供")
                        .font(.system(size: 15, weight: .semibold))
                    Text("当前内容为旧版，尚无流派分组；请到「我的」页检查内容更新。")
                        .font(.system(size: 13))
                        .foregroundColor(AppTheme.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
            } else if schoolGroups.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(schoolGroups) { group in
                        Section {
                            // 每组顶部显示核心主张
                            if !group.school.statement.isEmpty {
                                Text(group.school.statement)
                                    .font(.system(size: 13))
                                    .foregroundColor(AppTheme.secondaryText)
                            }
                            ForEach(group.figures) { figure in
                                NavigationLink(destination: FigureDetailView(figure: figure)) {
                                    FigureRow(figure: figure)
                                }
                            }
                        } header: {
                            Text("\(group.school.name) · \(group.count) 人")
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private var emptyState: some View {
        Text(filtering ? "没有匹配的人物" : "暂无人物")
            .font(.system(size: 14))
            .foregroundColor(AppTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 24)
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
                    if figure.importanceStars > 0 {
                        StarBadge(stars: figure.importanceStars)
                    }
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
                // 多流派人物：主归属在详情页，行内只标“亦见流派”
                if let alsoSchool = figure.alsoSchool, !alsoSchool.isEmpty {
                    Text("亦见流派：" + alsoSchool.joined(separator: "、"))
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
                if let alsoSchool = figure.alsoSchool, !alsoSchool.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("亦见流派")
                            .font(.system(size: 15, weight: .bold))
                        Text(alsoSchool.joined(separator: "、"))
                            .font(.system(size: 14))
                            .foregroundColor(AppTheme.blue)
                    }
                }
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
