import Foundation
import PencilKit
import UIKit

// MARK: - v2.3.0 卡片文字覆盖 + Pencil 墨迹（本机覆盖层）
//
// 只存本机，不写 Firestore、不登录、无新增依赖；覆盖安装保留 Documents，改动跟着走；删 App 会丢。
// 文字覆盖：Documents/overrides.json（cardId → 字段名 → 新文本）；墨迹：Documents/annotations/<cardId>.drawing。
// 挂接键是稳定的 cardId（bs-…/zg-…/TK-…），内容 revision 升级后 id 不变的卡，覆盖与墨迹都保留。
@MainActor
final class CardOverridesStore: ObservableObject {
    @Published private(set) var textOverrides: [String: [String: String]] = [:]
    @Published private(set) var inkWidths: [String: CGFloat] = [:]
    @Published private(set) var annotatedIds: Set<String> = []

    private let fileManager = FileManager.default
    private var inkCache: [String: PKDrawing] = [:]
    private var overlayCache: [String: OverlayDocument] = [:]

    private var documentsURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var overridesURL: URL { documentsURL.appendingPathComponent("overrides.json") }
    private var annotationsURL: URL { documentsURL.appendingPathComponent("annotations") }

    private struct OverridesFile: Codable {
        var text: [String: [String: String]] = [:]
        var inkWidths: [String: CGFloat] = [:]
    }

    init() {
        load()
        scanAnnotations()
    }

    // MARK: 文字覆盖

    /// 某字段的覆盖文本（没有返回 nil）
    func text(cardId: String, field: String) -> String? {
        textOverrides[cardId]?[field]
    }

    /// 写覆盖：nil 或空白串 = 删掉该字段的覆盖（恢复原文；正文留空也按恢复原文处理）
    func setText(_ text: String?, cardId: String, field: String) {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            textOverrides[cardId]?.removeValue(forKey: field)
            if textOverrides[cardId]?.isEmpty == true { textOverrides.removeValue(forKey: cardId) }
        } else {
            if textOverrides[cardId] == nil { textOverrides[cardId] = [:] }
            textOverrides[cardId]?[field] = text ?? ""
        }
        save()
    }

    func hasTextOverride(_ cardId: String) -> Bool {
        !(textOverrides[cardId]?.isEmpty ?? true)
    }

    var editedCardIds: [String] { Array(textOverrides.keys) }

    func clearTextOverrides(cardId: String) {
        textOverrides.removeValue(forKey: cardId)
        save()
    }

    // MARK: 覆盖值（渲染用：有覆盖显示覆盖，没有显示原文）

    func effectiveBody(_ card: BeisongCard) -> String {
        text(cardId: card.id, field: "body") ?? card.body
    }

    func effectiveDetail(_ card: BeisongCard) -> [String] {
        card.detail.enumerated().map { i, line in
            text(cardId: card.id, field: "detail.\(i)") ?? line
        }
    }

    func effectiveKoujue(_ card: BeisongCard) -> String? {
        text(cardId: card.id, field: "koujue") ?? card.koujue
    }

    func effectiveYihun(_ card: BeisongCard) -> String? {
        text(cardId: card.id, field: "yihun") ?? card.yihun
    }

    /// 导图式长卡：分点文字按 mm.<节>.<点> 覆盖，不动树结构
    func effectiveMindmap(_ block: MindmapBlock, cardId: String) -> MindmapBlock {
        MindmapBlock(
            branches: block.branches,
            sections: block.sections.enumerated().map { si, section in
                MindmapSection(
                    heading: section.heading,
                    note: section.note,
                    points: section.points.enumerated().map { pi, point in
                        MindmapPoint(
                            label: point.label,
                            text: text(cardId: cardId, field: "mm.\(si).\(pi)") ?? point.text,
                            examples: point.examples
                        )
                    }
                )
            }
        )
    }

    func effectiveAnswer(_ card: TiyuCard) -> String {
        text(cardId: card.id, field: "answer") ?? card.answer
    }

    func effectiveExplanation(_ card: TiyuCard) -> String? {
        text(cardId: card.id, field: "explanation") ?? card.explanation
    }

    func effectiveMnem(_ card: TiyuCard) -> String? {
        text(cardId: card.id, field: "mnem") ?? card.mnem
    }

    func effectiveWarn(_ card: TiyuCard) -> String? {
        text(cardId: card.id, field: "warn") ?? card.warn
    }

    func effectiveLines(_ lines: [AnswerLine], cardId: String) -> [AnswerLine] {
        lines.enumerated().map { i, line in
            AnswerLine(text: text(cardId: cardId, field: "lines.\(i)") ?? line.text, examples: line.examples)
        }
    }

    /// 列表预览（与 TiyuCard.previewText 同款逻辑，但用覆盖后的值）
    func effectivePreviewText(_ card: TiyuCard) -> String {
        if card.kind == "pd" { return effectiveExplanation(card) ?? "" }
        if let mm = card.mindmap,
           let first = effectiveMindmap(mm, cardId: card.id).sections.first?.points.first {
            return first.text
        }
        if let lines = card.lines, let first = effectiveLines(lines, cardId: card.id).first {
            return first.text
        }
        return effectiveAnswer(card)
    }

    // MARK: 墨迹

    private func inkURL(cardId: String) -> URL {
        annotationsURL.appendingPathComponent("\(cardId).drawing")
    }

    func hasInk(_ cardId: String) -> Bool {
        if let d = inkCache[cardId], !d.strokes.isEmpty { return true }
        return fileManager.fileExists(atPath: inkURL(cardId: cardId).path)
    }

    /// 读墨迹（按当前画布宽度缩放；没有返回 nil）
    func loadDrawing(cardId: String, width: CGFloat) -> PKDrawing? {
        let drawing: PKDrawing
        if let cached = inkCache[cardId] {
            drawing = cached
        } else {
            guard let data = try? Data(contentsOf: inkURL(cardId: cardId)),
                  let decoded = try? PKDrawing(data: data) else { return nil }
            inkCache[cardId] = decoded
            drawing = decoded
        }
        guard width > 0, let stored = inkWidths[cardId], stored > 0,
              abs(stored - width) > 0.5 else {
            return drawing
        }
        let ratio = width / stored
        return drawing.transformed(using: CGAffineTransform(scaleX: ratio, y: ratio))
    }

    /// 存墨迹（调用方防抖；空墨迹 = 删文件）
    func saveDrawing(_ drawing: PKDrawing, cardId: String, width: CGFloat) {
        if drawing.strokes.isEmpty {
            deleteDrawing(cardId: cardId)
            return
        }
        try? fileManager.createDirectory(at: annotationsURL, withIntermediateDirectories: true)
        let data = drawing.dataRepresentation()
        try? data.write(to: inkURL(cardId: cardId), options: .atomic)
        inkCache[cardId] = drawing
        inkWidths[cardId] = width
        annotatedIds.insert(cardId)
        save()
    }

    func deleteDrawing(cardId: String) {
        inkCache.removeValue(forKey: cardId)
        inkWidths.removeValue(forKey: cardId)
        if !hasOverlay(cardId) { annotatedIds.remove(cardId) }
        try? fileManager.removeItem(at: inkURL(cardId: cardId))
        save()
    }

    // MARK: 覆盖层（v2.4.0：文本框 / 形状 / 图片 / 虚线笔画）
    //
    // 存 Documents/annotations/<cardId>.overlay.json；图片另存 annotations/images/<uuid>.img
    // （原数据原样存，UIImage(data:) 能认格式）。宽度变化时按比例缩放（与墨迹同款做法）。

    private func overlayFileURL(cardId: String) -> URL {
        annotationsURL.appendingPathComponent("\(cardId).overlay.json")
    }

    private var overlayImagesURL: URL { annotationsURL.appendingPathComponent("images") }

    func hasOverlay(_ cardId: String) -> Bool {
        if let doc = overlayCache[cardId], !doc.items.isEmpty { return true }
        return fileManager.fileExists(atPath: overlayFileURL(cardId: cardId).path)
    }

    /// 卡片是否有墨迹或覆盖层（目录“已标注”标记、阅读态展示用）
    func hasAnnotation(_ cardId: String) -> Bool {
        hasInk(cardId) || hasOverlay(cardId)
    }

    func loadOverlay(cardId: String, width: CGFloat) -> OverlayDocument? {
        let doc: OverlayDocument
        if let cached = overlayCache[cardId] {
            doc = cached
        } else {
            guard let data = try? Data(contentsOf: overlayFileURL(cardId: cardId)),
                  let decoded = try? JSONDecoder().decode(OverlayDocument.self, from: data) else { return nil }
            overlayCache[cardId] = decoded
            doc = decoded
        }
        guard width > 0, doc.width > 0, abs(doc.width - width) > 0.5 else { return doc }
        return doc.scaled(to: width)
    }

    func saveOverlay(_ doc: OverlayDocument, cardId: String, width: CGFloat) {
        if doc.items.isEmpty {
            deleteOverlay(cardId: cardId)
            return
        }
        try? fileManager.createDirectory(at: annotationsURL, withIntermediateDirectories: true)
        var toSave = doc
        toSave.width = width
        guard let data = try? JSONEncoder().encode(toSave) else { return }
        try? data.write(to: overlayFileURL(cardId: cardId), options: .atomic)
        overlayCache[cardId] = toSave
        annotatedIds.insert(cardId)
        save()
    }

    func deleteOverlay(cardId: String) {
        overlayCache.removeValue(forKey: cardId)
        try? fileManager.removeItem(at: overlayFileURL(cardId: cardId))
        if !hasInk(cardId) { annotatedIds.remove(cardId) }
        save()
    }

    /// 存一张贴纸图，返回文件名
    func saveOverlayImage(_ data: Data) -> String? {
        try? fileManager.createDirectory(at: overlayImagesURL, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".img"
        let url = overlayImagesURL.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
        } catch { return nil }
        return name
    }

    func overlayImageURL(fileName: String) -> URL {
        overlayImagesURL.appendingPathComponent(fileName)
    }

    func overlayImageData(fileName: String) -> Data? {
        try? Data(contentsOf: overlayImageURL(fileName: fileName))
    }

    // MARK: 清理

    /// 已知卡片 id 之外的覆盖/墨迹（内容更新后 id 消失的卡）
    func orphanIds(knownIds: Set<String>) -> [String] {
        let all = Set(textOverrides.keys).union(annotatedIds)
        return Array(all.subtracting(knownIds)).sorted()
    }

    func clearOrphans(knownIds: Set<String>) {
        for id in orphanIds(knownIds: knownIds) {
            textOverrides.removeValue(forKey: id)
            deleteDrawing(cardId: id)
            deleteOverlay(cardId: id)
        }
        save()
    }

    /// 清除本机全部文字覆盖与墨迹（不可恢复）
    func clearAll() {
        textOverrides = [:]
        inkWidths = [:]
        inkCache = [:]
        overlayCache = [:]
        annotatedIds = []
        try? fileManager.removeItem(at: annotationsURL)
        try? fileManager.removeItem(at: overridesURL)
    }

    // MARK: 持久化

    private func load() {
        guard let data = try? Data(contentsOf: overridesURL),
              let file = try? JSONDecoder().decode(OverridesFile.self, from: data) else { return }
        textOverrides = file.text
        inkWidths = file.inkWidths
    }

    private func save() {
        let file = OverridesFile(text: textOverrides, inkWidths: inkWidths)
        guard let data = try? JSONEncoder().encode(file) else { return }
        try? data.write(to: overridesURL, options: .atomic)
    }

    private func scanAnnotations() {
        guard let files = try? fileManager.contentsOfDirectory(atPath: annotationsURL.path) else { return }
        let drawingIds = files.filter { $0.hasSuffix(".drawing") }
            .map { ($0 as NSString).deletingPathExtension }
        let overlayIds = files.filter { $0.hasSuffix(".overlay.json") }
            .map { ($0 as NSString).deletingPathExtension.replacingOccurrences(of: ".overlay", with: "") }
        annotatedIds = Set(drawingIds).union(overlayIds)
    }
}
