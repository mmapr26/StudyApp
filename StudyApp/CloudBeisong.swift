import Foundation

// MARK: - 教基 Firestore 文档模型（与网页编辑器同一格式）
//
// 集合 beisong，6 个文档：meta、edu-a（第 1–7 章）、edu-b（第 8–14 章）、
// psy、edpsy、xiaosimen。
//   meta: {version, updatedAt, parts, keyMigration}
//   edu-a 等：{part, chapters: [FirestoreChapter], trees: [FirestoreTree], treeIndices: [Int]}
//   FirestoreChapter: {id, part, title, treeIndex, focus, exam, items: [FirestoreItem], ov}
//   FirestoreItem: {key, level("★★★"), title, detail: [String], exam, body, yihun?, koujue?}
//   FirestoreTree: {title, tree: MindmapNode}
// 网页编辑器：combineCloudData（6 文档 → 全量）/ splitCloudData（全量 → 6 文档），
// 写时整文档 .set()。App 走同一格式，读写同一批文档。
//
// 关键设计（顺序存在哪）：
//   卡片在章内的显示顺序由导图树（MindmapNode）驱动（App 的 sections/displayCards
//   与网页的板块分组都按树中出现顺序）。所以拖拽改顺序 = 改树里 item 节点的位置，
//   不动 items 数组（items 数组顺序决定卡片 id bs-{chapterId}-{序号}，动了会让
//   全部后续卡片 id 漂移、打勾/墨迹/文字覆盖全成孤儿）。
//   新卡：items 数组末尾追加（已有卡 id 不动），同时在树里对应小节下加一个
//   kind=item 的节点（key=新卡 webKey），显示位置由树决定。

// MARK: - 文档结构（Codable，与 Firestore REST 互转经 JSON）

struct BeisongFirestoreDoc: Codable {
    var part: String?
    var chapters: [FirestoreChapter]?
    var trees: [FirestoreTree]?
    var treeIndices: [Int]?
    // meta 文档字段
    var version: Int?
    var updatedAt: String?
    var parts: [BeisongPart]?
    var keyMigration: [String: String]?
}

struct FirestoreChapter: Codable {
    var id: String
    var part: String
    var title: String
    var treeIndex: Int?
    var focus: String?
    var exam: String?
    var items: [FirestoreItem]
    var ov: String?
}

struct FirestoreItem: Codable {
    var key: String
    var level: String
    var title: String
    var detail: [String]
    var exam: String?
    var body: String
    var yihun: String?
    var koujue: String?

    /// 星级 1–3（level 里 ★ 的个数）。
    var stars: Int { level.filter { $0 == "★" }.count }

    /// 由标题/星级/要点/考试类型生成 webKey（树节点用 key 认卡）。
    /// 格式与网页一致：□ ★★★ {标题}（{要点；连接}） — {考试}
    static func webKey(title: String, level: Int, detail: [String], exam: String) -> String {
        let stars = String(repeating: "★", count: max(1, min(3, level)))
        let detailPart = detail.filter { !$0.isEmpty }.joined(separator: "；")
        let head = "□ \(stars) \(title)"
        if detailPart.isEmpty {
            return exam.isEmpty ? head : "\(head) — \(exam)"
        }
        let withDetail = "\(head)（\(detailPart)）"
        return exam.isEmpty ? withDetail : "\(withDetail) — \(exam)"
    }
}

struct FirestoreTree: Codable {
    var title: String
    var tree: MindmapNode
}

// MARK: - 文档 id 归属

enum BeisongFirestore {
    /// 章 id → 所属 Firestore 文档 id（与 splitCloudData 的 defs 一致）。
    static func docId(forChapterId chapterId: String, part: String) -> String? {
        switch part {
        case "edu":
            // ch-edu-N：1–7 → edu-a，8–14 → edu-b
            let n = Int(chapterId.split(separator: "-").last ?? "") ?? 0
            return (1...7).contains(n) ? "edu-a" : "edu-b"
        case "psy": return "psy"
        case "edpsy": return "edpsy"
        default: return "xiaosimen"
        }
    }

    static let allDocIds = ["meta", "edu-a", "edu-b", "psy", "edpsy", "xiaosimen"]
    static let collection = "beisong"
}

// MARK: - Firestore 文档 ↔ [String: Any]（经 JSON 编解码）

enum FirestoreDocCoding {
    /// FirestoreDocument.fields → Codable 模型。
    static func decode<T: Decodable>(_ type: T.Type, from doc: FirestoreDocument) throws -> T {
        let dict = doc.toDictionary()
        let data = try JSONSerialization.data(withJSONObject: dict)
        return try JSONDecoder().decode(type, from: data)
    }

    /// Codable 模型 → Firestore fields（写回用）。
    static func encodeFields<T: Encodable>(_ value: T) throws -> [String: FirestoreValue] {
        let data = try JSONEncoder().encode(value)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw FirestoreError.invalidResponse
        }
        return obj.mapValues { FirestoreValue.fromAny($0) }
    }
}

// MARK: - 树操作（顺序存在树里）

enum BeisongTree {
    /// 把一棵树按深度优先展平成 item 节点序列（与 App 的 sections 派生顺序一致：
    /// 顶层节内按树中出现顺序；同一张卡出现两次只留第一次）。
    static func flattenedItemNodes(_ root: MindmapNode) -> [MindmapNode] {
        var out: [MindmapNode] = []
        var seen = Set<String>()
        func walk(_ node: MindmapNode) {
            for child in node.children ?? [] {
                if child.kind == "item" {
                    let key = child.key ?? child.title
                    if !seen.contains(key) {
                        seen.insert(key)
                        out.append(child)
                    }
                    walk(child)
                } else {
                    walk(child)
                }
            }
        }
        walk(root)
        return out
    }

    /// 某顶层节（sectionTitle）下的 item 节点（深度优先顺序）。
    /// 返回该节节点在树中的引用路径：用“节标题 + 节内扁平序号”定位。
    static func sectionItemNodes(root: MindmapNode, sectionTitle: String) -> [MindmapNode] {
        guard let section = root.children?.first(where: { $0.title == sectionTitle }) else { return [] }
        var out: [MindmapNode] = []
        var seen = Set<String>()
        func walk(_ node: MindmapNode) {
            for child in node.children ?? [] {
                if child.kind == "item" {
                    let key = child.key ?? child.title
                    if !seen.contains(key) { seen.insert(key); out.append(child) }
                    walk(child)
                } else {
                    walk(child)
                }
            }
        }
        walk(section)
        return out
    }

    /// 在节内把 item 节点从 from 移到 to（扁平序号），返回新树。
    /// 做法：把被拖节点从原父节点摘掉，插到“新前驱”后面（前驱所在父节点内紧跟前驱）；
    /// 移到节首时插到该节第一个 item 所在父节点的对应位置之前。
    /// 其余节点与分组结构不动。
    static func moveItem(in root: MindmapNode, sectionTitle: String, from: Int, to: Int) -> MindmapNode? {
        guard from != to else { return root }
        var root = root
        guard let sectionIndex = root.children?.firstIndex(where: { $0.title == sectionTitle }) else { return nil }
        let flat = sectionItemNodes(root: root, sectionTitle: sectionTitle)
        guard from >= 0, from < flat.count, to >= 0, to < flat.count else { return nil }
        var newFlat = flat
        let dragged = newFlat.remove(at: from)
        newFlat.insert(dragged, at: to)
        // 找到被拖节点在新顺序里的前驱（若有），以及它要去的父节点。
        let draggedKey = dragged.key ?? dragged.title
        // 1) 先从树里摘掉被拖节点（按 key 匹配，整棵树只删第一次出现）。
        guard removeItem(node: &root, key: draggedKey) else { return nil }
        // 2) 确定插入位置。
        let newIndex = newFlat.firstIndex(where: { ($0.key ?? $0.title) == draggedKey }) ?? to
        if newIndex == 0 {
            // 插到节首：作为该节第一个 item 所在父节点的第一个孩子（若该父节点是节本身，直接放节首）。
            guard insertAtSectionHead(node: &root, sectionIndex: sectionIndex, item: dragged) else { return nil }
        } else {
            let predecessor = newFlat[newIndex - 1]
            let predKey = predecessor.key ?? predecessor.title
            guard insertAfter(node: &root, predecessorKey: predKey, item: dragged) else { return nil }
        }
        return root
    }

    /// 在节下新增一个 item 节点（加卡用）：挂到该节最后一个 item 之后；
    /// 节不存在时在树末尾新建一节（标题即 sectionTitle）再挂。
    static func appendItem(in root: MindmapNode, sectionTitle: String, item: MindmapNode) -> MindmapNode {
        var root = root
        if root.children == nil { root.children = [] }
        if let sectionIndex = root.children?.firstIndex(where: { $0.title == sectionTitle }) {
            // 挂到该节最后一个 item 之后（前驱所在父节点内紧跟）。
            let flat = sectionItemNodes(root: root, sectionTitle: sectionTitle)
            if let last = flat.last {
                let lastKey = last.key ?? last.title
                if insertAfter(node: &root, predecessorKey: lastKey, item: item) { return root }
            }
            // 节内无 item：直接挂节下（先拷到局部变量再写回，避免重叠访问 root.children）。
            var sections = root.children ?? []
            var sectionChildren = sections[sectionIndex].children ?? []
            sectionChildren.append(item)
            sections[sectionIndex].children = sectionChildren
            root.children = sections
            return root
        }
        // 新建一节挂树尾。
        let section = MindmapNode(
            id: "sec-\(sectionTitle)", title: sectionTitle, kind: "section",
            level: nil, key: nil, hl: nil, children: [item]
        )
        root.children?.append(section)
        return root
    }

    // MARK: 目录节点操作（v2.7.0 目录编辑：板块/小节改名、添加、删除）
    //
    // 路径 = 从根出发、逐层 children 下标（含 item 在内的全下标，保证与编辑器
    // 展平顺序一致）。目录节点 = kind != "item" 的节点（group/section/guide）。
    // MindmapNode 的 title 是 let，改名靠沿路径重建节点。

    /// 按路径取节点。
    static func node(in root: MindmapNode, at path: [Int]) -> MindmapNode? {
        var current = root
        for index in path {
            guard let children = current.children, index >= 0, index < children.count else { return nil }
            current = children[index]
        }
        return current
    }

    /// 收集某节点子树里的全部 item 节点（深度优先、按 key 去重）。
    static func collectItems(in node: MindmapNode) -> [MindmapNode] {
        var out: [MindmapNode] = []
        var seen = Set<String>()
        func walk(_ n: MindmapNode) {
            for child in n.children ?? [] {
                if child.kind == "item" {
                    let key = child.key ?? child.title
                    if !seen.contains(key) { seen.insert(key); out.append(child) }
                }
                walk(child)
            }
        }
        walk(node)
        return out
    }

    private static func rebuilt(_ node: MindmapNode, title: String? = nil, children: [MindmapNode]? = nil) -> MindmapNode {
        MindmapNode(
            id: node.id, title: title ?? node.title, kind: node.kind,
            level: node.level, key: node.key, hl: node.hl,
            children: children ?? node.children
        )
    }

    /// 改名路径指向的目录节点。
    static func renameGroup(in root: MindmapNode, at path: [Int], newTitle: String) -> MindmapNode? {
        guard !path.isEmpty else { return nil }
        func rec(_ node: MindmapNode, _ path: ArraySlice<Int>) -> MindmapNode? {
            guard let index = path.first, var children = node.children,
                  index >= 0, index < children.count else { return nil }
            if path.count == 1 {
                guard children[index].kind != "item" else { return nil }
                children[index] = rebuilt(children[index], title: newTitle)
            } else {
                guard let newChild = rec(children[index], path.dropFirst()) else { return nil }
                children[index] = newChild
            }
            return rebuilt(node, children: children)
        }
        return rec(root, path[...])
    }

    /// 在父路径下追加一个目录节点（parentPath 为空 = 根下，即新板块）。
    static func addGroup(in root: MindmapNode, parentPath: [Int], title: String, id: String) -> MindmapNode? {
        let group = MindmapNode(id: id, title: title, kind: "group", level: nil, key: nil, hl: nil, children: [])
        func rec(_ node: MindmapNode, _ path: ArraySlice<Int>) -> MindmapNode? {
            if path.isEmpty {
                var children = node.children ?? []
                children.append(group)
                return rebuilt(node, children: children)
            }
            guard let index = path.first, var children = node.children,
                  index >= 0, index < children.count,
                  children[index].kind != "item",
                  let newChild = rec(children[index], path.dropFirst()) else { return nil }
            children[index] = newChild
            return rebuilt(node, children: children)
        }
        return rec(root, parentPath[...])
    }

    /// 删除路径指向的目录节点：它子树里的卡（item 节点）不删，
    /// 按原顺序上移到父节点的同一位置（删目录不删卡）。
    static func deleteGroup(in root: MindmapNode, at path: [Int]) -> MindmapNode? {
        guard !path.isEmpty else { return nil }
        func rec(_ node: MindmapNode, _ path: ArraySlice<Int>) -> MindmapNode? {
            guard let index = path.first, var children = node.children,
                  index >= 0, index < children.count else { return nil }
            if path.count == 1 {
                let target = children[index]
                guard target.kind != "item" else { return nil }
                let items = collectItems(in: target)
                children.replaceSubrange(index...index, with: items)
            } else {
                guard let newChild = rec(children[index], path.dropFirst()) else { return nil }
                children[index] = newChild
            }
            return rebuilt(node, children: children)
        }
        return rec(root, path[...])
    }

    // MARK: 内部：按 key 删节点 / 在前驱后插入 / 节首插入（递归改 struct，用 inout）

    /// 按 key 删除第一次出现的 item 节点（返回是否删到）。
    private static func removeItem(node: inout MindmapNode, key: String) -> Bool {
        guard var children = node.children else { return false }
        for i in children.indices {
            if children[i].kind == "item", (children[i].key ?? children[i].title) == key {
                children.remove(at: i)
                node.children = children
                return true
            }
            if removeItem(node: &children[i], key: key) {
                node.children = children
                return true
            }
        }
        return false
    }

    /// 在 key=predecessorKey 的节点后面插入 item（插进前驱的父节点，紧跟前驱）。
    private static func insertAfter(node: inout MindmapNode, predecessorKey: String, item: MindmapNode) -> Bool {
        guard var children = node.children else { return false }
        for i in children.indices {
            if (children[i].key ?? children[i].title) == predecessorKey {
                children.insert(item, at: i + 1)
                node.children = children
                return true
            }
            if insertAfter(node: &children[i], predecessorKey: predecessorKey, item: item) {
                node.children = children
                return true
            }
        }
        return false
    }

    /// 插到节首：作为该节的第一个孩子（深度优先遍历时它最先被访问，即扁平顺序首位）。
    private static func insertAtSectionHead(node: inout MindmapNode, sectionIndex: Int, item: MindmapNode) -> Bool {
        guard var sections = node.children, sectionIndex < sections.count else { return false }
        var sectionChildren = sections[sectionIndex].children ?? []
        sectionChildren.insert(item, at: 0)
        sections[sectionIndex].children = sectionChildren
        node.children = sections
        return true
    }
}

