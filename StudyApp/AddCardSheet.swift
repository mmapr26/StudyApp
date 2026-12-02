import SwiftUI

// MARK: - 添加卡片（写 Firestore，需登录）
//
// 教基：标题 + 正文 + 星级 + 考试类型 + 要点（每行一条）+ 口诀（可选）+ 归属小节。
//   新卡追加到该章 items 末尾（已有卡 id 不动），树里对应小节末尾加节点，
//   保存后立即出现在该节列表里，详情/编辑/标注/打勾/自测与老卡一致。
// 体育：标题 + 答案 + 星级 + 类型（主观题 zg）。id 从 meta.nextIds 取号。
// 未登录时先弹登录（登一次即可）。

// MARK: 教基

struct AddBeisongCardSheet: View {
    @EnvironmentObject var contentStore: ContentStore
    /// 直接观察 auth（登录后表单要立即刷新：保存按钮启用、登录提示消失；
    /// 只读 contentStore.cloudSync.auth 不会触发视图更新）。
    @ObservedObject private var auth = FirebaseAuthStore.shared
    @Environment(\.dismiss) private var dismiss

    let chapter: BeisongChapter

    @State private var title = ""
    @State private var bodyText = ""
    @State private var level = 2
    @State private var exam = ""
    @State private var detailText = ""
    @State private var koujue = ""
    @State private var sectionTitle: String
    /// 登录表单直接嵌在本页展开（从 sheet 里再弹模态打不开，见测试 ⑩）。
    @State private var loginExpanded = false
    @State private var loginEmail = "mmmapr26@gmail.com"
    @State private var loginPassword = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(chapter: BeisongChapter) {
        self.chapter = chapter
        _sectionTitle = State(initialValue: chapter.sections.last?.title ?? "全部")
    }

    /// 与章节页一致：无树时退回整章一节「全部」（appendItem 会在树末新建该节）。
    private var sections: [BeisongSection] {
        chapter.sections.isEmpty ? [BeisongSection(title: "全部", cards: chapter.cards)] : chapter.sections
    }
    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && auth.isSignedIn && !isSaving
    }

    var body: some View {
        NavigationStack {
            Form {
                if !auth.isSignedIn {
                    Section {
                        Text("添加卡片要先登录，登录后新卡才会同步到网页和另一台设备。")
                            .appFont(14, .medium)
                            .foregroundColor(AppTheme.secondaryText)
                        if !loginExpanded {
                            Button("登录（mmmapr26@gmail.com）") { loginExpanded = true }
                                .appFont(15, .semibold)
                                .foregroundColor(AppTheme.blue)
                        } else {
                            TextField("邮箱", text: $loginEmail)
                                .appFont(16)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            SecureField("密码", text: $loginPassword)
                                .appFont(16)
                            if let loginError = auth.errorMessage {
                                Text(loginError)
                                    .appFont(14, .medium)
                                    .foregroundColor(.red)
                            }
                            Button("登录") {
                                Task { await auth.signIn(email: loginEmail, password: loginPassword) }
                            }
                            .appFont(15, .semibold)
                            .foregroundColor(AppTheme.blue)
                            .disabled(auth.isBusy || loginEmail.isEmpty || loginPassword.isEmpty)
                        }
                    }
                }
                Section("卡片内容") {
                    TextField("标题（必填）", text: $title)
                        .appFont(16)
                    TextField("考试类型，如：单选、简答", text: $exam)
                        .appFont(15)
                    Picker("星级", selection: $level) {
                        Text("★").tag(1)
                        Text("★★").tag(2)
                        Text("★★★").tag(3)
                    }
                    .pickerStyle(.segmented)
                }
                Section("正文（必填）") {
                    TextEditor(text: $bodyText)
                        .appFont(15)
                        .frame(minHeight: 120)
                }
                Section("要点（每行一条，可空）") {
                    TextEditor(text: $detailText)
                        .appFont(15)
                        .frame(minHeight: 80)
                }
                Section("归属") {
                    Picker("小节", selection: $sectionTitle) {
                        ForEach(sections) { section in
                            Text(section.title).tag(section.title)
                        }
                    }
                    TextField("口诀（可选）", text: $koujue)
                        .appFont(15)
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .appFont(14, .medium)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("添加卡片 · \(chapter.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(!canSave)
                }
            }

        }
    }

    private func save() {
        let detail = detailText.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        isSaving = true
        errorMessage = nil
        Task {
            do {
                _ = try await contentStore.cloudSync.addBeisongCard(
                    chapterId: chapter.id, sectionTitle: sectionTitle,
                    title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                    body: bodyText.trimmingCharacters(in: .whitespacesAndNewlines),
                    level: level, exam: exam.trimmingCharacters(in: .whitespacesAndNewlines),
                    detail: detail,
                    koujue: koujue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? nil : koujue.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                await MainActor.run { dismiss() }
            } catch let error as AuthError {
                await MainActor.run {
                    errorMessage = error.userMessage
                    isSaving = false
                }
            } catch let error as FirestoreError {
                await MainActor.run {
                    errorMessage = error.userMessage
                    isSaving = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = "保存失败，请检查网络后重试"
                    isSaving = false
                }
            }
        }
    }
}

// MARK: 体育

struct AddTiyuCardSheet: View {
    @EnvironmentObject var contentStore: ContentStore
    /// 直接观察 auth（同教基表单：登录后保存按钮要立即启用）。
    @ObservedObject private var auth = FirebaseAuthStore.shared
    @Environment(\.dismiss) private var dismiss

    let subject: String
    let subchapter: String

    @State private var title = ""
    @State private var answer = ""
    @State private var stars = 0
    @State private var type = "问答"
    /// 登录表单直接嵌在本页展开（从 sheet 里再弹模态打不开，见测试 ⑩）。
    @State private var loginExpanded = false
    @State private var loginEmail = "mmmapr26@gmail.com"
    @State private var loginPassword = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && auth.isSignedIn && !isSaving
    }

    var body: some View {
        NavigationStack {
            Form {
                if !auth.isSignedIn {
                    Section {
                        Text("添加卡片要先登录，登录后新卡才会同步到网页和另一台设备。")
                            .appFont(14, .medium)
                            .foregroundColor(AppTheme.secondaryText)
                        if !loginExpanded {
                            Button("登录（mmmapr26@gmail.com）") { loginExpanded = true }
                                .appFont(15, .semibold)
                                .foregroundColor(AppTheme.blue)
                        } else {
                            TextField("邮箱", text: $loginEmail)
                                .appFont(16)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            SecureField("密码", text: $loginPassword)
                                .appFont(16)
                            if let loginError = auth.errorMessage {
                                Text(loginError)
                                    .appFont(14, .medium)
                                    .foregroundColor(.red)
                            }
                            Button("登录") {
                                Task { await auth.signIn(email: loginEmail, password: loginPassword) }
                            }
                            .appFont(15, .semibold)
                            .foregroundColor(AppTheme.blue)
                            .disabled(auth.isBusy || loginEmail.isEmpty || loginPassword.isEmpty)
                        }
                    }
                }
                Section("卡片内容") {
                    TextField("标题（必填）", text: $title)
                        .appFont(16)
                    Picker("类型", selection: $type) {
                        Text("问答").tag("问答")
                        Text("简答").tag("简答")
                        Text("论述").tag("论述")
                    }
                    .pickerStyle(.segmented)
                    Stepper("星级：\(stars)", value: $stars, in: 0...5)
                        .appFont(15)
                }
                Section("答案（必填）") {
                    TextEditor(text: $answer)
                        .appFont(15)
                        .frame(minHeight: 140)
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .appFont(14, .medium)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("添加卡片 · \(subchapter)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(!canSave)
                }
            }

        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                _ = try await contentStore.cloudSync.addTiyuCard(
                    subject: subject, subchapter: subchapter,
                    title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                    answer: answer.trimmingCharacters(in: .whitespacesAndNewlines),
                    stars: stars, type: type
                )
                await MainActor.run { dismiss() }
            } catch let error as AuthError {
                await MainActor.run {
                    errorMessage = error.userMessage
                    isSaving = false
                }
            } catch let error as FirestoreError {
                await MainActor.run {
                    errorMessage = error.userMessage
                    isSaving = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = "保存失败，请检查网络后重试"
                    isSaving = false
                }
            }
        }
    }
}
