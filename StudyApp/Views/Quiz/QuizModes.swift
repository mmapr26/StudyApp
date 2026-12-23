import SwiftUI

// MARK: - 刷题模式（顺序 / 随机 / 专项 / 计时模考 / 学习统计）
//
// 功能逻辑与界面均为自研，只用本机题库 rev6 与作答记录：
// 顺序练在 QuizView 首页直达（按科目顺序、100 题一组、进度续做），
// 本文件承载随机/专项/模考的组卷设置页、模考成绩单与学习统计页。
// 答题本身复用 QuizSessionView 的自定义题单模式，不复制答题 UI。

/// 自定义题单描述：组卷结果 + 会话参数，交给 QuizSessionView 开会话。
struct QuizCustomDescriptor {
    var id: String
    var title: String
    var questionIds: [String]
    var mode: QuizMode = .practice
    var filter: QuizFilter = .all
    var kind: String
    var timeLimitSeconds: Int? = nil
    var sequenceStartIndex: Int? = nil
    var mockScope: QuizSubjectScope? = nil
    var resumeExisting: Bool = false
    var forceRestart: Bool = false
    var resumeActiveMock: Bool = false
    var initialSelections: [String: [String]] = [:]
    var initialMarkedIds: [String] = []
    var submitted: Bool = false
    var initialIndex: Int = 0
    var chapterLabels: [String: String] = [:]
    /// v2.13.10 章节随机：用户所选题量（20/30）与分类 id，
    /// 结算记录据此回看；其余模式为 nil。
    var requestedCount: Int? = nil
    var chapterId: String? = nil
    var knowledgeTitles: [String: String] = [:]
}

/// 章节标签 / 卡片星级 / 知识点标题（由生效内容现建，统计与专项共用）。
struct QuizModesContext {
    var chapterLabels: [String: String] = [:]
    var starByKnowledge: [String: Int] = [:]
    var knowledgeTitles: [String: String] = [:]

    static func build(content: StudyContent?) -> QuizModesContext {
        var context = QuizModesContext()
        guard let content else { return context }
        for chapter in content.beisong.chapters {
            context.chapterLabels["beisong|\(chapter.id)"] = chapter.title
            for card in chapter.cards {
                context.starByKnowledge[card.webKey] = card.level
                context.knowledgeTitles[card.webKey] = card.title
            }
        }
        for card in content.tiyu.cards {
            let key = "tiyu|\(card.subject)|\(card.subchapter)"
            if context.chapterLabels[key] == nil {
                context.chapterLabels[key] = card.subchapter.isEmpty
                    ? card.subject
                    : "\(card.subject) · \(card.subchapter)"
            }
            context.starByKnowledge[card.id] = card.stars
            context.knowledgeTitles[card.id] = card.displayTitle
        }
        return context
    }
}

private func quizPercentText(_ value: Double?) -> String {
    guard let value else { return "—" }
    return "\(Int((value * 100).rounded()))%"
}

private func quizDurationText(seconds: Int) -> String {
    let minutes = seconds / 60
    let rest = seconds % 60
    if minutes >= 60 {
        return "\(minutes / 60) 小时 \(minutes % 60) 分"
    }
    return rest > 0 ? "\(minutes) 分 \(rest) 秒" : "\(minutes) 分钟"
}

// MARK: 随机练

struct QuizRandomSetupView: View {
    let context: QuizModesContext
    @ObservedObject private var store = QuizStore.shared
    @State private var scope: QuizSubjectScope = .all
    @State private var count = 20
    @State private var mode: QuizMode = .practice
    @State private var descriptor: QuizCustomDescriptor?
    @State private var showSession = false

    private var pool: [QuizQuestion] {
        store.questions.filter { scope.contains($0) }
    }

    var body: some View {
        List {
            Section("抽题范围") {
                Picker("科目", selection: $scope) {
                    ForEach(QuizSubjectScope.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("quiz.random.scope")
                Picker("题量", selection: $count) {
                    ForEach([10, 20, 30, 50], id: \.self) { value in
                        Text("\(value) 题").tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("quiz.random.count")
                Picker("答题方式", selection: $mode) {
                    Text("练习（逐题判分）").tag(QuizMode.practice)
                    Text("提交（交卷判分）").tag(QuizMode.exam)
                }
                .accessibilityIdentifier("quiz.random.mode")
            }
            Section {
                Button {
                    let picked = QuizPracticeEngine.randomSample(from: pool, count: count)
                    descriptor = QuizCustomDescriptor(
                        id: "random-\(UUID().uuidString)",
                        title: "随机练 · \(scope.title)",
                        questionIds: picked.map(\.id),
                        mode: mode,
                        kind: "random",
                        forceRestart: true,
                        chapterLabels: context.chapterLabels
                    )
                    showSession = true
                } label: {
                    Label("开始随机练（题池 \(pool.count) 道）", systemImage: "shuffle")
                        .appFont(16, .bold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(pool.isEmpty)
                .accessibilityIdentifier("quiz.random.start")
            } footer: {
                Text("从所选范围无放回随机抽题，每次题目都不同。")
                    .appFont(13, .medium)
            }
        }
        .pageListStyle()
        .navigationTitle("随机练")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showSession) {
            if let descriptor {
                QuizSessionView(custom: descriptor)
            }
        }
    }
}

// MARK: 专项练

struct QuizSpecialSetupView: View {
    let context: QuizModesContext
    @ObservedObject private var store = QuizStore.shared
    @State private var filter = QuizSpecialFilter()
    @State private var count = 50
    @State private var mode: QuizMode = .practice
    @State private var descriptor: QuizCustomDescriptor?
    @State private var showSession = false

    private var primaryByQuestion: [String: String] {
        QuizStarResolver.primaryKnowledgeByQuestion(mappings: store.bank.mappings)
    }

    private var matched: [QuizQuestion] {
        let primary = primaryByQuestion
        return QuizPracticeEngine.specialQuestions(
            from: store.questions,
            filter: filter,
            records: store.records,
            starLevel: { q in
                QuizStarResolver.starLevel(
                    question: q,
                    primaryKnowledgeByQuestion: primary,
                    starByKnowledge: context.starByKnowledge)
            })
    }

    var body: some View {
        List {
            Section("筛选条件") {
                Picker("科目", selection: $filter.scope) {
                    ForEach(QuizSubjectScope.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("quiz.special.scope")

                Picker("题型", selection: $filter.type) {
                    Text("全部").tag(QuizQuestionType?.none)
                    ForEach(QuizQuestionType.allCases, id: \.self) { type in
                        Text(type.title).tag(QuizQuestionType?.some(type))
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("quiz.special.type")

                Picker("星级", selection: $filter.star) {
                    ForEach(QuizStarFilter.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .accessibilityIdentifier("quiz.special.star")

                Toggle("只练真题", isOn: $filter.realOnly)
                    .accessibilityIdentifier("quiz.special.realOnly")

                Picker("作答状态", selection: $filter.attemptState) {
                    ForEach(QuizAttemptStateFilter.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .accessibilityIdentifier("quiz.special.state")
            }

            Section("本组设置") {
                Picker("题量", selection: $count) {
                    ForEach([20, 50, 100], id: \.self) { value in
                        Text("\(value) 题").tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("quiz.special.count")
                Picker("答题方式", selection: $mode) {
                    Text("练习（逐题判分）").tag(QuizMode.practice)
                    Text("提交（交卷判分）").tag(QuizMode.exam)
                }
                .accessibilityIdentifier("quiz.special.mode")
            }

            Section {
                Button {
                    let picked = Array(matched.prefix(count))
                    descriptor = QuizCustomDescriptor(
                        id: "special-\(UUID().uuidString)",
                        title: "专项练",
                        questionIds: picked.map(\.id),
                        mode: mode,
                        filter: filter.attemptState == .wrong ? .wrong : .all,
                        kind: "special",
                        forceRestart: true,
                        chapterLabels: context.chapterLabels
                    )
                    showSession = true
                } label: {
                    Label("开始专项练（符合 \(matched.count) 道）", systemImage: "scope")
                        .appFont(16, .bold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(matched.isEmpty)
                .accessibilityIdentifier("quiz.special.start")
            } footer: {
                Text("星级按题目主考点对应卡片的星级判定；真题按题库结构化来源（年份-地区-阶段）判定。只练做错过时选项会重排，连对 2 次移出错题本。")
                    .appFont(13, .medium)
                    .lineSpacing(4)
            }
        }
        .pageListStyle()
        .navigationTitle("专项练")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showSession) {
            if let descriptor {
                QuizSessionView(custom: descriptor)
            }
        }
    }
}

// MARK: 计时模考

struct QuizMockSetupView: View {
    let context: QuizModesContext
    @ObservedObject private var store = QuizStore.shared
    @State private var scope: QuizSubjectScope = .beisong
    @State private var count = 50
    @State private var minutes = QuizPracticeEngine.defaultMockMinutes(questionCount: 50)
    @State private var descriptor: QuizCustomDescriptor?
    @State private var showSession = false
    @State private var showDiscardConfirm = false

    private var poolCount: Int {
        store.questions.filter { scope.contains($0) }.count
    }

    /// 模考记录只列模考（章节随机记录在章节设置页回看）。
    private var mockOnlyRecords: [QuizMockRecord] {
        store.mockRecords.filter { !$0.isChapterRandom }
    }

    var body: some View {
        List {
            if let active = store.activeMockSession {
                Section("进行中的模考") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(active.categoryTitle)
                            .appFont(16, .bold)
                        Text("已答 \(active.selections.values.filter { !$0.isEmpty }.count) / \(active.questionIds.count) 题 · 标记 \(active.markedIds?.count ?? 0) 题")
                            .appFont(14, .medium)
                            .foregroundColor(AppTheme.deepSecondaryText)
                        HStack(spacing: 10) {
                            Button("继续模考") {
                                descriptor = QuizCustomDescriptor(
                                    id: active.categoryId,
                                    title: active.categoryTitle,
                                    questionIds: active.questionIds,
                                    mode: .exam,
                                    kind: "mock",
                                    resumeActiveMock: true,
                                    chapterLabels: context.chapterLabels
                                )
                                showSession = true
                            }
                            .buttonStyle(.borderedProminent)
                            .appFont(15, .semibold)
                            .accessibilityIdentifier("quiz.mock.resume")
                            Button("放弃本卷", role: .destructive) {
                                showDiscardConfirm = true
                            }
                            .buttonStyle(.bordered)
                            .appFont(15, .semibold)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("组卷") {
                Picker("科目", selection: $scope) {
                    Text("教基").tag(QuizSubjectScope.beisong)
                    Text("学科体育").tag(QuizSubjectScope.tiyu)
                    Text("混合").tag(QuizSubjectScope.all)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("quiz.mock.scope")

                Picker("题量", selection: $count) {
                    ForEach([10, 20, 30, 50, 100], id: \.self) { value in
                        Text("\(value) 题").tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("quiz.mock.count")
                .onChange(of: count) { newCount in
                    minutes = QuizPracticeEngine.defaultMockMinutes(questionCount: newCount)
                }

                Stepper(value: $minutes, in: 5...240, step: 5) {
                    HStack {
                        Text("限时")
                        Spacer()
                        Text("\(minutes) 分钟")
                            .foregroundColor(AppTheme.deepSecondaryText)
                    }
                }
                .accessibilityIdentifier("quiz.mock.minutes")
            }

            Section {
                Button {
                    let paper = QuizPracticeEngine.mockPaper(
                        from: store.questions, scope: scope, count: count)
                    let scopeTitle = scope == .all ? "混合" : scope.title
                    descriptor = QuizCustomDescriptor(
                        id: "mock-\(UUID().uuidString)",
                        title: "\(scopeTitle)模考 · \(paper.count) 题",
                        questionIds: paper.map(\.id),
                        mode: .exam,
                        kind: "mock",
                        timeLimitSeconds: minutes * 60,
                        mockScope: scope,
                        forceRestart: true,
                        chapterLabels: context.chapterLabels
                    )
                    showSession = true
                } label: {
                    Label("开始模考（题池 \(poolCount) 道）", systemImage: "timer")
                        .appFont(16, .bold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(poolCount == 0)
                .accessibilityIdentifier("quiz.mock.start")
            } footer: {
                Text("混合卷教基与学科体育各半。答题中可标记待复查、跳过，用答题卡跳转；到时自动交卷，交卷出成绩单并保存记录。")
                    .appFont(13, .medium)
                    .lineSpacing(4)
            }

            if !mockOnlyRecords.isEmpty {
                Section("模考记录") {
                    ForEach(mockOnlyRecords) { record in
                        NavigationLink {
                            QuizMockReportView(record: record, context: context)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(record.title)
                                        .appFont(16, .semibold)
                                    Text(record.submittedAt.formatted(
                                        date: .abbreviated, time: .shortened))
                                        .appFont(13, .medium)
                                        .foregroundColor(AppTheme.deepSecondaryText)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text("\(record.score) 分")
                                        .appFont(16, .bold)
                                        .foregroundColor(AppTheme.blue)
                                    Text("正确率 \(quizPercentText(record.accuracy))")
                                        .appFont(13, .medium)
                                        .foregroundColor(AppTheme.deepSecondaryText)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .accessibilityIdentifier("quiz.mock.record.\(record.id)")
                    }
                }
            }
        }
        .pageListStyle()
        .navigationTitle("计时模考")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showSession) {
            if let descriptor {
                QuizSessionView(custom: descriptor)
            }
        }
        .alert("放弃进行中的模考？", isPresented: $showDiscardConfirm) {
            Button("取消", role: .cancel) {}
            Button("放弃", role: .destructive) { store.discardActiveMock() }
        } message: {
            Text("放弃后本卷作答不会保存，也不会记入成绩。")
        }
    }
}

// MARK: 成绩单 / 错题分析（模考与章节随机共用）
//
// 模考：分数 + 章节分布 + 逐题回顾（原样）。
// 章节随机（record.isChapterRandom）：分数/正确率/用时 + 按题型、
// 按章节、按知识点归类 + 错题列表（题干/我的答案/正确答案/解析）+
// 一键重练错题（错题重练会话：选项重排、连对 2 次移出错题本，
// 与错题本同规）。错题自动进错题本由交卷判分 recordAnswer 保证，
// 本页只读 store.wrongQuestions() 核对并明示。

struct QuizMockReportView: View {
    let record: QuizMockRecord
    let context: QuizModesContext
    @ObservedObject private var store = QuizStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var descriptor: QuizCustomDescriptor?
    @State private var showReview = false

    private var isChapterRandom: Bool { record.isChapterRandom }

    /// 本组题目（按记录顺序；题库已更新缺题时跳过，不崩）。
    private var questions: [QuizQuestion] {
        record.questionIds.compactMap { store.question(id: $0) }
    }

    private var wrongQuestions: [QuizQuestion] {
        questions.filter { !$0.isCorrect(selected: record.selections[$0.id] ?? []) }
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Text("\(record.score) 分")
                        .appFont(40, .bold)
                        .foregroundColor(AppTheme.blue)
                        .accessibilityIdentifier(isChapterRandom
                            ? "quiz.chapterRandom.report.score"
                            : "quiz.mock.report.score")
                    Text("答对 \(record.correctCount) / \(record.total) 题 · 正确率 \(quizPercentText(record.accuracy))")
                        .appFont(16, .semibold)
                        .multilineTextAlignment(.center)
                    Text(elapsedText)
                        .appFont(14, .medium)
                        .foregroundColor(AppTheme.deepSecondaryText)
                        .multilineTextAlignment(.center)
                    if isChapterRandom {
                        Text(wrongBookText)
                            .appFont(14, .semibold)
                            .foregroundColor(wrongQuestions.isEmpty ? .green : .red)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("quiz.chapterRandom.report.wrongBook")
                    }
                    Text(record.submittedAt.formatted(date: .abbreviated, time: .shortened))
                        .appFont(13, .medium)
                        .foregroundColor(AppTheme.deepSecondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }

            if isChapterRandom, let typeBreakdown = record.typeBreakdown,
               !typeBreakdown.isEmpty {
                Section("按题型归类") {
                    ForEach(typeBreakdown) { item in breakdownRow(item) }
                }
            }

            Section("按章节对错分布") {
                ForEach(record.breakdown) { item in breakdownRow(item) }
            }

            if isChapterRandom, let knowledgeBreakdown = record.knowledgeBreakdown,
               !knowledgeBreakdown.isEmpty {
                Section("按知识点归类") {
                    ForEach(knowledgeBreakdown) { item in breakdownRow(item) }
                }
            }

            if isChapterRandom {
                Section("错题分析（\(wrongQuestions.count) 道）") {
                    if wrongQuestions.isEmpty {
                        Label("全部答对，没有错题。", systemImage: "checkmark.seal.fill")
                            .appFont(15, .semibold)
                            .foregroundColor(.green)
                            .accessibilityIdentifier("quiz.chapterRandom.report.wrongEmpty")
                    } else {
                        ForEach(Array(wrongQuestions.enumerated()), id: \.element.id) { index, question in
                            wrongQuestionRow(index: index, question: question)
                        }
                    }
                }
            }

            Section {
                if isChapterRandom, !wrongQuestions.isEmpty {
                    Button {
                        openWrongRetry()
                    } label: {
                        Label("一键重练错题（\(wrongQuestions.count) 道）",
                              systemImage: "arrow.counterclockwise.circle.fill")
                            .appFont(16, .bold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("quiz.chapterRandom.retryWrong")
                }
                Button {
                    openReview(startAtFirstWrong: false)
                } label: {
                    Label("逐题回顾", systemImage: "list.bullet.rectangle")
                        .appFont(16, .bold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("quiz.mock.report.review")
                Button {
                    openReview(startAtFirstWrong: true)
                } label: {
                    Label("只看错题位置开始回顾", systemImage: "exclamationmark.circle")
                        .appFont(15, .semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
            }
        }
        .pageListStyle()
        .navigationTitle(isChapterRandom ? "成绩与错题分析" : "成绩单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("关闭") { dismiss() }
                    .accessibilityIdentifier(isChapterRandom
                        ? "quiz.chapterRandom.report.close"
                        : "quiz.mock.report.close")
            }
        }
        .navigationDestination(isPresented: $showReview) {
            if let descriptor {
                QuizSessionView(custom: descriptor)
            }
        }
    }

    private var elapsedText: String {
        if isChapterRandom {
            let requested = record.requestedCount.map { "所选 \($0) 题 · " } ?? ""
            return "\(requested)实际 \(record.total) 题 · 用时 \(quizDurationText(seconds: record.elapsedSeconds)) · 标记 \(record.markedIds.count) 题"
        }
        return "用时 \(quizDurationText(seconds: record.elapsedSeconds)) / 限时 \(quizDurationText(seconds: record.timeLimitSeconds)) · 标记 \(record.markedIds.count) 题"
    }

    /// 错题是否已在错题本里（交卷判分自动入本；重练连对掌握后
    /// 回看旧记录时可能已移出，按当前状态如实说）。
    private var wrongBookText: String {
        let wrongIds = Set(wrongQuestions.map(\.id))
        guard !wrongIds.isEmpty else { return "本组无错题，错题本无新增。" }
        let inBook = store.wrongQuestions().filter { wrongIds.contains($0.id) }.count
        if inBook == wrongIds.count {
            return "错题已自动加入错题本（\(inBook) 道）。"
        }
        return "本组错题 \(wrongIds.count) 道，其中 \(inBook) 道仍在错题本（已掌握的已移出）。"
    }

    private func breakdownRow(_ item: QuizChapterBreakdown) -> some View {
        HStack(spacing: 10) {
            Text(item.title)
                .appFont(15, .medium)
                .lineLimit(2)
            Spacer(minLength: 4)
            Text("对 \(item.correct) / \(item.total)")
                .appFont(14, .semibold)
                .foregroundColor(
                    (item.accuracy ?? 1) < 0.6 ? .red : AppTheme.deepSecondaryText)
                .lineLimit(1)
                .fixedSize()
            Text(quizPercentText(item.accuracy))
                .appFont(14, .bold)
                .frame(width: 52, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }

    /// 错题行：题干 + 我的答案 + 正确答案 + 解析 + 知识点标签。
    private func wrongQuestionRow(index: Int, question: QuizQuestion) -> some View {
        let mine = record.selections[question.id] ?? []
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("错题 \(index + 1)")
                    .appFont(13, .bold)
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.red.opacity(0.85))
                    .cornerRadius(999)
                Text(question.type.title)
                    .appFont(13, .semibold)
                    .foregroundColor(AppTheme.deepSecondaryText)
                    .lineLimit(1)
                if mine.isEmpty {
                    Text("未答")
                        .appFont(13, .bold)
                        .foregroundColor(.orange)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }
            if let material = question.material, !material.isEmpty {
                Text(material)
                    .appFont(14, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(question.stem)
                .appFont(16, .semibold)
                .foregroundColor(.primary)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("quiz.chapterRandom.wrong.\(question.id)")
            Text("我的答案：\(answerText(keys: mine, question: question))")
                .appFont(15, .medium)
                .foregroundColor(.red)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
            Text("正确答案：\(answerText(keys: question.answer, question: question))")
                .appFont(15, .semibold)
                .foregroundColor(.green)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
            Text("解析：\(question.explanation.isEmpty ? "暂无解析。" : question.explanation)")
                .appFont(15, .medium)
                .foregroundColor(.primary)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
            if !question.knowledgeTags.isEmpty {
                Text("知识点：\(question.knowledgeTags.joined(separator: "、"))")
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
                    .lineSpacing(4)
            }
        }
        .padding(.vertical, 6)
    }

    /// 答案文案：字母 + 选项原文，未答明示。
    private func answerText(keys: [String], question: QuizQuestion) -> String {
        guard !keys.isEmpty else { return "未答" }
        let byKey = Dictionary(uniqueKeysWithValues: question.options.map { ($0.key, $0.text) })
        return keys.sorted().map { key in
            let text = byKey[key.uppercased()] ?? ""
            return text.isEmpty ? key.uppercased() : "\(key.uppercased()). \(text)"
        }.joined(separator: "；")
    }

    /// 一键重练错题：走错题重练会话（filter .wrong → 选项重排、
    /// 逐题判分、连对 2 次掌握移出错题本，与错题本同规）。
    private func openWrongRetry() {
        descriptor = QuizCustomDescriptor(
            id: "wrongRetry-\(record.id)-\(UUID().uuidString)",
            title: "错题重练",
            questionIds: wrongQuestions.map(\.id),
            mode: .practice,
            filter: .wrong,
            kind: "wrongRetry",
            forceRestart: true,
            chapterLabels: context.chapterLabels,
            knowledgeTitles: context.knowledgeTitles
        )
        showReview = true
    }

    private func openReview(startAtFirstWrong: Bool) {
        var startIndex = 0
        if startAtFirstWrong {
            startIndex = record.questionIds.firstIndex { qid in
                guard let q = store.question(id: qid) else { return false }
                return !q.isCorrect(selected: record.selections[qid] ?? [])
            } ?? 0
        }
        descriptor = QuizCustomDescriptor(
            id: "review-\(record.id)",
            title: "\(record.title) · 回顾",
            questionIds: record.questionIds,
            mode: .exam,
            kind: "review",
            initialSelections: record.selections,
            initialMarkedIds: record.markedIds,
            submitted: true,
            initialIndex: startIndex,
            chapterLabels: context.chapterLabels
        )
        showReview = true
    }
}

// MARK: 学习统计

struct QuizStatsView: View {
    let context: QuizModesContext
    @ObservedObject private var store = QuizStore.shared

    private var chapterStats: [QuizGroupStat] {
        QuizStatisticsEngine.groupStats(
            questions: store.questions,
            records: store.records,
            groupKey: { $0.chapterGroupKey },
            groupTitle: { context.chapterLabels[$0] ?? $0 })
    }

    private var knowledgeStats: [QuizGroupStat] {
        let primary = QuizStarResolver.primaryKnowledgeByQuestion(
            mappings: store.bank.mappings)
        return QuizStatisticsEngine.groupStats(
            questions: store.questions,
            records: store.records,
            groupKey: { primary[$0.id] },
            groupTitle: { context.knowledgeTitles[$0] ?? $0 })
    }

    var body: some View {
        let overall = store.overallStats()
        let daily = QuizStatisticsEngine.dailyStats(events: store.answerEvents, days: 14)
        let chapters = chapterStats
        let weakChapters = QuizStatisticsEngine.weakestFirst(chapters, limit: 10)
        let rankedChapters = QuizStatisticsEngine.weakestFirst(chapters, limit: chapters.count)
        let knowledge = knowledgeStats
        let weakKnowledge = QuizStatisticsEngine.weakestFirst(
            knowledge.filter { $0.attempted >= 2 }, limit: 15)
        let maxDaily = max(daily.map(\.answered).max() ?? 0, 1)

        List {
            Section("总览") {
                HStack(spacing: 10) {
                    statBlock(title: "累计已答", value: "\(overall.attempted)")
                    statBlock(title: "首次正确率", value: quizPercentText(overall.firstAccuracy))
                    statBlock(title: "当前正确率", value: quizPercentText(overall.currentAccuracy))
                    statBlock(title: "错题", value: "\(overall.wrong)")
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)
            }

            Section("近 14 天趋势") {
                ForEach(daily) { day in
                    HStack(spacing: 10) {
                        Text(day.day.formatted(.dateTime.month().day()))
                            .appFont(13, .medium)
                            .foregroundColor(AppTheme.deepSecondaryText)
                            .frame(width: 52, alignment: .leading)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(AppTheme.divider.opacity(0.5))
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(AppTheme.blue.opacity(0.75))
                                    .frame(width: geo.size.width
                                           * Double(day.answered) / Double(maxDaily))
                            }
                        }
                        .frame(height: 14)
                        Text("\(day.answered) 题")
                            .appFont(13, .semibold)
                            .frame(width: 58, alignment: .trailing)
                        Text(quizPercentText(day.accuracy))
                            .appFont(13, .medium)
                            .foregroundColor(AppTheme.deepSecondaryText)
                            .frame(width: 44, alignment: .trailing)
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("薄弱章节（正确率最低）") {
                if weakChapters.isEmpty {
                    Text("还没有作答记录，先做几道题再来看。")
                        .appFont(14, .medium)
                        .foregroundColor(AppTheme.deepSecondaryText)
                } else {
                    ForEach(weakChapters) { stat in
                        groupRow(stat)
                    }
                }
            }

            Section("薄弱知识点（已答至少 2 题）") {
                if weakKnowledge.isEmpty {
                    Text("暂无已答至少 2 题的知识点。")
                        .appFont(14, .medium)
                        .foregroundColor(AppTheme.deepSecondaryText)
                } else {
                    ForEach(weakKnowledge) { stat in
                        groupRow(stat)
                    }
                }
            }

            Section("全部章节正确率排行（低到高）") {
                ForEach(rankedChapters) { stat in
                    groupRow(stat)
                }
                if rankedChapters.isEmpty {
                    Text("暂无章节作答数据。")
                        .appFont(14, .medium)
                        .foregroundColor(AppTheme.deepSecondaryText)
                }
            }
        }
        .pageListStyle()
        .navigationTitle("学习统计")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("quiz.stats")
    }

    private func statBlock(title: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .appFont(17, .bold)
                .foregroundColor(.primary)
            Text(title)
                .appFont(13, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(AppTheme.noteBackground)
        .cornerRadius(12)
    }

    private func groupRow(_ stat: QuizGroupStat) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(stat.title)
                    .appFont(15, .semibold)
                    .lineLimit(2)
                Text("已答 \(stat.attempted) / \(stat.total) · 错题 \(stat.wrong)")
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
            }
            Spacer()
            Text(quizPercentText(stat.accuracy))
                .appFont(16, .bold)
                .foregroundColor((stat.accuracy ?? 1) < 0.6 ? .red : AppTheme.blue)
        }
        .padding(.vertical, 3)
    }
}
