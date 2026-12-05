import SwiftUI
import UniformTypeIdentifiers

// MARK: - 卡片拖拽（长按拖动换位）
//
// 用系统 .onDrag / .onDrop（长按发起是系统默认手势，拖动时浮起预览、
// 拖到边缘自动滚屏都由系统处理）。拖动中只高亮落点，不动列表；
// 松手（performDrop）时按落点算 from/to，乐观更新本地 overlay（列表立即刷新），
// 再后台写 Firestore；写失败则回滚 overlay 并报错。
// 只做同一节内换顺序（跨节拖改归属是另一个改动，v1 不做）。
//
// 注意：拖拽态（被拖卡 id、落点高亮、需登录、报错）放在一个 @StateObject 里，
// 因为 DropDelegate 是引用类型、存活比创建它的视图快照久，
// 直接用 @State 闭包会在 delegate 里读到旧快照。

final class CardDragState: ObservableObject {
    @Published var draggedCardId: String?
    @Published var dropTargetCardId: String?
    /// 拖动/添加时未登录：视图据此弹登录页。
    @Published var needsLogin = false
    /// 写云端失败时的报错文案（视图弹 alert）。
    @Published var errorMessage: String?
}

/// 落点高亮 + 松手提交的 DropDelegate。
final class CardDropDelegate: DropDelegate {
    /// 落点卡片的 id（本行）。
    let targetId: String
    private let dragState: CardDragState
    /// 松手提交：(被拖 id, 落点 id)。
    private let commit: (String, String) -> Void

    init(targetId: String, dragState: CardDragState, commit: @escaping (String, String) -> Void) {
        self.targetId = targetId
        self.dragState = dragState
        self.commit = commit
    }

    func dropEntered(info: DropInfo) {
        guard let dragged = dragState.draggedCardId, dragged != targetId else { return }
        dragState.dropTargetCardId = targetId
    }

    func dropExited(info: DropInfo) {
        dragState.dropTargetCardId = nil
    }

    func performDrop(info: DropInfo) -> Bool {
        dragState.dropTargetCardId = nil
        guard let dragged = dragState.draggedCardId, dragged != targetId else { return false }
        dragState.draggedCardId = nil
        commit(dragged, targetId)
        return true
    }

    func validateDrop(info: DropInfo) -> Bool { true }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
}

// MARK: - 拖拽辅助

enum CardDrag {
    /// 被拖卡片的 NSItemProvider（.onDrag 必须提供；id 同时经 CardDragState 传给 delegate，
    /// performDrop 不用等异步 loadObject）。
    static func itemProvider(cardId: String) -> NSItemProvider {
        NSItemProvider(object: cardId as NSString)
    }

    /// 拖动手势开始时的震动（长按进拖拽态的反馈）。
    static func haptic() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}

/// 专用拖拽把手：.onDrag 只挂把手，不挂整行。整行 .onDrag +
/// 容器无障碍合并会吞掉行内高频徽标 / 勾选按钮的 identifier
/// （v2.8.3 CI 三轮实测：卡行本身找得到、徽标找不到），
/// 把手独立后行内按钮各自暴露，长按把手拖动排序。
struct CardDragHandle: View {
    let cardId: String
    @ObservedObject var dragState: CardDragState

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .appFont(14, .semibold)
            .foregroundColor(AppTheme.secondaryText)
            .frame(width: 28, height: 36)
            .contentShape(Rectangle())
            .accessibilityLabel("拖动排序")
            .onDrag {
                dragState.draggedCardId = cardId
                CardDrag.haptic()
                return CardDrag.itemProvider(cardId: cardId)
            }
    }
}

// MARK: - 松手提交（教基）
//
// 从 chapter.sections 里找两张卡所在的节（必须同一节），
// 按节内扁平序号算 from/to，调 cloudSync.moveBeisongCard（内部乐观更新 + 写 Firestore）。
// 未登录时置 dragState.needsLogin（视图弹登录）；写失败置 errorMessage。

@MainActor
func commitBeisongMove(
    draggedId: String, targetId: String,
    chapter: BeisongChapter, cloudSync: CloudSyncStore, dragState: CardDragState
) {
    let sections = chapter.sections.isEmpty
        ? [BeisongSection(title: "全部", cards: chapter.cards)]
        : chapter.sections
    guard let section = sections.first(where: { s in
        s.cards.contains(where: { $0.id == draggedId }) && s.cards.contains(where: { $0.id == targetId })
    }) else { return }
    guard let from = section.cards.firstIndex(where: { $0.id == draggedId }),
          let to = section.cards.firstIndex(where: { $0.id == targetId }),
          from != to,
          let draggedCard = section.cards.first(where: { $0.id == draggedId }) else { return }
    guard cloudSync.auth.isSignedIn else {
        dragState.needsLogin = true
        return
    }
    Task {
        do {
            try await cloudSync.moveBeisongCard(
                chapterId: chapter.id, sectionTitle: section.title,
                cardKey: draggedCard.webKey, from: from, to: to)
        } catch {
            await MainActor.run {
                dragState.errorMessage = (error as? AuthError)?.userMessage
                    ?? (error as? FirestoreError)?.userMessage
                    ?? "拖动失败，请检查网络后重试"
            }
        }
    }
}

// MARK: - 松手提交（体育）
//
// 同一小节内按 ids 数组序号算 from/to，调 cloudSync.moveTiyuCard。

/// 体育展示按题型分组（k18 / 客观题 / 判断 / 问答）；拖动只在同组内换顺序。
private func tiyuKindGroup(_ kind: String) -> String {
    switch kind {
    case "k18": return "k18"
    case "tk_obj": return "obj"
    case "pd", "tk_jdg": return "jdg"
    case "zg", "tk_qa": return "qa"
    default: return kind
    }
}

@MainActor
func commitTiyuMove(
    draggedId: String, targetId: String,
    subject: String, subchapter: String, cards: [TiyuCard],
    cloudSync: CloudSyncStore, dragState: CardDragState
) {
    guard let from = cards.firstIndex(where: { $0.id == draggedId }),
          let to = cards.firstIndex(where: { $0.id == targetId }),
          from != to,
          let draggedKind = cards.first(where: { $0.id == draggedId })?.kind,
          let targetKind = cards.first(where: { $0.id == targetId })?.kind,
          tiyuKindGroup(draggedKind) == tiyuKindGroup(targetKind) else { return }
    guard cloudSync.auth.isSignedIn else {
        dragState.needsLogin = true
        return
    }
    Task {
        do {
            try await cloudSync.moveTiyuCard(
                subject: subject, subchapter: subchapter, cardId: draggedId, from: from, to: to)
        } catch {
            await MainActor.run {
                dragState.errorMessage = (error as? AuthError)?.userMessage
                    ?? (error as? FirestoreError)?.userMessage
                    ?? "拖动失败，请检查网络后重试"
            }
        }
    }
}
