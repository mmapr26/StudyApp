import SwiftUI
import UIKit
import CoreText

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
    @State private var exportPDFURL: URL?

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
        .toolbar {
            if !wrong.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        ShareLink(item: QuizWrongExport.text(
                            questions: wrong, records: store.records)) {
                            Label("导出为文本", systemImage: "doc.text")
                        }
                        if let exportPDFURL {
                            ShareLink(item: exportPDFURL) {
                                Label("导出为 PDF", systemImage: "doc.richtext")
                            }
                        }
                    } label: {
                        Label("导出", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("quiz.wrongBook.export")
                }
            }
        }
        .task(id: wrong.map(\.id).joined(separator: ",")) {
            exportPDFURL = QuizWrongPDFExporter.makePDF(
                text: QuizWrongExport.text(questions: wrong, records: store.records))
        }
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
                                .accessibilityIdentifier("quiz.favorites.row.\(question.id)")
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


// MARK: - 错题 PDF 导出（系统分享面板用，本地生成不联网）

enum QuizWrongPDFExporter {
    /// 把错题文本排成 A4 PDF 写到临时目录，返回文件 URL；失败返回 nil
    /// （文本导出仍可用，不阻塞）。
    static func makePDF(text: String) -> URL? {
        let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)
        let margin: CGFloat = 48
        let textRect = pageRect.insetBy(dx: margin, dy: margin)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        paragraph.paragraphSpacing = 4
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                .font: UIFont.systemFont(ofSize: 12),
                .foregroundColor: UIColor.black,
                .paragraphStyle: paragraph,
            ])
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wrong-questions.pdf")
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        do {
            try renderer.writePDF(to: url) { context in
                var range = CFRange(location: 0, length: 0)
                let totalLength = attributed.length
                while range.location < totalLength {
                    context.beginPage()
                    let path = CGPath(rect: textRect, transform: nil)
                    let frame = CTFramesetterCreateFrame(
                        framesetter, range, path, nil)
                    let cgContext = context.cgContext
                    cgContext.saveGState()
                    // CoreText 原点在左下，翻转到 UIKit 坐标。
                    cgContext.translateBy(x: 0, y: pageRect.height)
                    cgContext.scaleBy(x: 1, y: -1)
                    CTFrameDraw(frame, cgContext)
                    cgContext.restoreGState()
                    let visible = CTFrameGetVisibleStringRange(frame)
                    if visible.length == 0 { break }
                    range.location += visible.length
                    range.length = 0
                }
            }
            return url
        } catch {
            return nil
        }
    }
}
