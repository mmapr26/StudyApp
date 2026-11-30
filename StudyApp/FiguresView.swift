import SwiftUI

// MARK: - 人物总表（198 位）：时间线 / 分类 两种视图
// 肖像有图显示图，无图显示首字占位，绝不编图、不用 AI 图顶。

struct FiguresView: View {
    @EnvironmentObject var contentStore: ContentStore
    @State private var mode = 0 // 0=时间线，1=分类
    @State private var searchText = ""

    private var searching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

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
        .searchable(text: $searchText, prompt: "搜人物姓名或关键词")
    }

    private var filteredFigures: [Figure] {
        let figs = contentStore.allFigures
        guard searching else { return figs }
        let q = searchText.lowercased()
        return figs.filter {
            $0.name.lowercased().contains(q)
                || $0.keywords.joined(separator: " ").lowercased().contains(q)
                || $0.identity.lowercased().contains(q)
        }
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
        List {
            ForEach(filteredFiguresByCategory, id: \.categoryId) { group in
                Section {
                    if !group.category.basis.isEmpty {
                        Text(group.category.basis)
                            .font(.system(size: 13))
                            .foregroundColor(AppTheme.secondaryText)
                    }
                    ForEach(group.figures) { figure in
                        NavigationLink(destination: FigureDetailView(figure: figure)) {
                            FigureRow(figure: figure)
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
                    Text("\(group.category.name) · \(group.figures.count) 人")
                }
            }
        }
        .listStyle(.plain)
    }

    private var filteredFiguresByCategory: [(categoryId: String, category: FigureCategory, figures: [Figure])] {
        guard let categories = contentStore.content?.figures.categories else { return [] }
        let q = searchText.lowercased()
        return categories.compactMap { cat in
            let figs: [Figure]
            if searching {
                figs = cat.figures.filter {
                    $0.name.lowercased().contains(q)
                        || $0.keywords.joined(separator: " ").lowercased().contains(q)
                        || $0.identity.lowercased().contains(q)
                }
            } else {
                figs = cat.figures
            }
            guard !figs.isEmpty else { return nil }
            return (cat.categoryId, cat, figs)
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
