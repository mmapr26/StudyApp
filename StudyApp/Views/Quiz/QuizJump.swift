import Foundation
import SwiftUI

// MARK: - 真题 / 考频标识点击跳转（第 5 项）
//
// 点击 autoFreq 徽标（知识点「高频 N」/ 章节「高频章 N」）直接定位到
// 该知识点 / 章节映射的题目，不是跳章节开头：
// - 知识点→题目关系来自题库 mappings（primary + secondary，
//   uncertain 不挂跳转）；主考点题在前、关联考点题在后，
//   同角色内按题库顺序，定位后左右滑动 / 上一题下一题浏览相邻题；
// - 目标题在本机缓存（已同步 / 导入 / 私人包内置）时直接打开；
// - 未缓存时按需下载所在分片（复用 quizPrivate 私有同步机制，
//   见 QuizStore.ensureQuestions），下载中显示加载态，
//   失败显式报错并给重试，不静默失败；
// - 题目页以 sheet 呈现，关掉即回到原章节 / 知识点位置，
//   底层导航与滚动位置全程不动，不丢浏览位置。
//
// 一题多处标记（第 7 项）：secondary 知识点处挂蓝色虚线「关联 N」
// 徽标（见 AutoFreq.swift），点按只跳关联题组；题目详情（本页与
// 刷题页解析区）反向列主考点 + 次考点，点任一考点以 sheet 打开
// 对应卡片翻页器，关掉回题目原处。考频只计 primary，关联标记
// 不重复计数。
//
// 商业题库不进公开仓库 / 公开包 / content.json：跳转只读本机已注入
// 题库的 mappings 与题目，未缓存题目只经登录后的私有通道下载。

/// UI 测试种子启动参数（合成自写题，不进正式数据）：
/// - cached：映射题全在本机，验缓存直达 / 滑动 / 返回原位置；
/// - download：映射含一道未缓存题，首次下载模拟失败、重试成功，
///   验加载态 / 失败重试。种子映射见 AutoFreqStore.seedMappings，
///   种子题目见 QuizModels.swift 的 QuizJumpSeed。
enum QuizJumpSeedArgs {
    static let cached = "-uitest-quizjump-seed"
    static let download = "-uitest-quizjump-download-seed"

    static var isActive: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains(cached) || args.contains(download)
    }
}

/// 一道跳转目标题：题目 id + 与该知识点的关系（primary 主考点 /
/// secondary 关联考点）。uncertain 映射不生成目标。
struct QuizJumpTarget: Identifiable, Hashable {
    let questionId: String
    let role: String

    var id: String { questionId }
    var isPrimary: Bool { role == "primary" }
    var roleTitle: String { isPrimary ? "主考点" : "关联考点" }
}

/// mappings → 跳转目标的纯函数筛选（口径与数据侧一致）：
/// 只挂 primary / secondary 且 uncertain == false；同一题多条映射
/// 只留一条（primary 优先）；主考点在前，同角色按题库顺序
/// （未缓存题排在同角色已缓存题之后），最后按 id 保证结果确定。
/// onlyRole 非空时在去重后按最终角色过滤（点「关联 N」徽标只看
/// 关联题；同一题对该知识点已有 primary 时不算关联，与关联徽标
/// 计数口径一致）。
enum QuizJumpResolver {
    static func targets(mappings: [QuizMapping],
                        knowledgeIds: Set<String>,
                        questionOrder: [String: Int],
                        onlyRole: String? = nil) -> [QuizJumpTarget] {
        var roleByQuestion: [String: String] = [:]
        for mapping in mappings {
            guard knowledgeIds.contains(mapping.knowledgeId),
                  !mapping.uncertain,
                  mapping.role == "primary" || mapping.role == "secondary"
            else { continue }
            if roleByQuestion[mapping.questionId] == "primary" { continue }
            roleByQuestion[mapping.questionId] = mapping.role
        }
        return roleByQuestion
            .filter { onlyRole == nil || $0.value == onlyRole }
            .map { QuizJumpTarget(questionId: $0.key, role: $0.value) }
            .sorted {
                if $0.isPrimary != $1.isPrimary { return $0.isPrimary }
                let lhs = questionOrder[$0.questionId] ?? Int.max
                let rhs = questionOrder[$1.questionId] ?? Int.max
                if lhs != rhs { return lhs < rhs }
                return $0.questionId < $1.questionId
            }
    }
}

/// 一次跳转请求：徽标点按时按当时 mappings 解析好目标题组，
/// sheet 打开后只负责取题（缓存直达 / 按需下载分片）与呈现。
struct QuizJumpRequest: Identifiable {
    let id = UUID()
    /// sheet 标题：知识点名 / 章节名（调用方传入，空则用通用标题）。
    let title: String
    let targets: [QuizJumpTarget]
}

/// 全局跳转协调器：徽标散布在教基 / 体育 / 搜索 / 卡片详情 / 刷题
/// 多处，统一经这里弹 sheet（挂在 ContentView 根部），
/// 避免每处各挂一份 sheet 状态、也保证返回时原位置不动。
@MainActor
final class QuizJumpStore: ObservableObject {
    static let shared = QuizJumpStore()

    @Published var request: QuizJumpRequest?

    private init() {}

    func present(title: String, targets: [QuizJumpTarget]) {
        request = QuizJumpRequest(
            title: title.isEmpty ? "相关题目" : title,
            targets: targets
        )
    }
}

/// 挂在 App 根部一次：有跳转请求就弹题目页 sheet。
struct QuizJumpSheetModifier: ViewModifier {
    @ObservedObject private var jumpStore = QuizJumpStore.shared

    func body(content: Content) -> some View {
        content.sheet(item: $jumpStore.request) { request in
            QuizJumpView(request: request)
        }
    }
}

extension View {
    func quizJumpSheet() -> some View {
        modifier(QuizJumpSheetModifier())
    }
}

// MARK: - 题目详情反向考点（第 7 项）

/// 一道题的主考点 + 次考点列表：主考点橙色实底 chip、次考点蓝色
/// 虚线 chip（与卡片处徽标同一套视觉区分）；点任一行以 sheet 打开
/// 对应卡片翻页器（定位到该卡，可前后翻），关掉回题目原处，
/// 不动底层导航。映射知识点找不到卡片时如实列出但不可点。
/// 自动高频标识开关关掉时整区隐藏（与徽标同一标识层）。
struct QuestionKnowledgeRefsView: View {
    let questionId: String
    /// 无障碍 id 前缀：跳转页 "quizjump"、刷题页 "quiz"。
    var accessibilityPrefix: String = "quizjump"

    @ObservedObject private var autoFreq = AutoFreqStore.shared
    @State private var selectedCard: KnowledgeCardRef?

    var body: some View {
        let refs = autoFreq.questionKnowledgeRefs(questionId: questionId)
        if autoFreq.enabled && !refs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("主考点与关联考点")
                    .appFont(15, .bold)
                    .foregroundColor(.primary)
                ForEach(refs) { ref in
                    refRow(ref)
                }
                Text("考频只计主考点，关联考点只作标记、不重复计数。点考点可跳回对应卡片。")
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
                    .lineSpacing(4)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .studyCard()
            .sheet(item: $selectedCard) { card in
                KnowledgeCardSheetView(ref: card)
            }
        }
    }

    private func refRow(_ ref: QuestionKnowledgeRef) -> some View {
        Button {
            selectedCard = ref.card
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Text(ref.roleTitle)
                    .appFont(12, .bold)
                    .foregroundColor(ref.isPrimary ? .white : AppTheme.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(ref.isPrimary
                                ? Color.orange
                                : AppTheme.blue.opacity(0.06))
                    .cornerRadius(999)
                    .overlay(
                        RoundedRectangle(cornerRadius: 999)
                            .stroke(ref.isPrimary
                                    ? Color.orange
                                    : AppTheme.blue.opacity(0.65),
                                    style: StrokeStyle(
                                        lineWidth: 1,
                                        dash: ref.isPrimary ? [] : [3, 2]))
                    )
                    .fixedSize()
                VStack(alignment: .leading, spacing: 3) {
                    Text(ref.title)
                        .appFont(15, .semibold)
                        .foregroundColor(.primary)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(4)
                    Text(ref.location)
                        .appFont(13, .medium)
                        .foregroundColor(AppTheme.deepSecondaryText)
                }
                Spacer()
                if ref.card != nil {
                    Image(systemName: "chevron.right")
                        .appFont(13, .semibold)
                        .foregroundColor(AppTheme.deepSecondaryText)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.pageBackground)
            .cornerRadius(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(ref.card == nil)
        .accessibilityLabel("\(ref.roleTitle)：\(ref.title)，\(ref.location)"
                            + (ref.card == nil ? "" : "，点按打开卡片"))
        .accessibilityIdentifier(
            "\(accessibilityPrefix).knowledge.\(ref.role).\(ref.card?.cardId ?? "unresolved")")
    }
}

/// 考点卡片 sheet：复用教基 / 体育卡片翻页器并定位到该卡，
/// 关掉回题目详情原处。内容已变、卡片找不到时显式说明。
struct KnowledgeCardSheetView: View {
    let ref: KnowledgeCardRef

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var contentStore: ContentStore

    var body: some View {
        NavigationStack {
            Group {
                if let pager = pagerView {
                    pager
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "tray")
                            .appFont(40, .medium)
                            .foregroundColor(AppTheme.blue)
                        Text("卡片未找到")
                            .appFont(18, .bold)
                            .foregroundColor(.primary)
                        Text("当前内容里没有「\(ref.title)」这张卡片，内容可能已更新。")
                            .appFont(15, .medium)
                            .foregroundColor(AppTheme.deepSecondaryText)
                            .multilineTextAlignment(.center)
                            .lineSpacing(5)
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationTitle(ref.title)
                    .navigationBarTitleDisplayMode(.inline)
                }
            }
            .background(AppTheme.pageBackground.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .accessibilityIdentifier("knowledgejump.close")
                }
            }
        }
    }

    private var pagerView: AnyView? {
        switch ref.kind {
        case .beisong:
            guard let chapter = contentStore.beisongChapter(id: ref.chapterId),
                  chapter.cards.contains(where: { $0.id == ref.cardId })
            else { return nil }
            return AnyView(BeisongCardPagerView(
                chapter: chapter, initialCardId: ref.cardId,
                currentCardId: .constant(nil)))
        case .tiyu:
            guard let card = contentStore.tiyuCard(id: ref.cardId)
            else { return nil }
            return AnyView(TiyuCardPagerView.pager(
                for: card, contentStore: contentStore,
                currentCardId: .constant(nil)))
        }
    }
}

// MARK: - 跳转题目页（sheet）

struct QuizJumpView: View {
    let request: QuizJumpRequest

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = QuizStore.shared
    @ObservedObject private var auth = FirebaseAuthStore.shared

    private enum Phase {
        case loading
        case ready
        case failed(String)
        case empty
    }

    @State private var phase: Phase = .loading
    @State private var questions: [QuizQuestion] = []
    @State private var index = 0
    @State private var selections: [String: [String]] = [:]
    @State private var revealedIds: Set<String> = []
    @State private var showLogin = false

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .loading:
                    loadingView
                case .ready:
                    readyView
                case .failed(let message):
                    failedView(message)
                case .empty:
                    emptyView
                }
            }
            .background(AppTheme.pageBackground.ignoresSafeArea())
            .navigationTitle(request.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .accessibilityIdentifier("quizjump.close")
                }
            }
        }
        .sheet(isPresented: $showLogin) {
            LoginView(auth: auth)
        }
        .task {
            await load()
        }
    }

    // MARK: 加载 / 失败重试 / 空

    private var loadingView: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)
            Text(store.isFetchingChunk ? "正在下载题目所在分片…" : "正在打开题目…")
                .appFont(15, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("quizjump.loading")
    }

    private func failedView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .appFont(40, .medium)
                .foregroundColor(.orange)
            Text("题目没打开")
                .appFont(18, .bold)
                .foregroundColor(.primary)
            Text(message)
                .appFont(15, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(5)
                .accessibilityIdentifier("quizjump.error")
            HStack(spacing: 10) {
                if !auth.isSignedIn {
                    Button("登录") { showLogin = true }
                        .buttonStyle(.bordered)
                        .appFont(15, .semibold)
                        .accessibilityIdentifier("quizjump.login")
                }
                Button("重试") {
                    Task { await load() }
                }
                .buttonStyle(.borderedProminent)
                .appFont(15, .semibold)
                .accessibilityIdentifier("quizjump.retry")
            }
            Text("关掉后回到刚才看的位置，不会丢浏览进度。")
                .appFont(13, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .appFont(40, .medium)
                .foregroundColor(AppTheme.blue)
            Text("暂无可跳转的题目")
                .appFont(18, .bold)
                .foregroundColor(.primary)
            Text("当前题库没有这个知识点已确认的映射题（不确定的映射不挂跳转）。同步或导入带 mappings 的题库后再试。")
                .appFont(15, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(5)
                .accessibilityIdentifier("quizjump.empty")
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @MainActor
    private func load() async {
        phase = .loading
        guard !request.targets.isEmpty else {
            phase = .empty
            return
        }
        do {
            let fetched = try await store.ensureQuestions(
                ids: request.targets.map(\.questionId)
            )
            questions = fetched
            index = min(index, max(fetched.count - 1, 0))
            phase = fetched.isEmpty ? .empty : .ready
        } catch let error as QuizJumpFetchError {
            phase = .failed(error.userMessage)
        } catch {
            phase = .failed("题目加载失败，请检查网络后重试。")
        }
    }

    // MARK: 题目页（左右滑动 + 上一题/下一题）

    private var readyView: some View {
        VStack(spacing: 0) {
            progressHeader
            TabView(selection: $index) {
                ForEach(Array(questions.enumerated()), id: \.element.id) { pageIndex, question in
                    questionPage(question, target: target(at: pageIndex))
                        .tag(pageIndex)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .accessibilityIdentifier("quizjump.pager")
            bottomBar
        }
    }

    private func target(at pageIndex: Int) -> QuizJumpTarget? {
        request.targets.indices.contains(pageIndex) ? request.targets[pageIndex] : nil
    }

    private var progressHeader: some View {
        HStack {
            Text("第 \(index + 1) / \(questions.count) 题")
                .appFont(15, .bold)
                .foregroundColor(.primary)
            if let target = target(at: index) {
                Text(target.roleTitle)
                    .appFont(12, .bold)
                    .foregroundColor(target.isPrimary ? .white : AppTheme.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(target.isPrimary ? Color.orange : AppTheme.noteBackground)
                    .cornerRadius(999)
            }
            Spacer()
            Text("左右滑动看相邻题")
                .appFont(13, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .accessibilityIdentifier("quizjump.progress")
    }

    private func questionPage(_ question: QuizQuestion, target: QuizJumpTarget?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                questionCard(question, target: target)
                if revealedIds.contains(question.id) {
                    explanationCard(question)
                }
                // 一题多处标记反向显示：主考点 + 次考点，可点跳回卡片。
                QuestionKnowledgeRefsView(questionId: question.id,
                                          accessibilityPrefix: "quizjump")
            }
            .padding(16)
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity)
        }
    }

    private func questionCard(_ question: QuizQuestion, target _: QuizJumpTarget?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Text(question.type.title)
                    .appFont(13, .bold)
                    .foregroundColor(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(AppTheme.blue)
                    .cornerRadius(999)
                // 真题出处：来源 + 年份随题显示，不另编标识。
                if let source = question.source, !source.isEmpty {
                    Text(source)
                        .appFont(13, .medium)
                        .foregroundColor(AppTheme.deepSecondaryText)
                }
                if let year = question.year {
                    Text("\(year)年")
                        .appFont(13, .medium)
                        .foregroundColor(AppTheme.deepSecondaryText)
                }
                Spacer()
                if let record = store.records[question.id],
                   record.wrongCount > 0, !record.mastered {
                    Label("错题", systemImage: "exclamationmark.circle.fill")
                        .appFont(13, .bold)
                        .foregroundColor(.red)
                }
            }

            if let material = question.material, !material.isEmpty {
                Text(material)
                    .appFont(15, .medium)
                    .foregroundColor(.primary)
                    .lineSpacing(6)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.noteBackground)
                    .cornerRadius(12)
            }

            Text(question.stem)
                .appFont(18, .semibold)
                .foregroundColor(.primary)
                .lineSpacing(6)
                .accessibilityIdentifier("quizjump.stem.\(question.id)")

            VStack(spacing: 12) {
                ForEach(Array(question.options.enumerated()), id: \.element.key) { optionIndex, option in
                    optionButton(question: question,
                                 option: option,
                                 displayLabel: displayLabel(optionIndex))
                }
            }

            if !revealedIds.contains(question.id) {
                Button {
                    confirm(question)
                } label: {
                    Text("确认答案")
                        .appFont(16, .bold)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .disabled((selections[question.id] ?? []).isEmpty)
                .accessibilityIdentifier("quizjump.confirm.\(question.id)")
            }
        }
        .padding(18)
        .studyCard()
    }

    private func optionButton(question: QuizQuestion, option: QuizOption,
                              displayLabel: String) -> some View {
        let selected = (selections[question.id] ?? []).contains(option.key)
        let revealed = revealedIds.contains(question.id)
        let isCorrect = question.correctAnswerSet.contains(option.key)
        let background: Color = {
            if revealed && isCorrect { return Color.green.opacity(0.16) }
            if revealed && selected && !isCorrect { return Color.red.opacity(0.14) }
            if selected { return AppTheme.blue.opacity(0.14) }
            return AppTheme.pageBackground
        }()
        let border: Color = {
            if revealed && isCorrect { return .green }
            if revealed && selected && !isCorrect { return .red }
            if selected { return AppTheme.blue }
            return AppTheme.divider
        }()

        return Button {
            toggleOption(question: question, key: option.key)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Text(displayLabel)
                    .appFont(16, .bold)
                    .foregroundColor(selected || (revealed && isCorrect) ? .white : AppTheme.blue)
                    .frame(width: 34, height: 34)
                    .background(selected || (revealed && isCorrect) ? AppTheme.blue : AppTheme.noteBackground)
                    .clipShape(Circle())
                if !option.text.isEmpty {
                    Text(option.text)
                        .appFont(16, .medium)
                        .foregroundColor(.primary)
                        .lineSpacing(5)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                if revealed && isCorrect {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                } else if revealed && selected {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.red)
                } else if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(AppTheme.blue)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(border, lineWidth: selected || revealed ? 2 : 1)
            )
            .cornerRadius(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(revealed)
        .accessibilityIdentifier("quizjump.option.\(question.id).\(displayLabel)")
        .accessibilityLabel("选项 \(displayLabel)：\(option.text)")
    }

    private func explanationCard(_ question: QuizQuestion) -> some View {
        let selected = selections[question.id] ?? []
        let correct = question.isCorrect(selected: selected)
        return VStack(alignment: .leading, spacing: 10) {
            Label(correct ? "回答正确" : "回答错误",
                  systemImage: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                .appFont(17, .bold)
                .foregroundColor(correct ? .green : .red)
                .accessibilityIdentifier("quizjump.result.\(question.id)")
            Text("正确答案：\(correctDisplayLabels(question))")
                .appFont(15, .bold)
                .foregroundColor(.primary)
            Text(question.explanation.isEmpty ? "暂无解析。" : question.explanation)
                .appFont(15, .medium)
                .foregroundColor(.primary)
                .lineSpacing(6)
                .accessibilityIdentifier("quizjump.explanation.\(question.id)")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(correct ? Color.green.opacity(0.10) : Color.red.opacity(0.08))
        .cornerRadius(16)
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation { index = max(index - 1, 0) }
            } label: {
                Label("上一题", systemImage: "chevron.left")
                    .appFont(15, .semibold)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .disabled(index == 0)
            .accessibilityIdentifier("quizjump.previous")

            Button {
                withAnimation { index = min(index + 1, questions.count - 1) }
            } label: {
                Label("下一题", systemImage: "chevron.right")
                    .appFont(15, .semibold)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .disabled(index >= questions.count - 1)
            .accessibilityIdentifier("quizjump.next")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.cardBackground)
        .overlay(alignment: .top) {
            Rectangle().fill(AppTheme.divider).frame(height: 0.5)
        }
    }

    // MARK: 作答（记录进刷题进度，与刷题页同一套记录）

    private func toggleOption(question: QuizQuestion, key: String) {
        guard !revealedIds.contains(question.id) else { return }
        var selected = selections[question.id] ?? []
        if question.type == .multiple {
            if selected.contains(key) {
                selected.removeAll { $0 == key }
            } else {
                selected.append(key)
            }
        } else {
            selected = [key]
        }
        selections[question.id] = selected
    }

    private func confirm(_ question: QuizQuestion) {
        let selected = selections[question.id] ?? []
        guard !selected.isEmpty, !revealedIds.contains(question.id) else { return }
        store.recordAnswer(question: question, selected: selected, shuffledRetry: false)
        revealedIds.insert(question.id)
    }

    private func displayLabel(_ optionIndex: Int) -> String {
        let labels = ["A", "B", "C", "D", "E", "F", "G", "H"]
        return labels.indices.contains(optionIndex) ? labels[optionIndex] : "\(optionIndex + 1)"
    }

    private func correctDisplayLabels(_ question: QuizQuestion) -> String {
        question.options.enumerated()
            .compactMap { optionIndex, option in
                question.correctAnswerSet.contains(option.key)
                    ? displayLabel(optionIndex) : nil
            }
            .joined(separator: "、")
    }
}
