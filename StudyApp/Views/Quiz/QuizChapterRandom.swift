import SwiftUI

// MARK: - 章节随机刷题（v2.13.10）
//
// 用户需求：「每章节刷题有随机刷题，然后每次随机刷题数量 20 或 30，
// 刷完后提交，然后会有错题分析」。
// 入口在章节答题页信息栏下方（QuizSessionView 的「本章随机刷题」行，
// 教基章 / 体育子章节 / 未归类分类同口径），选章节后进本设置页：
// - 题量只给 20 / 30 两档；本章题量不足时按实际量抽并明示实际题数。
// - 答题复用自定义题单会话（exam 模式：不即时判分，可跳过 /
//   标记待复查 / 答题卡跳转，点提交统一判分），不复制答题 UI。
// - 提交后出成绩 + 错题分析（QuizMockReportView 通用页），错题经
//   交卷判分 recordAnswer 自动进错题本，成绩记录与模考同存本地、
//   在本页下方按章回看。

struct QuizChapterRandomSetupView: View {
    let category: QuizCategory
    let context: QuizModesContext
    @ObservedObject private var store = QuizStore.shared
    @State private var count = 20
    @State private var descriptor: QuizCustomDescriptor?
    @State private var showSession = false

    /// 本章题池（与章节答题页「全部」范围同一口径）。
    private var pool: [QuizQuestion] {
        store.questions(in: category, filter: .all)
    }

    private var actualCount: Int {
        QuizChapterRandomEngine.actualCount(poolCount: pool.count, requestedCount: count)
    }

    private var records: [QuizMockRecord] {
        store.chapterRandomRecords(chapterId: category.id)
    }

    /// 本章未提交的章节随机会话（中途退出回来可续做，不丢已选答案）。
    private var activeSession: QuizSessionState? {
        guard let session = store.session,
              session.sessionKind == "chapterRandom",
              session.chapterId == category.id,
              !session.submitted, !session.questionIds.isEmpty else { return nil }
        return session
    }

    var body: some View {
        List {
            Section("本章随机") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(category.title)
                        .appFont(17, .bold)
                        .foregroundColor(.primary)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                    if !category.subtitle.isEmpty {
                        Text(category.subtitle)
                            .appFont(13, .medium)
                            .foregroundColor(AppTheme.deepSecondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    Text(pool.isEmpty
                         ? "本章暂无题目，正式题库灌入后可随机刷。"
                         : "本章共 \(pool.count) 题，本次实际抽 \(actualCount) 题"
                            + (pool.count < count ? "（本章题量不足，按实际量抽）" : ""))
                        .appFont(15, .semibold)
                        .foregroundColor(pool.isEmpty
                            ? AppTheme.deepSecondaryText : AppTheme.blue)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("quiz.chapterRandom.actualCount")
                }
                .padding(.vertical, 4)

                Picker("题量", selection: $count) {
                    ForEach(QuizChapterRandomEngine.countOptions, id: \.self) { value in
                        Text("\(value) 题").tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("quiz.chapterRandom.count")
            }

            if let activeSession {
                Section("进行中的本章随机") {
                    Button {
                        descriptor = QuizCustomDescriptor(
                            id: activeSession.categoryId,
                            title: activeSession.categoryTitle,
                            questionIds: activeSession.questionIds,
                            mode: .exam,
                            kind: "chapterRandom",
                            resumeExisting: true,
                            chapterLabels: context.chapterLabels,
                            requestedCount: activeSession.requestedCount,
                            chapterId: category.id,
                            knowledgeTitles: context.knowledgeTitles
                        )
                        showSession = true
                    } label: {
                        Label("继续上次（已答 \(activeSession.selections.values.filter { !$0.isEmpty }.count) / \(activeSession.questionIds.count) 题）",
                              systemImage: "play.circle.fill")
                            .appFont(16, .bold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("quiz.chapterRandom.resume")
                }
            }

            Section {
                Button {
                    let picked = QuizChapterRandomEngine.sample(
                        from: pool, requestedCount: count)
                    descriptor = QuizCustomDescriptor(
                        id: "chapterRandom-\(UUID().uuidString)",
                        title: "本章随机 · \(category.title)",
                        questionIds: picked.map(\.id),
                        mode: .exam,
                        kind: "chapterRandom",
                        forceRestart: true,
                        chapterLabels: context.chapterLabels,
                        requestedCount: count,
                        chapterId: category.id,
                        knowledgeTitles: context.knowledgeTitles
                    )
                    showSession = true
                } label: {
                    Label("开始随机刷题（实际 \(actualCount) 题）", systemImage: "shuffle")
                        .appFont(16, .bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(pool.isEmpty)
                .accessibilityIdentifier("quiz.chapterRandom.start")
            } footer: {
                Text("从本章无放回随机抽题，每次题目都不同。答题中不即时判分，可跳过、标记待复查；点提交后出得分与错题分析，错题自动进错题本。")
                    .appFont(13, .medium)
                    .lineSpacing(4)
            }

            if !records.isEmpty {
                Section("本章随机记录") {
                    ForEach(records) { record in
                        NavigationLink {
                            QuizMockReportView(record: record, context: context)
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(recordTitle(record))
                                        .appFont(16, .semibold)
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                    Text(record.submittedAt.formatted(
                                        date: .abbreviated, time: .shortened))
                                        .appFont(13, .medium)
                                        .foregroundColor(AppTheme.deepSecondaryText)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text("\(record.score) 分")
                                        .appFont(16, .bold)
                                        .foregroundColor(AppTheme.blue)
                                        .lineLimit(1)
                                    Text("正确率 \(chapterRandomPercentText(record.accuracy))")
                                        .appFont(13, .medium)
                                        .foregroundColor(AppTheme.deepSecondaryText)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .accessibilityIdentifier("quiz.chapterRandom.record.\(record.id)")
                    }
                }
            }
        }
        .pageListStyle()
        .navigationTitle("本章随机刷题")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("quiz.chapterRandom.setup")
        .navigationDestination(isPresented: $showSession) {
            if let descriptor {
                QuizSessionView(custom: descriptor)
            }
        }
    }

    private func recordTitle(_ record: QuizMockRecord) -> String {
        if let requested = record.requestedCount, requested != record.total {
            return "所选 \(requested) 题 · 实际 \(record.total) 题"
        }
        return "随机 \(record.total) 题"
    }
}

private func chapterRandomPercentText(_ value: Double?) -> String {
    guard let value else { return "—" }
    return "\(Int((value * 100).rounded()))%"
}
