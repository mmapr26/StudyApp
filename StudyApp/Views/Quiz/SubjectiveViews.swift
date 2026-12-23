import SwiftUI

// MARK: - 主观题入口（v2.13.8）
//
// 刷题页内与客观刷题并列的独立入口：章节列表（体育章节 + 未分类区，
// 题量与已背进度）→ 题目列表（题型/状态筛选 + 题干搜索）→ 详情
// （答案默认遮挡，点「看答案」展开，自评三档 + 收藏）。
// 数据只读私人包注入的 subjective-bank.json，公开包无文件显示空状态。
// 全部文字走 appFont，Aa 字号全 App 跟随；iPad/iPhone 同一套 List 布局。

// MARK: 章节列表

struct SubjectiveHomeView: View {
    @EnvironmentObject var contentStore: ContentStore
    @ObservedObject private var store = SubjectiveStore.shared
    @State private var searchText = ""

    private var groups: [SubjectiveGroup] {
        let preferred = contentStore.content?.tiyu.subjects.map(\.name) ?? []
        return SubjectiveGrouping.groups(questions: store.questions,
                                         preferredOrder: preferred)
    }

    private var searchResults: [SubjectiveQuestion] {
        SubjectiveGrouping.filter(
            questions: store.questions, type: nil, statusFilter: .all,
            keyword: searchText,
            status: { store.status(for: $0) },
            isFavorite: { store.isFavorite($0) })
    }

    var body: some View {
        Group {
            if store.questions.isEmpty {
                emptyState
            } else {
                List {
                    Section {
                        headerCard
                            .listRowInsets(EdgeInsets(top: 8, leading: 16,
                                                      bottom: 8, trailing: 16))
                            .listRowBackground(Color.clear)
                    }

                    if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                        chapterSections
                    } else {
                        Section("搜索结果（\(searchResults.count) 道）") {
                            if searchResults.isEmpty {
                                Text("没有题干含「\(searchText)」的主观题")
                                    .appFont(14, .medium)
                                    .foregroundColor(AppTheme.deepSecondaryText)
                                    .accessibilityIdentifier("subjective.searchEmpty")
                            }
                            ForEach(searchResults) { question in
                                NavigationLink {
                                    SubjectiveDetailView(
                                        questions: searchResults,
                                        startId: question.id)
                                } label: {
                                    SubjectiveQuestionRow(question: question,
                                                          showGroup: true)
                                }
                                .accessibilityIdentifier("subjective.question.\(question.id)")
                            }
                        }
                    }
                }
                .pageListStyle()
                .searchable(text: $searchText, prompt: "搜主观题题干关键词")
                // 标识只挂 List：挂 Group 会在空状态时透传覆盖
                // subjective.empty（CI 实测空状态找不到）。
                .accessibilityIdentifier("subjective.home")
            }
        }
        .navigationTitle("主观题")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                FontSettingsButton()
            }
        }
        .onAppear {
            store.ensureLoaded()
            contentStore.ensureFullContent()
        }
    }

    private var headerCard: some View {
        let total = store.questions.count
        let memorized = store.memorizedCount
        let fuzzy = store.questions.filter {
            store.status(for: $0.id) == .fuzzy
        }.count
        return VStack(alignment: .leading, spacing: 8) {
            Text("填空 · 名词 · 简答 · 论述")
                .appFont(18, .bold)
                .foregroundColor(.primary)
            Text("共 \(QuizCountFormatter.string(total)) 题 · 已背 \(memorized) · 模糊 \(fuzzy) · 未背 \(total - memorized - fuzzy)")
                .appFont(13, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("subjective.headerMeta")
            ProgressView(value: total == 0 ? 0 : Double(memorized) / Double(total))
                .tint(.green)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .studyCard()
    }

    @ViewBuilder
    private var chapterSections: some View {
        let classified = groups.filter { !$0.isUnclassified }
        let unclassified = groups.filter { $0.isUnclassified }
        if !classified.isEmpty {
            Section("体育章节") {
                ForEach(classified) { group in
                    groupRow(group)
                }
            }
        }
        if !unclassified.isEmpty {
            Section("未分类（按书内章节）") {
                ForEach(unclassified) { group in
                    groupRow(group)
                }
            }
        }
    }

    private func groupRow(_ group: SubjectiveGroup) -> some View {
        let memorized = store.memorizedCount(in: group)
        return NavigationLink {
            SubjectiveListView(group: group)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(group.title)
                        .appFont(16, .semibold)
                        .foregroundColor(.primary)
                    Spacer()
                    Text("\(group.questions.count) 题")
                        .appFont(15, .bold)
                        .foregroundColor(AppTheme.blue)
                }
                HStack(spacing: 8) {
                    ProgressView(value: group.questions.isEmpty
                                 ? 0
                                 : Double(memorized) / Double(group.questions.count))
                        .tint(.green)
                    Text("已背 \(memorized)/\(group.questions.count)")
                        .appFont(13, .medium)
                        .foregroundColor(AppTheme.deepSecondaryText)
                        .fixedSize()
                }
            }
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier("subjective.group.\(group.id)")
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "text.book.closed")
                .appFont(40, .medium)
                .foregroundColor(AppTheme.secondaryText)
            Text("暂无主观题")
                .appFont(18, .bold)
                .foregroundColor(.primary)
            Text("主观题数据随私人包内置，装上含主观题的版本后这里会按章节列出填空、名词、简答与论述。")
                .appFont(14, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.pageBackground)
        // children:.contain 防止 VStack 合并成一个无障碍元素后
        // 外层 subjective.home 标识覆盖掉 subjective.empty（CI 实测）。
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("subjective.empty")
    }
}

// MARK: 题目列表（题型筛选 + 状态筛选）

struct SubjectiveListView: View {
    let group: SubjectiveGroup
    @ObservedObject private var store = SubjectiveStore.shared
    @State private var typeFilter: SubjectiveType?
    @State private var statusFilter: SubjectiveStatusFilter = .all
    @State private var searchText = ""

    private var filtered: [SubjectiveQuestion] {
        SubjectiveGrouping.filter(
            questions: group.questions, type: typeFilter,
            statusFilter: statusFilter, keyword: searchText,
            status: { store.status(for: $0) },
            isFavorite: { store.isFavorite($0) })
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    chipRow(
                        titles: ["全部"] + SubjectiveType.allCases.map(\.shortTitle),
                        counts: [group.questions.count] + SubjectiveType.allCases.map {
                            type in group.questions.filter { $0.type == type }.count
                        },
                        selectedIndex: typeFilter.map {
                            (SubjectiveType.allCases.firstIndex(of: $0) ?? 0) + 1
                        } ?? 0,
                        identifierPrefix: "subjective.typeFilter"
                    ) { index in
                        typeFilter = index == 0
                            ? nil
                            : SubjectiveType.allCases[index - 1]
                    }
                    chipRow(
                        titles: SubjectiveStatusFilter.allCases.map(\.title),
                        counts: nil,
                        selectedIndex: SubjectiveStatusFilter.allCases
                            .firstIndex(of: statusFilter) ?? 0,
                        identifierPrefix: "subjective.statusFilter"
                    ) { index in
                        statusFilter = SubjectiveStatusFilter.allCases[index]
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)
            }

            Section("\(filtered.count) 道") {
                if filtered.isEmpty {
                    Text("当前筛选下没有题目")
                        .appFont(14, .medium)
                        .foregroundColor(AppTheme.deepSecondaryText)
                        .accessibilityIdentifier("subjective.listEmpty")
                }
                ForEach(filtered) { question in
                    NavigationLink {
                        SubjectiveDetailView(questions: filtered,
                                             startId: question.id)
                    } label: {
                        SubjectiveQuestionRow(question: question, showGroup: false)
                    }
                    .accessibilityIdentifier("subjective.question.\(question.id)")
                }
            }
        }
        .pageListStyle()
        .searchable(text: $searchText, prompt: "搜本章题干关键词")
        .navigationTitle(group.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                FontSettingsButton()
            }
        }
        .accessibilityIdentifier("subjective.list")
    }

    private func chipRow(titles: [String], counts: [Int]?,
                         selectedIndex: Int, identifierPrefix: String,
                         onSelect: @escaping (Int) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DirectoryLayout.chipHorizontalSpacing) {
                ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                    let selected = index == selectedIndex
                    Button {
                        onSelect(index)
                    } label: {
                        Text(counts.map { "\(title) \($0[index])" } ?? title)
                            .appFont(14, .semibold)
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundColor(selected ? .white : AppTheme.blue)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(selected ? AppTheme.blue
                                        : AppTheme.noteBackground)
                            .cornerRadius(14)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("\(identifierPrefix).\(index)")
                }
            }
        }
    }
}

// MARK: 题目行（题干首行 + 题型 + 星级 + 已背标记）

struct SubjectiveQuestionRow: View {
    let question: SubjectiveQuestion
    let showGroup: Bool
    @ObservedObject private var store = SubjectiveStore.shared

    var body: some View {
        let status = store.status(for: question.id)
        return VStack(alignment: .leading, spacing: 5) {
            Text(question.stemFirstLine)
                .appFont(16, .medium)
                .foregroundColor(.primary)
                .lineLimit(2)
            HStack(spacing: 8) {
                Text(question.type.title)
                    .appFont(12, .semibold)
                    .foregroundColor(AppTheme.blue)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(AppTheme.noteBackground)
                    .cornerRadius(6)
                if let stars = question.stars, stars > 0 {
                    Text(String(repeating: "★", count: min(stars, 3)))
                        .appFont(12, .semibold)
                        .foregroundColor(.orange)
                }
                if showGroup {
                    Text(question.groupKey)
                        .appFont(12, .medium)
                        .foregroundColor(AppTheme.deepSecondaryText)
                        .lineLimit(1)
                }
                Spacer()
                if store.isFavorite(question.id) {
                    Image(systemName: "star.fill")
                        .appFont(12, .semibold)
                        .foregroundColor(.orange)
                }
                Text(status.title)
                    .appFont(12, .semibold)
                    .foregroundColor(statusColor(status))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(statusColor(status).opacity(0.12))
                    .cornerRadius(6)
            }
        }
        .padding(.vertical, 4)
    }

    private func statusColor(_ status: SubjectiveStatus) -> Color {
        switch status {
        case .memorized: return .green
        case .fuzzy: return .orange
        case .unmemorized: return AppTheme.secondaryText
        }
    }
}

// MARK: 详情（答案遮挡 → 展开，自评三档 + 收藏，上下题）

struct SubjectiveDetailView: View {
    let questions: [SubjectiveQuestion]
    @ObservedObject private var store = SubjectiveStore.shared
    @State private var index: Int
    @State private var answerRevealed = false

    init(questions: [SubjectiveQuestion], startId: String) {
        self.questions = questions
        _index = State(initialValue:
            questions.firstIndex { $0.id == startId } ?? 0)
    }

    private var question: SubjectiveQuestion? {
        questions.indices.contains(index) ? questions[index] : nil
    }

    var body: some View {
        ScrollView {
            if let question {
                VStack(alignment: .leading, spacing: 16) {
                    metaRow(question)
                    Text(question.stem)
                        .appFont(18, .semibold)
                        .foregroundColor(.primary)
                        .lineSpacing(6)
                        // 纵向按内容撑满，题干上下不被容器高度提案截断。
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("subjective.stem")

                    if answerRevealed {
                        answerCard(question)
                    } else {
                        maskedAnswerCard
                    }

                    ratingRow(question)
                    navigationRow
                }
                // 顶部留白防题干贴导航栏，底部多留一截让自评/上下题
                // 能完整滚出，不贴底栏被盖。
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 32)
                .frame(maxWidth: 860)
                .frame(maxWidth: .infinity)
            }
        }
        .background(AppTheme.pageBackground)
        .navigationTitle(question.map { "\($0.type.title) · \(index + 1)/\(questions.count)" }
                         ?? "主观题")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                FontSettingsButton()
            }
        }
        .accessibilityIdentifier("subjective.detail")
    }

    private func metaRow(_ question: SubjectiveQuestion) -> some View {
        HStack(spacing: 8) {
            Text(question.type.title)
                .appFont(13, .semibold)
                .foregroundColor(AppTheme.blue)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(AppTheme.noteBackground)
                .cornerRadius(6)
            if let stars = question.stars, stars > 0 {
                Text(String(repeating: "★", count: min(stars, 3)))
                    .appFont(13, .semibold)
                    .foregroundColor(.orange)
                    .lineLimit(1)
                    .fixedSize()
            }
            Text(question.groupKey)
                .appFont(13, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Button {
                store.toggleFavorite(question.id)
            } label: {
                Image(systemName: store.isFavorite(question.id)
                      ? "star.fill" : "star")
                    .appFont(18, .semibold)
                    .foregroundColor(store.isFavorite(question.id)
                                     ? .orange : AppTheme.secondaryText)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("subjective.favorite")
            .accessibilityLabel(store.isFavorite(question.id) ? "取消收藏" : "收藏")
        }
    }

    private var maskedAnswerCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "eye.slash")
                .appFont(22, .medium)
                .foregroundColor(AppTheme.secondaryText)
            Text("答案已遮挡，先在心里默背一遍")
                .appFont(14, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("subjective.answerMasked")
            Button {
                answerRevealed = true
            } label: {
                Text("看答案")
                    .appFont(16, .bold)
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(AppTheme.blue)
                    .cornerRadius(12)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("subjective.revealAnswer")
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .studyCard()
    }

    private func answerCard(_ question: SubjectiveQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("参考答案")
                .appFont(14, .bold)
                .foregroundColor(AppTheme.blue)
            if question.type == .fill, question.answerSegments.count > 1 {
                ForEach(Array(question.answerSegments.enumerated()),
                        id: \.offset) { offset, segment in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("空 \(offset + 1)")
                            .appFont(13, .semibold)
                            .foregroundColor(AppTheme.deepSecondaryText)
                            .fixedSize()
                        Text(segment)
                            .appFont(16, .medium)
                            .foregroundColor(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                Text(question.answerText.isEmpty ? "暂无参考答案" : question.answerText)
                    .appFont(16, .medium)
                    .foregroundColor(.primary)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !question.sourceLabel.isEmpty {
                Divider()
                Text("来源：\(question.sourceLabel)")
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
                    .accessibilityIdentifier("subjective.source")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .studyCard()
        // 同空状态：contain 保住卡内 subjective.source 等子标识（CI 实测被合并吞掉）。
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("subjective.answer")
    }

    private func ratingRow(_ question: SubjectiveQuestion) -> some View {
        let current = store.status(for: question.id)
        return VStack(alignment: .leading, spacing: 8) {
            Text("自评")
                .appFont(14, .bold)
                .foregroundColor(AppTheme.deepSecondaryText)
            HStack(spacing: 10) {
                ForEach(SubjectiveStatus.allCases, id: \.self) { status in
                    let selected = current == status
                        && store.statuses[question.id] != nil
                    Button {
                        store.setStatus(status, for: question.id)
                    } label: {
                        Text(status.title)
                            .appFont(16, .bold)
                            .foregroundColor(selected ? .white : ratingColor(status))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(selected ? ratingColor(status)
                                        : ratingColor(status).opacity(0.12))
                            .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("subjective.rate.\(status.rawValue)")
                }
            }
        }
    }

    private func ratingColor(_ status: SubjectiveStatus) -> Color {
        switch status {
        case .memorized: return .green
        case .fuzzy: return .orange
        case .unmemorized: return AppTheme.secondaryText
        }
    }

    private var navigationRow: some View {
        HStack(spacing: 10) {
            Button {
                move(by: -1)
            } label: {
                Label("上一题", systemImage: "chevron.left")
                    .appFont(15, .semibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.plain)
            .foregroundColor(index > 0 ? AppTheme.blue : AppTheme.secondaryText)
            .disabled(index <= 0)
            .accessibilityIdentifier("subjective.prev")

            Button {
                move(by: 1)
            } label: {
                Label("下一题", systemImage: "chevron.right")
                    .appFont(15, .semibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.plain)
            .foregroundColor(index < questions.count - 1
                             ? AppTheme.blue : AppTheme.secondaryText)
            .disabled(index >= questions.count - 1)
            .accessibilityIdentifier("subjective.next")
        }
    }

    private func move(by delta: Int) {
        let target = index + delta
        guard questions.indices.contains(target) else { return }
        index = target
        answerRevealed = false
    }
}
