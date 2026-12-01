import SwiftUI

// MARK: - v2.3.0 卡片文字编辑（只改内容字段，不改标题/星级/key）

/// 一个可编辑字段：key 是覆盖键（body/detail.0/koujue/yihun/mm.0.1/answer/lines.0/explanation/mnem/warn）
struct EditableField: Identifiable {
    let key: String
    let label: String
    /// 原文（卡片模型里的值）
    let base: String
    /// 当前显示值（原文 + 覆盖）
    let current: String
    let multiline: Bool
    var id: String { key }
}

/// 教基卡片可编辑字段（导图长卡改分点文字；短卡改正文+分点；口诀/易混有才改）
/// @MainActor：CardOverridesStore 是 @MainActor 类，store.text 只能在主线程调
@MainActor
func beisongEditableFields(_ card: BeisongCard, store: CardOverridesStore) -> [EditableField] {
    var out: [EditableField] = []
    if let mm = card.mindmap {
        for (si, section) in mm.sections.enumerated() {
            for (pi, point) in section.points.enumerated() {
                let key = "mm.\(si).\(pi)"
                out.append(EditableField(
                    key: key,
                    label: "「\(section.heading)」·\(point.label.isEmpty ? "要点" : point.label)",
                    base: point.text,
                    current: store.text(cardId: card.id, field: key) ?? point.text,
                    multiline: true
                ))
            }
        }
    } else {
        out.append(EditableField(key: "body", label: "正文", base: card.body,
                                 current: store.text(cardId: card.id, field: "body") ?? card.body,
                                 multiline: true))
        for (i, line) in card.detail.enumerated() {
            let key = "detail.\(i)"
            out.append(EditableField(key: key, label: "分点 \(i + 1)", base: line,
                                     current: store.text(cardId: card.id, field: key) ?? line,
                                     multiline: true))
        }
    }
    if let k = card.koujue, !k.isEmpty {
        out.append(EditableField(key: "koujue", label: "口诀", base: k,
                                 current: store.text(cardId: card.id, field: "koujue") ?? k,
                                 multiline: false))
    }
    if let y = card.yihun, !y.isEmpty {
        out.append(EditableField(key: "yihun", label: "易混", base: y,
                                 current: store.text(cardId: card.id, field: "yihun") ?? y,
                                 multiline: false))
    }
    return out
}

/// 体育卡片可编辑字段（判断题只改解析与提示，不改题干与对错；导图长卡改分点）
/// @MainActor：同上，store.text 只能在主线程调
@MainActor
func tiyuEditableFields(_ card: TiyuCard, store: CardOverridesStore) -> [EditableField] {
    var out: [EditableField] = []
    if card.kind == "pd" {
        if let e = card.explanation, !e.isEmpty {
            out.append(EditableField(key: "explanation", label: "解析", base: e,
                                     current: store.text(cardId: card.id, field: "explanation") ?? e,
                                     multiline: true))
        }
    } else if card.kind == "tk_jdg" {
        // 判断题：题干与对错是题目本身，不改；只改提示（下面统一加）
    } else if let mm = card.mindmap {
        for (si, section) in mm.sections.enumerated() {
            for (pi, point) in section.points.enumerated() {
                let key = "mm.\(si).\(pi)"
                out.append(EditableField(
                    key: key,
                    label: "「\(section.heading)」·\(point.label.isEmpty ? "要点" : point.label)",
                    base: point.text,
                    current: store.text(cardId: card.id, field: key) ?? point.text,
                    multiline: true
                ))
            }
        }
    } else if let lines = card.lines, !lines.isEmpty {
        for (i, line) in lines.enumerated() {
            let key = "lines.\(i)"
            out.append(EditableField(key: key, label: "第 \(i + 1) 条", base: line.text,
                                     current: store.text(cardId: card.id, field: key) ?? line.text,
                                     multiline: true))
        }
    } else if !card.answer.isEmpty {
        out.append(EditableField(key: "answer", label: "答案", base: card.answer,
                                 current: store.text(cardId: card.id, field: "answer") ?? card.answer,
                                 multiline: true))
    }
    if card.kind != "pd", let e = card.explanation, !e.isEmpty {
        out.append(EditableField(key: "explanation", label: "解析", base: e,
                                 current: store.text(cardId: card.id, field: "explanation") ?? e,
                                 multiline: true))
    }
    if let m = card.mnem, !m.isEmpty {
        out.append(EditableField(key: "mnem", label: "口诀", base: m,
                                 current: store.text(cardId: card.id, field: "mnem") ?? m,
                                 multiline: false))
    }
    if let w = card.warn, !w.isEmpty {
        out.append(EditableField(key: "warn", label: "提示", base: w,
                                 current: store.text(cardId: card.id, field: "warn") ?? w,
                                 multiline: false))
    }
    return out
}

/// 文字编辑表单（草稿存在调用方的 draft 字典里，点“完成”才落盘，点“取消”丢弃）
struct CardTextEditForm: View {
    let fields: [EditableField]
    @Binding var draft: [String: String]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(fields) { field in
                VStack(alignment: .leading, spacing: 6) {
                    Text(field.label)
                        .appFont(14, .bold)
                    if field.multiline {
                        TextEditor(text: binding(for: field))
                            .appFont(15, .medium)
                            .frame(minHeight: 110)
                            .padding(8)
                            .background(AppTheme.cardBackground)
                            .cornerRadius(10)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(AppTheme.divider, lineWidth: 1)
                            )
                    } else {
                        TextField("", text: binding(for: field))
                            .appFont(15, .medium)
                            .padding(10)
                            .background(AppTheme.cardBackground)
                            .cornerRadius(10)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(AppTheme.divider, lineWidth: 1)
                            )
                    }
                }
            }
            Text("只改文字内容，不改标题、星级与结构；某字段留空会恢复原文。改完点右上角“完成”保存，点“取消”丢弃。")
                .appFont(12, .medium)
                .foregroundColor(AppTheme.secondaryText)
        }
        .padding(16)
    }

    private func binding(for field: EditableField) -> Binding<String> {
        Binding(
            get: { draft[field.key] ?? field.current },
            set: { draft[field.key] = $0 }
        )
    }
}

/// “已编辑”弹窗：原文 vs 改后 + 一键恢复原文
struct EditedOriginalSheet: View {
    /// （字段名，原文，改后）
    let rows: [(label: String, base: String, edited: String)]
    let onRestore: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(rows.indices, id: \.self) { i in
                    let row = rows[i]
                    VStack(alignment: .leading, spacing: 6) {
                        Text(row.label)
                            .appFont(14, .bold)
                        Text("原文")
                            .appFont(12, .semibold)
                            .foregroundColor(AppTheme.secondaryText)
                        Text(row.base)
                            .appFont(14, .medium)
                        Text("改后")
                            .appFont(12, .semibold)
                            .foregroundColor(AppTheme.blue)
                        Text(row.edited)
                            .appFont(14, .medium)
                    }
                    .padding(.vertical, 4)
                }
                Button("恢复原文") {
                    onRestore()
                    dismiss()
                }
                .foregroundColor(.red)
            }
            .navigationTitle("已编辑内容")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
