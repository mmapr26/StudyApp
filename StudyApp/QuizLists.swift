import SwiftUI

// MARK: - v2.9.0 错题本 / 收藏列表
//
// 两个列表都是跨科目视图，数据全部从 QuizStore 派生，不另存副本：
// - 错题本 = wrongQuestions()：作答记录 wrongCount>0 且未 mastered 的题
//   （与章节内「错题」筛选、头部统计同一口径）。重练里按既有规则连对
//   2 次（选项重排）置 mastered 后，回到本页即自动移出。
// - 收藏 = favoriteQuestions()：用户在答题页星标收藏的题。
// 点任意一行直接进答题页（QuizSessionView 题单模式）并定位到该题，
// 不复制答题 UI。

private func quizListRowSubtitle(_ question: QuizQuestion) -> String {
    var parts: [String] = [question.subject.title]
    if let chapter = question.chapterTitle, !chapter.isEmpty {
        parts.append(chapter)
    } else {
        parts.append(question.chapterId)
    }
    if let sub = question.subchapterTitle, !sub.isEmpty {
        parts.append(sub)
    }
    parts.append(question.type.title)
    return parts.joined(separator: " · ")
}

struct QuizWrongBookView: View {
    @ObservedObject private var store = QuizStore.shared

    var body: some View {
        let wrong = store.wrongQuestions()
        Group {
            if wrong.isEmpty {
                emptyState
            } else {
                List {
                    Section {
                        NavigationLink {
                            QuizSessionView(listKind: .wrongBook, startIndex: 0)
                        } label: {
                            HStack {
                                Label("开始错题重练", systemImage: "arrow.counterclockwise.circle.fill")
                                    .appFont(16, .bold)
                                    .foregroundColor(AppTheme.blue)
                                Spacer()
                                Text("\(wrong.count) 道错题")
                                    .appFont(14, .medium)
                                    .foregroundColor(AppTheme.deepSecondaryText)
                            }
                            .padding(.vertical, 4)
                        }
                        .accessibilityIdentifier("quiz.wrongBook.start")
                    }

                    Section("错题列表") {
                        ForEach(Array(wrong.enumerated()), id: \.element.id) { index, question in
                            NavigationLink {
                                QuizSessionView(listKind: .wrongBook, startIndex: index)
                            } label: {
                                wrongRow(question)
                            }
                            .accessibilityIdentifier("quiz.wrongBook.row.\(question.id)")
                        }
                    }

                    Section {
                        Text("错题重练时选项会重排；同一道题在重练中连对 2 次即算已掌握，自动移出错题本。")
                            .appFont(13, .medium)
                            .foregroundColor(AppTheme.deepSecondaryText)
                            .lineSpacing(4)
                    }
                }
                .pageListStyle()
            }
        }
        .background(AppTheme.pageBackground.ignoresSafeArea())
        .navigationTitle("错题本")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("quiz.wrongBook")
    }

    private func wrongRow(_ question: QuizQuestion) -> some View {
        let record = store.records[question.id]
        return VStack(alignment: .leading, spacing: 5) {
            Text(question.stem)
                .appFont(16, .semibold)
                .foregroundColor(.primary)
                .lineSpacing(4)
                .lineLimit(2)
            HStack(spacing: 8) {
                Text(quizListRowSubtitle(question))
                    .appFont(13, .medium)
                    .foregroundColor(AppTheme.deepSecondaryText)
                if let wrongCount = record?.wrongCount, wrongCount > 0 {
                    Text("错了 \(wrongCount) 次")
                        .appFont(13, .bold)
                        .foregroundColor(.red)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 42, weight: .medium))
                .foregroundColor(AppTheme.blue)
            Text("暂无错题")
                .appFont(18, .bold)
                .foregroundColor(.primary)
                .accessibilityIdentifier("quiz.wrongBook.empty")
            Text("刷题时答错的题会自动收进错题本；\n在错题重练中连对 2 次就会移出。")
                .appFont(15, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(5)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct QuizFavoritesView: View {
    @ObservedObject private var store = QuizStore.shared

    var body: some View {
        let favorites = store.favoriteQuestions()
        Group {
            if favorites.isEmpty {
                emptyState
            } else {
                List {
                    Section {
                        NavigationLink {
                            QuizSessionView(listKind: .favorites, startIndex: 0)
                        } label: {
                            HStack {
                                Label("开始练收藏题", systemImage: "play.circle.fill")
                                    .appFont(16, .bold)
                                    .foregroundColor(AppTheme.blue)
                                Spacer()
                                Text("\(favorites.count) 道收藏")
                                    .appFont(14, .medium)
                                    .foregroundColor(AppTheme.deepSecondaryText)
                            }
                            .padding(.vertical, 4)
                        }
                        .accessibilityIdentifier("quiz.favorites.start")
                    }

                    Section("收藏列表") {
                        ForEach(Array(favorites.enumerated()), id: \.element.id) { index, question in
                            HStack(spacing: 10) {
                                NavigationLink {
                                    QuizSessionView(listKind: .favorites, startIndex: index)
                                } label: {
                                    favoriteRow(question)
                                }
                                // 行内星标取消收藏：独立按钮，不触发导航。
                                Button {
                                    store.toggleFavorite(question.id)
                                } label: {
                                    Image(systemName: "star.fill")
                                        .appFont(18, .semibold)
                                        .foregroundColor(.orange)
                                        .frame(width: 36, height: 36)
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("quiz.favorites.remove.\(question.id)")
                                .accessibilityLabel("取消收藏")
                            }
                        }
                    }
                }
                .pageListStyle()
            }
        }
        .background(AppTheme.pageBackground.ignoresSafeArea())
        .navigationTitle("收藏题目")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("quiz.favorites")
    }

    private func favoriteRow(_ question: QuizQuestion) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(question.stem)
                .appFont(16, .semibold)
                .foregroundColor(.primary)
                .lineSpacing(4)
                .lineLimit(2)
            Text(quizListRowSubtitle(question))
                .appFont(13, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
        }
        .padding(.vertical, 4)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "star")
                .font(.system(size: 42, weight: .medium))
                .foregroundColor(AppTheme.blue)
            Text("暂无收藏题目")
                .appFont(18, .bold)
                .foregroundColor(.primary)
                .accessibilityIdentifier("quiz.favorites.empty")
            Text("做题时点题干上方的星标，就能把经典题收藏起来，\n之后在这里集中重练。")
                .appFont(15, .medium)
                .foregroundColor(AppTheme.deepSecondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(5)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
