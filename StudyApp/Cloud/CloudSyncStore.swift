import Foundation
import Combine

// MARK: - 云端同步（Route 2：共享内容）
//
// App 读两路并合并显示：
//   老内容：content.json（ContentStore 的 baseContent，revision 驱动更新）；
//   云端增量：Firestore（beisong 6 文档 + tiyu 22 文档）里相对 content.json
//   多出来的卡片与改动过的顺序，存在本地 overlay（Documents/cloud-overlay.json），
//   离线时照常用。
// 写：新卡 / 拖顺序直接写 Firestore（与网页编辑器同一批文档、同一格式），
//   网页立即能看到；本机 overlay 同步更新，列表立即刷新；另一台设备下次拉云端即同步。
// 登录：写操作必须已登录（FirebaseAuthStore.validIdToken）；未登录先弹登录。
// 读：公开读，不用令牌。

// MARK: - Overlay（云端相对 content.json 的增量，可 Codable 落盘）

struct CloudOverlay: Codable {
    /// 教基：chapterId → 云端版章节（items + 树）。只存“云端有、且与 content.json 不同”的章。
    var beisongChapters: [String: OverlayBeisongChapter]
    /// 教基：云端已删除的 base 章节 id（v2.7.0 目录编辑；缺席≠删除，靠与 base 比对得出）。
    var beisongDeletedChapterIds: [String]
    /// 教基：云端新增、content.json 里没有的章节（按云端顺序）。
    var beisongAddedChapters: [OverlayBeisongChapter]
    /// 体育：云端有、content.json 里没有的新卡（App 格式）。
    var tiyuAddedCards: [TiyuCard]
    /// 体育：小节顺序覆盖，"\(subject)\u{1f}\(subchapter)" → 该小节 cardIds 全量顺序。
    var tiyuOrder: [String: [String]]
    /// 体育：目录结构覆盖（v2.7.0：学科/子章节增删改名后与 base 结构不同才有值）。
    /// 有值时 mergedTiyu 以它为骨架：卡片按结构里的归属改写 subject/subchapter，
    /// 不在结构里的卡不显示。
    var tiyuStructure: [OverlayTiyuSubject]?
    var updatedAt: Date

    static let empty = CloudOverlay(
        beisongChapters: [:], beisongDeletedChapterIds: [], beisongAddedChapters: [],
        tiyuAddedCards: [], tiyuOrder: [:], tiyuStructure: nil, updatedAt: Date()
    )
}

/// 体育目录结构覆盖的一项（docId 稳定，name 可改）。
struct OverlayTiyuSubject: Codable {
    var docId: String
    var name: String
    var subchapters: [OverlayTiyuSubchapter]
}

struct OverlayTiyuSubchapter: Codable {
    var name: String
    var cardIds: [String]
}

struct OverlayBeisongChapter: Codable {
    /// 所属 Firestore 文档（edu-a / edu-b / psy / edpsy / xiaosimen）。
    var docId: String
    /// 云端章节（items 数组 + ov 等；items 顺序即 id 序号来源）。
    var chapter: FirestoreChapter
    /// 云端树（顺序的载体；nil 表示与 content.json 的树一致，用 base 的树）。
    var tree: MindmapNode?
}

// MARK: - 同步中心

@MainActor
final class CloudSyncStore: ObservableObject {
    static let shared = CloudSyncStore()

    @Published private(set) var overlay = CloudOverlay.empty
    /// 上次成功从云端拉取的时间（nil = 还没拉过）。
    @Published private(set) var lastSyncAt: Date?
    /// 最近一次同步失败的提示（nil = 正常）。
    @Published var syncError: String?
    @Published private(set) var isSyncing = false

    let auth = FirebaseAuthStore.shared
    private let firestore = FirestoreClient.shared
    private let fileManager = FileManager.default

    private var documentsURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var overlayURL: URL { documentsURL.appendingPathComponent("cloud-overlay.json") }

    /// 内存里的原始文档缓存（docId → 已解码文档），避免反复拉取。
    private var beisongDocCache: [String: BeisongFirestoreDoc] = [:]
    private var tiyuDocCache: [String: TiyuFirestoreDoc] = [:]
    private var tiyuMetaCache: TiyuFirestoreMeta?
    /// 由 ContentStore 注入：取 base 内容查章的 part（写回时定 docId 用）。
    private var baseContentProvider: (() -> StudyContent?)?

    private var cancellables = Set<AnyCancellable>()

    init() {
        loadOverlayFromDisk()
    }

    // MARK: Overlay 落盘 / 读盘

    private func loadOverlayFromDisk() {
        // UI 测试不读历史 overlay：同一模拟器里先前用例/真机同步落盘的增量
        // 会改目录结构与卡片归属，污染按内置 content.json 写的断言。
        guard !UITestMode.isActive else { return }
        guard let data = try? Data(contentsOf: overlayURL),
              let decoded = try? JSONDecoder().decode(CloudOverlay.self, from: data) else { return }
        overlay = decoded
    }

    private func saveOverlayToDisk() {
        // UI 测试不落盘 overlay，避免污染同模拟器后续启动。
        guard !UITestMode.isActive else { return }
        overlay.updatedAt = Date()
        guard let data = try? JSONEncoder().encode(overlay) else { return }
        try? data.write(to: overlayURL, options: .atomic)
    }

    private func updateOverlay(_ mutate: (inout CloudOverlay) -> Void) {
        mutate(&overlay)
        saveOverlayToDisk()
    }

    // MARK: 拉取 Firestore 文档（公开读）

    func fetchBeisongDoc(_ docId: String) async throws -> BeisongFirestoreDoc {
        if let cached = beisongDocCache[docId] { return cached }
        let doc = try await firestore.getDocument(collection: BeisongFirestore.collection, docId: docId)
        let decoded: BeisongFirestoreDoc = try FirestoreDocCoding.decode(BeisongFirestoreDoc.self, from: doc)
        beisongDocCache[docId] = decoded
        return decoded
    }

    func fetchTiyuDoc(_ docId: String) async throws -> TiyuFirestoreDoc {
        if let cached = tiyuDocCache[docId] { return cached }
        let doc = try await firestore.getDocument(collection: TiyuFirestore.collection, docId: docId)
        let decoded: TiyuFirestoreDoc = try FirestoreDocCoding.decode(TiyuFirestoreDoc.self, from: doc)
        tiyuDocCache[docId] = decoded
        return decoded
    }

    func fetchTiyuMeta() async throws -> TiyuFirestoreMeta {
        if let cached = tiyuMetaCache { return cached }
        let doc = try await firestore.getDocument(collection: TiyuFirestore.collection, docId: TiyuFirestore.metaDocId)
        let decoded: TiyuFirestoreMeta = try FirestoreDocCoding.decode(TiyuFirestoreMeta.self, from: doc)
        tiyuMetaCache = decoded
        return decoded
    }

    // MARK: 从云端重建 overlay（与 baseContent 比对，只留增量）

    /// 拉取全部 beisong + tiyu 文档，与 baseContent 比对后重建 overlay。
    /// 失败时不清空已有 overlay（离线照常用），只记 syncError。
    func refreshFromCloud(baseContent: StudyContent?) async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            var newOverlay = CloudOverlay.empty
            // 教基：6 个文档
            var seenChapterIds = Set<String>()
            for docId in BeisongFirestore.allDocIds where docId != "meta" {
                let doc = try await fetchBeisongDoc(docId)
                for chapter in doc.chapters ?? [] {
                    seenChapterIds.insert(chapter.id)
                    let tree = treeForChapter(chapter, in: doc)
                    if baseContent?.beisong.chapters.contains(where: { $0.id == chapter.id }) == true {
                        if let entry = overlayEntry(for: chapter, tree: tree, docId: docId, baseContent: baseContent) {
                            newOverlay.beisongChapters[chapter.id] = entry
                        }
                    } else {
                        // 云端新增章节（目录编辑加的）：整章进 added 列表。
                        newOverlay.beisongAddedChapters.append(
                            OverlayBeisongChapter(docId: docId, chapter: chapter, tree: tree)
                        )
                    }
                }
            }
            // 墓碑：base 里有、云端整轮都没见到的章节 = 已被删除。
            if let base = baseContent {
                newOverlay.beisongDeletedChapterIds = base.beisong.chapters
                    .map { $0.id }
                    .filter { !seenChapterIds.contains($0) }
            }
            // 体育：22 个文档（meta + 21 科目）
            let meta = try await fetchTiyuMeta()
            var baseTiyuIds = Set<String>()
            if let base = baseContent {
                baseTiyuIds = Set(base.tiyu.cards.map { $0.id })
            }
            // 文档顺序：meta.subjects 注册表优先（App 新增的学科靠它被发现），
            // 否则用静态表按 docId 排序（与 base 学科顺序一致）。
            var docOrder: [(docId: String, nameHint: String)] = []
            if let subs = meta.subjects, !subs.isEmpty {
                for sub in subs {
                    if let id = sub.id, !id.isEmpty { docOrder.append((id, sub.name ?? "")) }
                }
            }
            if docOrder.isEmpty {
                docOrder = TiyuFirestore.subjectDocIds
                    .sorted { $0.value < $1.value }
                    .map { (docId: $0.value, nameHint: $0.key) }
            }
            var cloudStructure: [OverlayTiyuSubject] = []
            for (docId, nameHint) in docOrder {
                let doc = try await fetchTiyuDoc(docId)
                let subjectName = doc.subject ?? (nameHint.isEmpty
                    ? (TiyuFirestore.subjectDocIds.first { $0.value == docId }?.key ?? docId)
                    : nameHint)
                cloudStructure.append(OverlayTiyuSubject(
                    docId: docId, name: subjectName,
                    subchapters: (doc.subchapters ?? []).map {
                        OverlayTiyuSubchapter(name: $0.name, cardIds: $0.ids)
                    }
                ))
                guard let cards = doc.cards, let subchapters = doc.subchapters else { continue }
                // 新卡：云端有、content.json 里没有
                for (cardId, fcard) in cards {
                    if !baseTiyuIds.contains(cardId) {
                        let sub = subchapterName(for: cardId, in: subchapters) ?? ""
                        let appCard = TiyuFirestoreConversion.toAppCard(id: cardId, firestore: fcard, subject: subjectName, subchapter: sub)
                        newOverlay.tiyuAddedCards.append(appCard)
                    }
                }
                // 顺序：云端 ids 与 content.json 的 cardIds 不同则记覆盖
                if let base = baseContent {
                    for sub in subchapters {
                        let baseIds = base.tiyu.subjects.first { $0.name == subjectName }?
                            .subchapters.first { $0.name == sub.name }?.cardIds ?? []
                        let cloudIds = sub.ids
                        // 只比对两边都有的卡的相对顺序（新卡已单独处理，不干扰比对）
                        let baseFiltered = baseIds.filter { cloudIds.contains($0) }
                        let cloudFiltered = cloudIds.filter { baseIds.contains($0) }
                        if baseFiltered != cloudFiltered {
                            newOverlay.tiyuOrder["\(subjectName)\u{1f}\(sub.name)"] = cloudIds
                        }
                    }
                }
            }
            // 云端结构与 base 不一致（增删改名）才记结构覆盖。
            if !tiyuStructureMatchesBase(cloudStructure, base: baseContent) {
                newOverlay.tiyuStructure = cloudStructure
            }
            _ = meta
            updateOverlay { $0 = newOverlay }
            lastSyncAt = Date()
            syncError = nil
        } catch {
            syncError = (error as? FirestoreError)?.userMessage ?? "云端同步失败，请连上网再试"
        }
    }

    /// 云端体育结构与 base 是否完全一致（学科名/子章节名/每节 cardIds 全同）。
    private func tiyuStructureMatchesBase(_ structure: [OverlayTiyuSubject], base: StudyContent?) -> Bool {
        guard let base else { return false }
        let baseSubjects = base.tiyu.subjects
        guard baseSubjects.count == structure.count else { return false }
        for (bs, cs) in zip(baseSubjects, structure) {
            guard bs.name == cs.name, bs.subchapters.count == cs.subchapters.count else { return false }
            for (bsc, csc) in zip(bs.subchapters, cs.subchapters) {
                guard bsc.name == csc.name, bsc.cardIds == csc.cardIds else { return false }
            }
        }
        return true
    }

    /// 某章的云端树（按 treeIndex 在文档的 trees/treeIndices 里找）。
    private func treeForChapter(_ chapter: FirestoreChapter, in doc: BeisongFirestoreDoc) -> MindmapNode? {
        guard let treeIndex = chapter.treeIndex,
              let indices = doc.treeIndices,
              let trees = doc.trees,
              let pos = indices.firstIndex(of: treeIndex),
              pos < trees.count else { return nil }
        return trees[pos].tree
    }

    /// 该章是否要进 overlay（有新卡，或树顺序与 content.json 不同）。
    private func overlayEntry(for chapter: FirestoreChapter, tree: MindmapNode?, docId: String, baseContent: StudyContent?) -> OverlayBeisongChapter? {
        guard let base = baseContent?.beisong.chapters.first(where: { $0.id == chapter.id }) else {
            // content.json 里没有这章（不应发生），整章进 overlay。
            return OverlayBeisongChapter(docId: docId, chapter: chapter, tree: tree)
        }
        let baseKeys = Set(base.cards.map { $0.webKey })
        let hasNewCard = chapter.items.contains { !baseKeys.contains($0.key) }
        let treeDiffers: Bool = {
            guard let cloudTree = tree, let baseTree = base.tree else { return tree != nil || base.tree != nil }
            let cloudOrder = BeisongTree.flattenedItemNodes(cloudTree).map { $0.key ?? $0.title }
            let baseOrder = BeisongTree.flattenedItemNodes(baseTree).map { $0.key ?? $0.title }
            return cloudOrder != baseOrder
        }()
        guard hasNewCard || treeDiffers else { return nil }
        return OverlayBeisongChapter(docId: docId, chapter: chapter, tree: treeDiffers ? tree : nil)
    }

    private func subchapterName(for cardId: String, in subchapters: [TiyuFirestoreDoc.TiyuFirestoreSubchapter]) -> String? {
        subchapters.first { $0.ids.contains(cardId) }?.name
    }

    // MARK: 合并（ContentStore 用：base + overlay → 生效内容）

    /// 教基：base 章 + overlay 章 → 合并后章节（新卡追加、树用云端的、mindmap 从 base 按标题补）。
    static func mergedBeisongChapter(base: BeisongChapter, overlayChapter: OverlayBeisongChapter?) -> BeisongChapter {
        guard let oc = overlayChapter else { return base }
        let baseByKey: [String: BeisongCard] = Dictionary(uniqueKeysWithValues: base.cards.compactMap { ($0.webKey, $0) })
        let baseByTitle: [String: BeisongCard] = Dictionary(uniqueKeysWithValues: base.cards.map { ($0.title, $0) })
        var cards: [BeisongCard] = []
        var usedIds = Set(base.cards.map { $0.id })
        for (index, item) in oc.chapter.items.enumerated() {
            if let existing = baseByKey[item.key] ?? baseByTitle[item.title] {
                cards.append(existing)
            } else {
                // 新卡：id 按其在 items 数组里的位置生成（与 content 生成规则一致：bs-{章}-{序号}）。
                var newId = "bs-\(base.id)-\(String(format: "%03d", index + 1))"
                if usedIds.contains(newId) {
                    // 位置 id 已被占（不应发生），用标题哈希兜底，保证唯一。
                    newId = "bs-\(base.id)-new-\(abs(item.title.hashValue) % 100000)"
                }
                usedIds.insert(newId)
                let mindmap: MindmapBlock? = nil
                cards.append(BeisongCard(
                    id: newId, title: item.title, level: item.stars, exam: item.exam ?? "",
                    body: item.body, detail: item.detail, webKey: item.key,
                    yihun: item.yihun, koujue: item.koujue, mindmap: mindmap
                ))
            }
        }
        return BeisongChapter(
            id: base.id, part: base.part, title: oc.chapter.title, focus: base.focus, exam: base.exam,
            overview: base.overview, tree: oc.tree ?? base.tree, cards: cards
        )
    }

    /// 教基：云端新增章节（base 里没有）→ App 章节（卡 id 按 items 位置生成，与加卡规则一致）。
    static func cloudOnlyChapter(overlayChapter oc: OverlayBeisongChapter) -> BeisongChapter {
        let cards = oc.chapter.items.enumerated().map { (index, item) in
            BeisongCard(
                id: "bs-\(oc.chapter.id)-\(String(format: "%03d", index + 1))",
                title: item.title, level: item.stars, exam: item.exam ?? "",
                body: item.body, detail: item.detail, webKey: item.key,
                yihun: item.yihun, koujue: item.koujue, mindmap: nil
            )
        }
        return BeisongChapter(
            id: oc.chapter.id, part: oc.chapter.part, title: oc.chapter.title,
            focus: oc.chapter.focus ?? "", exam: oc.chapter.exam ?? "",
            overview: oc.chapter.ov ?? "", tree: oc.tree, cards: cards
        )
    }

    /// 体育：base + overlay → 合并后（新卡追加；有顺序覆盖的小节按云端 ids 排）。
    static func mergedTiyu(base: TiyuData, overlay: CloudOverlay) -> TiyuData {
        // v2.7.0：有目录结构覆盖时以云端结构为骨架（学科/子章节增删改名走这条）。
        if let structure = overlay.tiyuStructure {
            var allCards: [String: TiyuCard] = [:]
            for c in base.cards { allCards[c.id] = c }
            for c in overlay.tiyuAddedCards where allCards[c.id] == nil { allCards[c.id] = c }
            var subjects: [TiyuSubject] = []
            var cards: [TiyuCard] = []
            for sub in structure {
                var subchapters: [TiyuSubchapter] = []
                for sc in sub.subchapters {
                    let validIds = sc.cardIds.filter { allCards[$0] != nil }
                    subchapters.append(TiyuSubchapter(name: sc.name, cardIds: validIds))
                    for id in validIds {
                        if let card = allCards[id] {
                            cards.append(card.withPlacement(subject: sub.name, subchapter: sc.name))
                        }
                    }
                }
                subjects.append(TiyuSubject(name: sub.name, subchapters: subchapters))
            }
            return TiyuData(subjects: subjects, cards: cards)
        }
        var cards = base.cards
        var existingIds = Set(cards.map { $0.id })
        for added in overlay.tiyuAddedCards where !existingIds.contains(added.id) {
            cards.append(added)
            existingIds.insert(added.id)
        }
        // 小节顺序覆盖：稳定排序，只动有覆盖的小节内部相对顺序。
        if !overlay.tiyuOrder.isEmpty {
            let originalIndex: [String: Int] = Dictionary(uniqueKeysWithValues: cards.enumerated().map { ($1.id, $0) })
            // 小节首次出现位置（保持小节间相对顺序不动）
            var subchapterFirstSeen: [String: Int] = [:]
            for (i, card) in cards.enumerated() {
                let key = "\(card.subject)\u{1f}\(card.subchapter)"
                if subchapterFirstSeen[key] == nil { subchapterFirstSeen[key] = i }
            }
            cards = cards.sorted { a, b in
                let ka = "\(a.subject)\u{1f}\(a.subchapter)"
                let kb = "\(b.subject)\u{1f}\(b.subchapter)"
                if ka != kb {
                    return (subchapterFirstSeen[ka] ?? 0) < (subchapterFirstSeen[kb] ?? 0)
                }
                // 同一小节：有覆盖则按覆盖里的序号，否则按原序号。
                let orderA = overlay.tiyuOrder[ka]
                let orderB = overlay.tiyuOrder[kb]
                let posA = orderA?.firstIndex(of: a.id) ?? (originalIndex[a.id] ?? 0) + 10_000
                let posB = orderB?.firstIndex(of: b.id) ?? (originalIndex[b.id] ?? 0) + 10_000
                return posA < posB
            }
        }
        // subjects 的 cardIds 同步覆盖（目录计数与翻页用）。
        var subjects = base.subjects
        for si in subjects.indices {
            for ci in subjects[si].subchapters.indices {
                let key = "\(subjects[si].name)\u{1f}\(subjects[si].subchapters[ci].name)"
                if let order = overlay.tiyuOrder[key] {
                    subjects[si].subchapters[ci].cardIds = order
                }
                // 新卡追加进对应小节的 cardIds。
                let newIds = overlay.tiyuAddedCards
                    .filter { $0.subject == subjects[si].name && $0.subchapter == subjects[si].subchapters[ci].name }
                    .map { $0.id }
                    .filter { !subjects[si].subchapters[ci].cardIds.contains($0) }
                subjects[si].subchapters[ci].cardIds.append(contentsOf: newIds)
            }
        }
        return TiyuData(subjects: subjects, cards: cards)
    }
}

// MARK: - 写操作（需登录；写 Firestore + 同步更新本地 overlay）

extension CloudSyncStore {
    /// 取有效 idToken（未登录时抛 AuthError.notSignedIn，调用方据此弹登录）。
    private func requireIdToken() async throws -> String {
        try await auth.validIdToken()
    }

    // MARK: 教基：加卡

    /// 在某章某节末尾加一张新卡。items 追加（已有卡 id 不动）+ 树里该节末尾加 item 节点。
    /// 返回新建的 App 卡（id 已按位置生成）。
    @discardableResult
    func addBeisongCard(
        chapterId: String, sectionTitle: String,
        title: String, body: String, level: Int, exam: String,
        detail: [String], koujue: String?
    ) async throws -> BeisongCard {
        let token = try await requireIdToken()
        let docId = docIdForBeisongChapter(chapterId)
        var doc = try await fetchBeisongDoc(docId)
        guard let chIndex = doc.chapters?.firstIndex(where: { $0.id == chapterId }) else {
            throw FirestoreError.notFound
        }
        var chapter = doc.chapters![chIndex]
        // 生成 webKey（去重：同章已有同 key 时在标题后加序号）。
        var webKey = FirestoreItem.webKey(title: title, level: level, detail: detail, exam: exam)
        let existingKeys = Set(chapter.items.map { $0.key })
        if existingKeys.contains(webKey) {
            webKey = FirestoreItem.webKey(title: "\(title)（2）", level: level, detail: detail, exam: exam)
        }
        let item = FirestoreItem(
            key: webKey, level: String(repeating: "★", count: max(1, min(3, level))),
            title: title, detail: detail, exam: exam, body: body, yihun: nil, koujue: koujue
        )
        chapter.items.append(item)
        // 树里对应节末尾加节点。
        let treeIndex = chapter.treeIndex ?? 0
        var treeNode: MindmapNode?
        if let trees = doc.trees, let indices = doc.treeIndices,
           let pos = indices.firstIndex(of: treeIndex), pos < trees.count {
            var root = trees[pos].tree
            let node = MindmapNode(
                id: "item-\(webKey)", title: title, kind: "item",
                level: String(repeating: "★", count: max(1, min(3, level))),
                key: webKey, hl: nil, children: nil
            )
            root = BeisongTree.appendItem(in: root, sectionTitle: sectionTitle, item: node)
            doc.trees?[pos].tree = root
            treeNode = root
        }
        doc.chapters?[chIndex] = chapter
        // 写回整文档。
        let fields = try FirestoreDocCoding.encodeFields(doc)
        try await firestore.setDocument(collection: BeisongFirestore.collection, docId: docId, fields: fields, idToken: token)
        beisongDocCache[docId] = doc
        // 更新本地 overlay（新卡 + 新树），列表立即刷新。
        let newId = "bs-\(chapterId)-\(String(format: "%03d", chapter.items.count))"
        let newCard = BeisongCard(
            id: newId, title: title, level: level, exam: exam, body: body,
            detail: detail, webKey: webKey, yihun: nil, koujue: koujue, mindmap: nil
        )
        updateOverlay { overlay in
            var entry = overlay.beisongChapters[chapterId]
                ?? OverlayBeisongChapter(docId: docId, chapter: chapter, tree: treeNode)
            entry.chapter = chapter
            if let treeNode { entry.tree = treeNode }
            overlay.beisongChapters[chapterId] = entry
        }
        return newCard
    }

    // MARK: 教基：拖顺序（同一节内）

    /// 把某节里的一张卡从 from 移到 to（节内扁平序号）。只改树，不动 items 数组。
    func moveBeisongCard(chapterId: String, sectionTitle: String, cardKey: String, from: Int, to: Int) async throws {
        let token = try await requireIdToken()
        let docId = docIdForBeisongChapter(chapterId)
        var doc = try await fetchBeisongDoc(docId)
        guard let chIndex = doc.chapters?.firstIndex(where: { $0.id == chapterId }) else {
            throw FirestoreError.notFound
        }
        let chapter = doc.chapters![chIndex]
        guard let treeIndex = chapter.treeIndex,
              let indices = doc.treeIndices,
              let trees = doc.trees,
              let pos = indices.firstIndex(of: treeIndex), pos < trees.count else {
            throw FirestoreError.notFound
        }
        let oldRoot = trees[pos].tree
        guard let newRoot = BeisongTree.moveItem(in: oldRoot, sectionTitle: sectionTitle, from: from, to: to) else {
            throw FirestoreError.invalidResponse
        }
        // 乐观更新：先改本地 overlay，列表立即刷新；写云端随后进行，失败则回滚。
        let hadEntry = overlay.beisongChapters[chapterId] != nil
        updateOverlay { overlay in
            if var entry = overlay.beisongChapters[chapterId] {
                entry.tree = newRoot
                overlay.beisongChapters[chapterId] = entry
            } else {
                overlay.beisongChapters[chapterId] = OverlayBeisongChapter(docId: docId, chapter: chapter, tree: newRoot)
            }
        }
        doc.trees?[pos].tree = newRoot
        do {
            let fields = try FirestoreDocCoding.encodeFields(doc)
            try await firestore.setDocument(collection: BeisongFirestore.collection, docId: docId, fields: fields, idToken: token)
        } catch {
            updateOverlay { overlay in
                if hadEntry {
                    overlay.beisongChapters[chapterId]?.tree = oldRoot
                } else {
                    overlay.beisongChapters.removeValue(forKey: chapterId)
                }
            }
            throw error
        }
        beisongDocCache[docId] = doc
    }

    // MARK: 体育：加卡（主观题 zg）

    /// 在某科目某小节末尾加一张主观题卡。id 从 meta.nextIds.zg 取号；
    /// 写科目文档（cards map + 小节 ids 追加）与 meta 文档（nextIds.zg +1、totalCards +1）。
    @discardableResult
    func addTiyuCard(
        subject: String, subchapter: String,
        title: String, answer: String, stars: Int, type: String
    ) async throws -> TiyuCard {
        let token = try await requireIdToken()
        guard let docId = TiyuFirestore.docId(forSubject: subject) else {
            throw FirestoreError.notFound
        }
        var meta = try await fetchTiyuMeta()
        let nextZg = (meta.nextIds?.zg ?? 411)
        let newId = "zg-\(nextZg)"
        var doc = try await fetchTiyuDoc(docId)
        if doc.cards == nil { doc.cards = [:] }
        if doc.subchapters == nil { doc.subchapters = [] }
        let fcard = TiyuFirestoreConversion.newZgFirestoreCard(id: newId, title: title, answer: answer, stars: stars, type: type)
        doc.cards?[newId] = fcard
        if let subIndex = doc.subchapters?.firstIndex(where: { $0.name == subchapter }) {
            if !(doc.subchapters?[subIndex].ids.contains(newId) ?? false) {
                doc.subchapters?[subIndex].ids.append(newId)
            }
        } else {
            doc.subchapters?.append(TiyuFirestoreDoc.TiyuFirestoreSubchapter(name: subchapter, ids: [newId]))
        }
        doc.updatedAt = ISO8601DateFormatter().string(from: Date())
        let fields = try FirestoreDocCoding.encodeFields(doc)
        try await firestore.setDocument(collection: TiyuFirestore.collection, docId: docId, fields: fields, idToken: token)
        // meta：nextIds.zg +1、totalCards +1。
        if meta.nextIds == nil { meta.nextIds = TiyuFirestoreMeta.NextIds(zg: nextZg, tk: nil, pd: nil, k18: nil) }
        meta.nextIds?.zg = nextZg + 1
        meta.totalCards = (meta.totalCards ?? 0) + 1
        meta.updatedAt = ISO8601DateFormatter().string(from: Date())
        let metaFields = try FirestoreDocCoding.encodeFields(meta)
        try await firestore.setDocument(collection: TiyuFirestore.collection, docId: TiyuFirestore.metaDocId, fields: metaFields, idToken: token)
        tiyuDocCache[docId] = doc
        tiyuMetaCache = meta
        // 更新本地 overlay。
        let lines: [AnswerLine]? = {
            let parts = answer.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            return parts.isEmpty ? nil : parts.map { AnswerLine(text: $0, examples: []) }
        }()
        let newCard = TiyuCard(
            id: newId, subject: subject, subchapter: subchapter, kind: "zg",
            type: type.isEmpty ? "问答" : type, title: title, answer: answer, stars: stars,
            freq: stars >= 3 ? "高频" : (stars == 2 ? "中频" : "低频"),
            question: nil, part: nil, bookPage: nil, knowledgePoint: nil, relatedIds: nil,
            section: nil, qno: nil, statement: nil, correct: nil, explanation: nil,
            source: nil, warn: nil, mnem: nil, mindmap: nil, lines: lines, pitfalls: nil
        )
        updateOverlay { overlay in
            overlay.tiyuAddedCards.append(newCard)
            let key = "\(subject)\u{1f}\(subchapter)"
            if var order = overlay.tiyuOrder[key] {
                if !order.contains(newId) { order.append(newId) }
                overlay.tiyuOrder[key] = order
            }
        }
        return newCard
    }

    // MARK: 体育：拖顺序（同一小节内）

    /// 把某小节里的一张卡从 from 移到 to（该小节 ids 数组内序号）。只改 ids 数组。
    func moveTiyuCard(subject: String, subchapter: String, cardId: String, from: Int, to: Int) async throws {
        let token = try await requireIdToken()
        guard let docId = TiyuFirestore.docId(forSubject: subject) else {
            throw FirestoreError.notFound
        }
        var doc = try await fetchTiyuDoc(docId)
        guard let subIndex = doc.subchapters?.firstIndex(where: { $0.name == subchapter }),
              var ids = doc.subchapters?[subIndex].ids,
              from >= 0, from < ids.count, to >= 0, to < ids.count, from != to else {
            throw FirestoreError.invalidResponse
        }
        let oldIds = ids
        if ids[from] == cardId {
            let moved = ids.remove(at: from)
            ids.insert(moved, at: to)
        } else {
            // 列表顺序与云端不一致：按 cardId 找真实位置再移。
            guard let realFrom = ids.firstIndex(of: cardId) else { throw FirestoreError.invalidResponse }
            let moved = ids.remove(at: realFrom)
            ids.insert(moved, at: to)
        }
        doc.subchapters?[subIndex].ids = ids
        // 乐观更新：先改本地 overlay，列表立即刷新；写失败回滚。
        let key = "\(subject)\u{1f}\(subchapter)"
        let hadOrder = overlay.tiyuOrder[key] != nil
        updateOverlay { overlay in
            overlay.tiyuOrder[key] = ids
        }
        do {
            try await writeTiyuDoc(doc: doc, docId: docId, token: token)
        } catch {
            updateOverlay { overlay in
                if hadOrder {
                    overlay.tiyuOrder[key] = oldIds
                } else {
                    overlay.tiyuOrder.removeValue(forKey: key)
                }
            }
            throw error
        }
    }

    /// 只写体育科目文档（不碰 overlay；overlay 由调用方乐观更新/回滚）。
    private func writeTiyuDoc(doc: TiyuFirestoreDoc, docId: String, token: String) async throws {
        var doc = doc
        doc.updatedAt = ISO8601DateFormatter().string(from: Date())
        let fields = try FirestoreDocCoding.encodeFields(doc)
        try await firestore.setDocument(collection: TiyuFirestore.collection, docId: docId, fields: fields, idToken: token)
        tiyuDocCache[docId] = doc
    }

    // MARK: 内部：取章的 part（写回时定 docId 用）

    /// 由 ContentStore 注入的 base 内容查章的 part；拿不到时按章 id 猜（edu 缺省）。
    func setBaseContentProvider(_ provider: @escaping () -> StudyContent?) {
        baseContentProvider = provider
    }

    private func baseChapterForMerge(_ chapterId: String) -> BeisongChapter? {
        baseContentProvider?()?.beisong.chapters.first { $0.id == chapterId }
    }

    private func chapterPart(_ chapterId: String) -> String {
        baseChapterForMerge(chapterId)?.part ?? "edu"
    }
}

// MARK: - 目录编辑（v2.7.0：章节/板块/小节、学科/子章节 增删改名）
//
// 全部走云端（需登录），与网页编辑器同库。教基章节的文档归属以 overlay
// 记录为准（自定义章节 id 不走编号路由）；体育学科以 docId 为稳定键，
// 名字只是文档里的 subject 字段 + meta 注册表里的一项，改名不断同步。
// 结构性改动写成功后同步更新本地 overlay，目录立即刷新；另一台设备
// 下次 refreshFromCloud 时按同一套比对重建。

extension CloudSyncStore {
    /// 章节 → Firestore 文档 id：overlay 记录优先，其次按编号路由推断。
    func docIdForBeisongChapter(_ chapterId: String) -> String {
        if let entry = overlay.beisongChapters[chapterId] { return entry.docId }
        if let entry = overlay.beisongAddedChapters.first(where: { $0.chapter.id == chapterId }) {
            return entry.docId
        }
        return BeisongFirestore.docId(forChapterId: chapterId, part: chapterPart(chapterId)) ?? "edu-a"
    }

    private func writeBeisongDoc(_ doc: BeisongFirestoreDoc, docId: String, token: String) async throws {
        let fields = try FirestoreDocCoding.encodeFields(doc)
        try await firestore.setDocument(collection: BeisongFirestore.collection, docId: docId, fields: fields, idToken: token)
        beisongDocCache[docId] = doc
    }

    private func writeTiyuMeta(_ meta: TiyuFirestoreMeta, token: String) async throws {
        let fields = try FirestoreDocCoding.encodeFields(meta)
        try await firestore.setDocument(collection: TiyuFirestore.collection, docId: TiyuFirestore.metaDocId, fields: fields, idToken: token)
        tiyuMetaCache = meta
    }

    // MARK: 教基：章节改名 / 添加 / 删除

    /// 章节改名：改文档里的 chapter.title，并同步树根标题（网页按树标题显示）。
    func renameBeisongChapter(chapterId: String, newTitle: String) async throws {
        let token = try await requireIdToken()
        let docId = docIdForBeisongChapter(chapterId)
        var doc = try await fetchBeisongDoc(docId)
        guard let chIndex = doc.chapters?.firstIndex(where: { $0.id == chapterId }) else {
            throw FirestoreError.notFound
        }
        doc.chapters?[chIndex].title = newTitle
        if let treeIndex = doc.chapters?[chIndex].treeIndex,
           let indices = doc.treeIndices, let pos = indices.firstIndex(of: treeIndex),
           var trees = doc.trees, pos < trees.count {
            trees[pos].title = newTitle
            let root = trees[pos].tree
            trees[pos].tree = MindmapNode(
                id: root.id, title: newTitle, kind: root.kind,
                level: root.level, key: root.key, hl: root.hl, children: root.children
            )
            doc.trees = trees
        }
        try await writeBeisongDoc(doc, docId: docId, token: token)
        updateOverlay { overlay in
            if var entry = overlay.beisongChapters[chapterId] {
                entry.chapter.title = newTitle
                overlay.beisongChapters[chapterId] = entry
            }
            if let i = overlay.beisongAddedChapters.firstIndex(where: { $0.chapter.id == chapterId }) {
                overlay.beisongAddedChapters[i].chapter.title = newTitle
            }
        }
    }

    /// 添加章节：编号接该部分现有最大编号 +1（edu 新章 ≥15 自动落 edu-b，
    /// 与 docId 路由一致）；同时在文档里新建一棵空树。返回新章节 id。
    @discardableResult
    func addBeisongChapter(part: String, title: String) async throws -> String {
        let token = try await requireIdToken()
        // 先定编号：edu 跨两个文档取最大编号。
        var maxNumber = 0
        var targetDocId: String
        if part == "edu" {
            for docId in ["edu-a", "edu-b"] {
                let doc = try await fetchBeisongDoc(docId)
                for ch in doc.chapters ?? [] {
                    if let n = Int(ch.id.split(separator: "-").last ?? "") { maxNumber = max(maxNumber, n) }
                }
            }
            targetDocId = (maxNumber + 1) <= 7 ? "edu-a" : "edu-b"
        } else {
            targetDocId = BeisongFirestore.docId(forChapterId: "ch-\(part)-1", part: part) ?? "xiaosimen"
            let doc = try await fetchBeisongDoc(targetDocId)
            for ch in doc.chapters ?? [] where ch.part == part {
                if let n = Int(ch.id.split(separator: "-").last ?? "") { maxNumber = max(maxNumber, n) }
            }
        }
        let newId = "ch-\(part)-\(maxNumber + 1)"
        var doc = try await fetchBeisongDoc(targetDocId)
        let newTreeIndex = (doc.treeIndices?.max() ?? -1) + 1
        let root = MindmapNode(
            id: "root-\(newId)", title: title, kind: "root",
            level: nil, key: nil, hl: nil, children: []
        )
        let chapter = FirestoreChapter(
            id: newId, part: part, title: title, treeIndex: newTreeIndex,
            focus: nil, exam: nil, items: [], ov: nil
        )
        if doc.chapters == nil { doc.chapters = [] }
        if doc.trees == nil { doc.trees = [] }
        if doc.treeIndices == nil { doc.treeIndices = [] }
        doc.chapters?.append(chapter)
        doc.trees?.append(FirestoreTree(title: title, tree: root))
        doc.treeIndices?.append(newTreeIndex)
        try await writeBeisongDoc(doc, docId: targetDocId, token: token)
        updateOverlay { overlay in
            overlay.beisongAddedChapters.append(
                OverlayBeisongChapter(docId: targetDocId, chapter: chapter, tree: root)
            )
        }
        return newId
    }

    /// 删除章节：文档里摘掉章节与其树（整章卡片一并删除，调用方已二次确认）。
    func deleteBeisongChapter(chapterId: String) async throws {
        let token = try await requireIdToken()
        let docId = docIdForBeisongChapter(chapterId)
        var doc = try await fetchBeisongDoc(docId)
        guard let chIndex = doc.chapters?.firstIndex(where: { $0.id == chapterId }) else {
            throw FirestoreError.notFound
        }
        let chapter = doc.chapters![chIndex]
        doc.chapters?.remove(at: chIndex)
        if let treeIndex = chapter.treeIndex,
           let indices = doc.treeIndices,
           let pos = indices.firstIndex(of: treeIndex),
           (doc.trees?.count ?? 0) > pos {
            doc.trees?.remove(at: pos)
            doc.treeIndices?.remove(at: pos)
        }
        try await writeBeisongDoc(doc, docId: docId, token: token)
        let isBaseChapter = baseChapterForMerge(chapterId) != nil
        updateOverlay { overlay in
            overlay.beisongChapters.removeValue(forKey: chapterId)
            overlay.beisongAddedChapters.removeAll { $0.chapter.id == chapterId }
            if isBaseChapter, !overlay.beisongDeletedChapterIds.contains(chapterId) {
                overlay.beisongDeletedChapterIds.append(chapterId)
            }
        }
    }

    // MARK: 教基：导图树目录节点（板块/小节）改名 / 添加 / 删除

    /// 读某章当前生效的树（overlay 优先，否则 base）。
    func effectiveBeisongTree(chapterId: String) -> MindmapNode? {
        if let entry = overlay.beisongChapters[chapterId], let tree = entry.tree { return tree }
        if let entry = overlay.beisongAddedChapters.first(where: { $0.chapter.id == chapterId }),
           let tree = entry.tree { return tree }
        return baseChapterForMerge(chapterId)?.tree
    }

    private func overlayTree(for chapterId: String) -> MindmapNode? {
        if let entry = overlay.beisongChapters[chapterId] { return entry.tree }
        if let entry = overlay.beisongAddedChapters.first(where: { $0.chapter.id == chapterId }) {
            return entry.tree
        }
        return nil
    }

    private func setOverlayTree(chapterId: String, docId: String, chapter: FirestoreChapter, tree: MindmapNode?) {
        updateOverlay { overlay in
            if overlay.beisongChapters[chapterId] != nil {
                overlay.beisongChapters[chapterId]?.tree = tree
            } else if let i = overlay.beisongAddedChapters.firstIndex(where: { $0.chapter.id == chapterId }) {
                overlay.beisongAddedChapters[i].tree = tree
            } else if let tree {
                overlay.beisongChapters[chapterId] = OverlayBeisongChapter(docId: docId, chapter: chapter, tree: tree)
            }
        }
    }

    /// 对某章的树做一次变换并写回（乐观更新 + 失败回滚，同拖卡口径）。
    private func mutateBeisongTree(
        chapterId: String,
        _ transform: (MindmapNode) -> MindmapNode?
    ) async throws {
        let token = try await requireIdToken()
        let docId = docIdForBeisongChapter(chapterId)
        var doc = try await fetchBeisongDoc(docId)
        guard let chIndex = doc.chapters?.firstIndex(where: { $0.id == chapterId }),
              let treeIndex = doc.chapters?[chIndex].treeIndex,
              let indices = doc.treeIndices,
              let trees = doc.trees,
              let pos = indices.firstIndex(of: treeIndex), pos < trees.count else {
            throw FirestoreError.notFound
        }
        let chapter = doc.chapters![chIndex]
        let oldRoot = trees[pos].tree
        guard let newRoot = transform(oldRoot) else { throw FirestoreError.invalidResponse }
        let oldOverlayTree = overlayTree(for: chapterId)
        setOverlayTree(chapterId: chapterId, docId: docId, chapter: chapter, tree: newRoot)
        doc.trees?[pos].tree = newRoot
        do {
            try await writeBeisongDoc(doc, docId: docId, token: token)
        } catch {
            setOverlayTree(chapterId: chapterId, docId: docId, chapter: chapter, tree: oldOverlayTree)
            throw error
        }
    }

    func renameBeisongTreeGroup(chapterId: String, path: [Int], newTitle: String) async throws {
        try await mutateBeisongTree(chapterId: chapterId) {
            BeisongTree.renameGroup(in: $0, at: path, newTitle: newTitle)
        }
    }

    func addBeisongTreeGroup(chapterId: String, parentPath: [Int], title: String) async throws {
        let groupId = "grp-\(UUID().uuidString.prefix(8))"
        try await mutateBeisongTree(chapterId: chapterId) {
            BeisongTree.addGroup(in: $0, parentPath: parentPath, title: title, id: groupId)
        }
    }

    func deleteBeisongTreeGroup(chapterId: String, path: [Int]) async throws {
        try await mutateBeisongTree(chapterId: chapterId) {
            BeisongTree.deleteGroup(in: $0, at: path)
        }
    }

    // MARK: 体育：结构重建（写操作后与 refresh 同口径刷新 overlay 结构）

    /// 当前生效的体育学科清单（docId + 名字）：结构覆盖优先，否则 base + 静态表。
    func effectiveTiyuSubjects() -> [(docId: String, name: String)] {
        if let structure = overlay.tiyuStructure {
            return structure.map { (docId: $0.docId, name: $0.name) }
        }
        guard let base = baseContentProvider?() else { return [] }
        return base.tiyu.subjects.map {
            (docId: TiyuFirestore.docId(forSubject: $0.name) ?? "", name: $0.name)
        }
    }

    /// 从文档缓存重建 overlay.tiyuStructure（写操作成功后调用；缓存缺失的文档现拉）。
    private func rebuildTiyuStructureOverlay() async throws {
        let meta = try await fetchTiyuMeta()
        var docOrder: [(docId: String, nameHint: String)] = []
        if let subs = meta.subjects, !subs.isEmpty {
            for sub in subs {
                if let id = sub.id, !id.isEmpty { docOrder.append((id, sub.name ?? "")) }
            }
        }
        if docOrder.isEmpty {
            docOrder = TiyuFirestore.subjectDocIds
                .sorted { $0.value < $1.value }
                .map { (docId: $0.value, nameHint: $0.key) }
        }
        var structure: [OverlayTiyuSubject] = []
        for (docId, nameHint) in docOrder {
            let doc = try await fetchTiyuDoc(docId)
            let name = doc.subject ?? (nameHint.isEmpty
                ? (TiyuFirestore.subjectDocIds.first { $0.value == docId }?.key ?? docId)
                : nameHint)
            structure.append(OverlayTiyuSubject(
                docId: docId, name: name,
                subchapters: (doc.subchapters ?? []).map {
                    OverlayTiyuSubchapter(name: $0.name, cardIds: $0.ids)
                }
            ))
        }
        let matches = tiyuStructureMatchesBase(structure, base: baseContentProvider?())
        updateOverlay { overlay in
            overlay.tiyuStructure = matches ? nil : structure
        }
    }

    // MARK: 体育：学科改名 / 添加 / 删除

    /// 学科改名：改文档 subject 字段 + meta 注册表的名字（docId 不变，同步不断）。
    func renameTiyuSubject(docId: String, newName: String) async throws {
        let token = try await requireIdToken()
        var doc = try await fetchTiyuDoc(docId)
        doc.subject = newName
        try await writeTiyuDoc(doc: doc, docId: docId, token: token)
        var meta = try await fetchTiyuMeta()
        if var subs = meta.subjects, let i = subs.firstIndex(where: { $0.id == docId }) {
            subs[i].name = newName
            meta.subjects = subs
            try await writeTiyuMeta(meta, token: token)
        }
        try await rebuildTiyuStructureOverlay()
    }

    /// 添加学科：新建文档 + 在 meta 注册表登记。返回新 docId。
    @discardableResult
    func addTiyuSubject(name: String) async throws -> String {
        let token = try await requireIdToken()
        let docId = "sub-u\(Int(Date().timeIntervalSince1970))"
        let doc = TiyuFirestoreDoc(
            subject: name, part: "",
            updatedAt: ISO8601DateFormatter().string(from: Date()),
            subchapters: [], cards: [:], mindmap: [:]
        )
        try await writeTiyuDoc(doc: doc, docId: docId, token: token)
        var meta = try await fetchTiyuMeta()
        if meta.subjects == nil { meta.subjects = [] }
        meta.subjects?.append(TiyuFirestoreMeta.MetaSubject(id: docId, name: name, cards: 0, mindmap: 0))
        try await writeTiyuMeta(meta, token: token)
        try await rebuildTiyuStructureOverlay()
        return docId
    }

    /// 删除学科：删文档 + meta 注册表摘除（整科卡片一并删除，调用方已二次确认）。
    func deleteTiyuSubject(docId: String) async throws {
        let token = try await requireIdToken()
        let name = (try? await fetchTiyuDoc(docId))?.subject
            ?? effectiveTiyuSubjects().first { $0.docId == docId }?.name
        try await firestore.deleteDocument(collection: TiyuFirestore.collection, docId: docId, idToken: token)
        tiyuDocCache.removeValue(forKey: docId)
        var meta = try await fetchTiyuMeta()
        meta.subjects?.removeAll { $0.id == docId }
        try await writeTiyuMeta(meta, token: token)
        if let name {
            updateOverlay { overlay in
                overlay.tiyuAddedCards.removeAll { $0.subject == name }
            }
        }
        try await rebuildTiyuStructureOverlay()
    }

    // MARK: 体育：子章节改名 / 添加 / 删除

    func renameTiyuSubchapter(docId: String, oldName: String, newName: String) async throws {
        let token = try await requireIdToken()
        var doc = try await fetchTiyuDoc(docId)
        guard let i = doc.subchapters?.firstIndex(where: { $0.name == oldName }) else {
            throw FirestoreError.notFound
        }
        doc.subchapters?[i].name = newName
        // 判断题卡自带 subchapter 字段，一并改名保持一致。
        if var cards = doc.cards {
            for key in cards.keys where cards[key]?.subchapter == oldName {
                cards[key]?.subchapter = newName
            }
            doc.cards = cards
        }
        try await writeTiyuDoc(doc: doc, docId: docId, token: token)
        try await rebuildTiyuStructureOverlay()
    }

    func addTiyuSubchapter(docId: String, name: String) async throws {
        let token = try await requireIdToken()
        var doc = try await fetchTiyuDoc(docId)
        if doc.subchapters == nil { doc.subchapters = [] }
        guard !(doc.subchapters?.contains { $0.name == name } ?? false) else {
            throw FirestoreError.invalidResponse
        }
        doc.subchapters?.append(TiyuFirestoreDoc.TiyuFirestoreSubchapter(name: name, ids: []))
        try await writeTiyuDoc(doc: doc, docId: docId, token: token)
        try await rebuildTiyuStructureOverlay()
    }

    /// 删除子章节：该节的卡一并从文档删除（调用方已二次确认并写清卡数）。
    func deleteTiyuSubchapter(docId: String, name: String) async throws {
        let token = try await requireIdToken()
        var doc = try await fetchTiyuDoc(docId)
        guard let i = doc.subchapters?.firstIndex(where: { $0.name == name }) else {
            throw FirestoreError.notFound
        }
        let removedIds = doc.subchapters?[i].ids ?? []
        doc.subchapters?.remove(at: i)
        for id in removedIds { doc.cards?.removeValue(forKey: id) }
        try await writeTiyuDoc(doc: doc, docId: docId, token: token)
        if !removedIds.isEmpty {
            var meta = try await fetchTiyuMeta()
            meta.totalCards = max(0, (meta.totalCards ?? 0) - removedIds.count)
            try await writeTiyuMeta(meta, token: token)
            let removedSet = Set(removedIds)
            updateOverlay { overlay in
                overlay.tiyuAddedCards.removeAll { removedSet.contains($0.id) }
            }
        }
        try await rebuildTiyuStructureOverlay()
    }
}
