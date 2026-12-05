import SwiftUI

// MARK: - 目录编辑（v2.7.0）
//
// 教基：章节（改名/添加/删除）+ 章节内导图树的板块/小节（改名/添加/删除，
//   删目录不删卡，卡上移一层）。
// 体育：学科（改名/添加/删除）+ 子章节（改名/添加/删除，删子章节连卡一起删）。
// 全部写操作走 CloudSyncStore（需登录、写 Firestore，与网页编辑器同库）；
// 编辑器可直接打开浏览，点保存时未登录先弹登录。

/// 写操作执行器：登录门禁 + 错误提示 + 忙碌态。
@MainActor
final class DirectoryEditRunner: ObservableObject {
    @Published var showLogin = false
    @Published var errorMessage: String?
    @Published var isBusy = false

    func run(_ op: @escaping () async throws -> Void) {
        guard CloudSyncStore.shared.auth.isSignedIn else {
            showLogin = true
            return
        }
        isBusy = true
        Task {
            do { try await op() }
            catch {
                errorMessage = (error as? FirestoreError)?.userMessage
                    ?? "操作失败，请检查网络后重试"
            }
            isBusy = false
        }
    }
}

/// 命名输入弹窗状态（改名/新增共用一个 sheet + TextField）。
@MainActor
final class NamePromptState: ObservableObject {
    @Published var isPresented = false
    @Published var text = ""
    var title = ""
    var action: ((String) async throws -> Void)?

    func open(title: String, initial: String = "",
              action: @escaping (String) async throws -> Void) {
        self.title = title
        self.text = initial
        self.action = action
        isPresented = true
    }
}

private enum DirectoryEditorSheet: Identifiable {
    case login
    case prompt
    var id: String {
        switch self {
        case .login: return "login"
        case .prompt: return "prompt"
        }
    }
}

extension View {
    /// 目录编辑共用挂件：登录/命名共用一个 sheet + 错误 alert。
    /// 命名输入不用 alert TextField：同一视图叠多个 alert 时，iPad 上会出现
    /// 弹窗已出但输入框不进无障碍树、甚至不显示的竞态（云端自测连挂两轮）。
    func directoryEditorChrome(runner: DirectoryEditRunner, prompt: NamePromptState) -> some View {
        self
            .sheet(item: Binding<DirectoryEditorSheet?>(
                get: {
                    if prompt.isPresented { return .prompt }
                    if runner.showLogin { return .login }
                    return nil
                },
                set: { newValue in
                    if newValue == nil {
                        prompt.isPresented = false
                        runner.showLogin = false
                    }
                }
            )) { sheet in
                switch sheet {
                case .login:
                    LoginView(auth: CloudSyncStore.shared.auth)
                case .prompt:
                    // 不用 NavigationStack 工具栏：嵌套 sheet 里 iPad 上工具栏按钮
                    // 不进无障碍树（云端自测实测），标题与按钮直接放正文里。
                    VStack(alignment: .leading, spacing: 16) {
                        Text(prompt.title)
                            .appFont(17, .semibold)
                        TextField("名称", text: Binding(
                            get: { prompt.text },
                            set: { prompt.text = $0 }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        HStack {
                            Button("取消") { prompt.isPresented = false }
                                .accessibilityIdentifier("directoryPrompt.cancel")
                            Spacer()
                            Button("保存") {
                                let name = prompt.text.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty, let action = prompt.action else { return }
                                prompt.isPresented = false
                                runner.run { try await action(name) }
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("directoryPrompt.save")
                        }
                        Spacer()
                    }
                    .padding(20)
                    .presentationDetents([.medium])
                }
            }
            .alert("操作失败", isPresented: Binding(
                get: { runner.errorMessage != nil },
                set: { if !$0 { runner.errorMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(runner.errorMessage ?? "")
            }
    }
}

// MARK: - 教基：章节目录编辑

struct BeisongDirectoryEditorView: View {
    @EnvironmentObject var contentStore: ContentStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var runner = DirectoryEditRunner()
    @StateObject private var prompt = NamePromptState()
    @State private var deleteTarget: BeisongChapter?
    @State private var navPath: [String] = []

    private var sync: CloudSyncStore { contentStore.cloudSync }
    private var parts: [BeisongPart] { contentStore.content?.beisong.parts ?? [] }
    private var chapters: [BeisongChapter] { contentStore.content?.beisong.chapters ?? [] }

    var body: some View {
        NavigationStack(path: $navPath) {
            List {
                ForEach(parts) { part in
                    Section {
                        ForEach(chapters.filter { $0.part == part.id }) { chapter in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(chapter.title).appFont(15, .medium)
                                    Text("\(chapter.cards.count) 张卡")
                                        .appFont(12)
                                        .foregroundColor(AppTheme.secondaryText)
                                }
                                Spacer()
                                Button("目录") { navPath.append(chapter.id) }
                                    .appFont(13, .semibold)
                                    .accessibilityLabel("编辑板块目录")
                                Button("改名") {
                                    prompt.open(title: "章节改名", initial: chapter.title) { name in
                                        try await sync.renameBeisongChapter(chapterId: chapter.id, newTitle: name)
                                    }
                                }
                                .appFont(13, .semibold)
                                Button {
                                    deleteTarget = chapter
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .accessibilityLabel("删除章节")
                            }
                        }
                    } header: {
                        HStack {
                            Text(part.name)
                            Spacer()
                            Button {
                                prompt.open(title: "在「\(part.name)」添加章节") { name in
                                    _ = try await sync.addBeisongChapter(part: part.id, title: name)
                                }
                            } label: {
                                Image(systemName: "plus")
                            }
                            .accessibilityLabel("添加章节")
                        }
                    }
                }
            }
            .navigationTitle("编辑目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .navigationDestination(for: String.self) { chapterId in
                ChapterTreeEditorView(chapterId: chapterId)
            }
        }
        .directoryEditorChrome(runner: runner, prompt: prompt)
        .alert("删除章节", isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        )) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                if let chapter = deleteTarget {
                    runner.run {
                        try await sync.deleteBeisongChapter(chapterId: chapter.id)
                    }
                }
            }
        } message: {
            if let chapter = deleteTarget {
                Text("删除「\(chapter.title)」？里面的 \(chapter.cards.count) 张卡会一并删除，删了恢复不了。")
            }
        }
    }
}

// MARK: - 教基：章节内导图树目录编辑（板块/小节）

struct ChapterTreeEditorView: View {
    @EnvironmentObject var contentStore: ContentStore
    @StateObject private var runner = DirectoryEditRunner()
    @StateObject private var prompt = NamePromptState()
    @State private var deleteTarget: (path: [Int], title: String, itemCount: Int)?
    let chapterId: String

    private var sync: CloudSyncStore { contentStore.cloudSync }

    private struct Row: Identifiable {
        let path: [Int]
        let node: MindmapNode
        let depth: Int
        var id: String { path.map(String.init).joined(separator: ".") }
        var isItem: Bool { node.kind == "item" }
    }

    private func flatten(_ root: MindmapNode) -> [Row] {
        var rows: [Row] = []
        func walk(_ node: MindmapNode, _ path: [Int], _ depth: Int) {
            for (i, child) in (node.children ?? []).enumerated() {
                let p = path + [i]
                rows.append(Row(path: p, node: child, depth: depth))
                if child.kind != "item" { walk(child, p, depth + 1) }
            }
        }
        walk(root, [], 0)
        return rows
    }

    var body: some View {
        Group {
            if let tree = sync.effectiveBeisongTree(chapterId: chapterId) {
                List {
                    ForEach(flatten(tree)) { row in
                        HStack(spacing: 8) {
                            if row.isItem {
                                Text(row.node.title)
                                    .appFont(13)
                                    .foregroundColor(AppTheme.secondaryText)
                                    .lineLimit(1)
                            } else {
                                Text(row.node.title)
                                    .appFont(15, .medium)
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    prompt.open(title: "添加子目录", initial: "") { name in
                                        try await sync.addBeisongTreeGroup(
                                            chapterId: chapterId, parentPath: row.path, title: name)
                                    }
                                } label: {
                                    Image(systemName: "plus")
                                }
                                .accessibilityLabel("添加子目录")
                                Button("改名") {
                                    prompt.open(title: "目录改名", initial: row.node.title) { name in
                                        try await sync.renameBeisongTreeGroup(
                                            chapterId: chapterId, path: row.path, newTitle: name)
                                    }
                                }
                                .appFont(13, .semibold)
                                Button {
                                    deleteTarget = (
                                        path: row.path, title: row.node.title,
                                        itemCount: BeisongTree.collectItems(in: row.node).count
                                    )
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .accessibilityLabel("删除目录")
                            }
                        }
                        .padding(.leading, CGFloat(row.depth) * 18)
                    }
                }
            } else {
                Text("这一章还没有导图树")
                    .foregroundColor(AppTheme.secondaryText)
            }
        }
        .navigationTitle("板块目录")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("添加板块") {
                    prompt.open(title: "添加板块") { name in
                        try await sync.addBeisongTreeGroup(
                            chapterId: chapterId, parentPath: [], title: name)
                    }
                }
            }
        }
        .directoryEditorChrome(runner: runner, prompt: prompt)
        .alert("删除目录", isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        )) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                if let target = deleteTarget {
                    runner.run {
                        try await sync.deleteBeisongTreeGroup(chapterId: chapterId, path: target.path)
                    }
                }
            }
        } message: {
            if let target = deleteTarget {
                if target.itemCount > 0 {
                    Text("删除「\(target.title)」？里面的 \(target.itemCount) 张卡会移到上一层目录，不会被删除。")
                } else {
                    Text("删除「\(target.title)」？这个目录是空的。")
                }
            }
        }
    }
}

// MARK: - 体育：学科目录编辑

struct TiyuDirectoryEditorView: View {
    @EnvironmentObject var contentStore: ContentStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var runner = DirectoryEditRunner()
    @StateObject private var prompt = NamePromptState()
    @State private var deleteTarget: (docId: String, name: String, cardCount: Int)?
    @State private var navPath: [String] = []

    private var sync: CloudSyncStore { contentStore.cloudSync }

    private func cardCount(of name: String) -> Int {
        contentStore.content?.tiyu.subjects.first { $0.name == name }?.cardCount ?? 0
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            List {
                ForEach(sync.effectiveTiyuSubjects(), id: \.docId) { subject in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(subject.name).appFont(15, .medium)
                            Text("\(cardCount(of: subject.name)) 张卡")
                                .appFont(12)
                                .foregroundColor(AppTheme.secondaryText)
                        }
                        Spacer()
                        Button("目录") { navPath.append(subject.docId) }
                            .appFont(13, .semibold)
                            .accessibilityLabel("编辑子章节")
                        Button("改名") {
                            prompt.open(title: "学科改名", initial: subject.name) { name in
                                try await sync.renameTiyuSubject(docId: subject.docId, newName: name)
                            }
                        }
                        .appFont(13, .semibold)
                        Button {
                            deleteTarget = (subject.docId, subject.name, cardCount(of: subject.name))
                        } label: {
                            Image(systemName: "trash")
                        }
                        .accessibilityLabel("删除学科")
                    }
                }
            }
            .navigationTitle("编辑目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        prompt.open(title: "添加学科") { name in
                            _ = try await sync.addTiyuSubject(name: name)
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("添加学科")
                }
            }
            .navigationDestination(for: String.self) { docId in
                TiyuSubchapterEditorView(docId: docId)
            }
        }
        .directoryEditorChrome(runner: runner, prompt: prompt)
        .alert("删除学科", isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        )) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                if let target = deleteTarget {
                    runner.run { try await sync.deleteTiyuSubject(docId: target.docId) }
                }
            }
        } message: {
            if let target = deleteTarget {
                Text("删除「\(target.name)」？整科 \(target.cardCount) 张卡会一并删除，删了恢复不了。")
            }
        }
    }
}

// MARK: - 体育：子章节目录编辑

struct TiyuSubchapterEditorView: View {
    @EnvironmentObject var contentStore: ContentStore
    @StateObject private var runner = DirectoryEditRunner()
    @StateObject private var prompt = NamePromptState()
    @State private var deleteTarget: (name: String, cardCount: Int)?
    let docId: String

    private var sync: CloudSyncStore { contentStore.cloudSync }

    private var subjectName: String {
        sync.effectiveTiyuSubjects().first { $0.docId == docId }?.name ?? ""
    }

    private var subchapters: [(name: String, cardCount: Int)] {
        if let structure = sync.overlay.tiyuStructure,
           let subject = structure.first(where: { $0.docId == docId }) {
            return subject.subchapters.map { (name: $0.name, cardCount: $0.cardIds.count) }
        }
        let subject = contentStore.content?.tiyu.subjects.first { $0.name == subjectName }
        return subject?.subchapters.map { (name: $0.name, cardCount: $0.cardIds.count) } ?? []
    }

    var body: some View {
        List {
            ForEach(subchapters, id: \.name) { sub in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sub.name).appFont(15, .medium)
                        Text("\(sub.cardCount) 张卡")
                            .appFont(12)
                            .foregroundColor(AppTheme.secondaryText)
                    }
                    Spacer()
                    Button("改名") {
                        prompt.open(title: "子章节改名", initial: sub.name) { name in
                            try await sync.renameTiyuSubchapter(docId: docId, oldName: sub.name, newName: name)
                        }
                    }
                    .appFont(13, .semibold)
                    Button {
                        deleteTarget = (sub.name, sub.cardCount)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("删除子章节")
                }
            }
        }
        .navigationTitle(subjectName.isEmpty ? "子章节" : subjectName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("添加子章节") {
                    prompt.open(title: "添加子章节") { name in
                        try await sync.addTiyuSubchapter(docId: docId, name: name)
                    }
                }
            }
        }
        .directoryEditorChrome(runner: runner, prompt: prompt)
        .alert("删除子章节", isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        )) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                if let target = deleteTarget {
                    runner.run {
                        try await sync.deleteTiyuSubchapter(docId: docId, name: target.name)
                    }
                }
            }
        } message: {
            if let target = deleteTarget {
                Text("删除「\(target.name)」？里面的 \(target.cardCount) 张卡会一并删除，删了恢复不了。")
            }
        }
    }
}
