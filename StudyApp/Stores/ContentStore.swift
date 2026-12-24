import Combine
import Foundation

// MARK: - 内容源（content.json）
///
/// 数据层：内容只换 JSON，不用重编代码。
/// - 内置快照：StudyApp/Resources/content.json（首装离线也能全量背，不是示例内容）
/// - 远端：https://mmapr26.github.io/study-app/content.json（Actions 每次发版一起发布）
/// - 拉取：带 cache-buster；revision 变大才下载；校验通过才替换；
///   替换前把旧版留成 content-prev.json 回滚；失败静默，继续用本地版。
///
/// P0-2 懒解析（W1-4）：content.json 单文件与 revision/分发机制不变，格式不变。
/// 启动时只解码索引级数据（顶层元数据 + 章节树骨架 + 卡片 id/标题/星级等轻量
/// 元数据，见 ContentIndex），`content` 先给一份索引骨架内容（卡片正文为空、
/// 人物/导图为空），目录、计数、章节树、卡片 id 集合都能直接用；卡片正文、
/// 人物、导图等重数据在首次进入对应 Tab/章节时由 `ensureFullContent()`
/// 从保留的原始 Data 一次性物化（只发生一次，不在启动路径）。
/// 量测（revision 7 内置快照，脚本按索引字段复算、运行时日志同口径）：
/// - 全量文件 5,292,941 字节；索引重编码 715,826 字节（降 86.5%）。
/// - 索引对象数 2,829（4 parts + 32 章 + 629 教基卡 + 21 学科 + 2,143 体育卡）；
///   全量还要再解 200 人物（每人 10+ 数组字段）、55 导图单元的树、
///   629 张卡的导图树/分点与 2,143 张卡的 mindmap/lines 等重结构，启动不再承担。
/// 运行时以 AppLog(content) 的 indexLoaded / materialized 两条日志为准复现。
@MainActor
final class ContentStore: ObservableObject {
    static let remoteURL = URL(string: "https://mmapr26.github.io/study-app/content.json")!

    enum LoadState: Equatable {
        case loading
        case ready
        case failed
    }

    enum UpdateState: Equatable {
        case idle
        case checking
        case upToDate
        case available(revision: Int)
        case applied(revision: Int)
        case failed(String)
    }

    @Published private(set) var content: StudyContent?
    @Published private(set) var loadState: LoadState = .loading
    @Published var updateState: UpdateState = .idle

    /// 云端同步（Route 2）：Firestore 增量 overlay 的持有者。
    let cloudSync = CloudSyncStore.shared
    /// content.json 的原始内容（未叠加 overlay）；`content` 是合并后的生效内容。
    /// 懒解析期间先放索引骨架，物化后换成完整内容（overlay 在 recompute 时重叠）。
    private var baseContent: StudyContent?
    private var cancellables = Set<AnyCancellable>()

    /// 待物化的完整原始数据（启动时选中的缓存/内置快照原文）；物化后置 nil。
    private var pendingFullData: Data?
    /// 完整内容是否已物化（物化只发生一次）。
    private(set) var isFullContentLoaded = false
    /// 启动索引量测（供日志/汇报复现）：索引重编码字节数与索引对象数。
    private(set) var indexDecodedBytes = 0
    private(set) var indexObjectCount = 0
    private(set) var sourceDataBytes = 0

    private let fileManager = FileManager.default

    var documentsURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    var cacheURL: URL { documentsURL.appendingPathComponent("content.json") }
    var prevURL: URL { documentsURL.appendingPathComponent("content-prev.json") }

    var revision: Int { content?.revision ?? 0 }
    var updatedAt: String { content?.updatedAt ?? "" }

    /// 总数以 content.json 实际卡数为准（编辑器新增/删除后会变，不写死）；
    /// 索引骨架已带全部卡片 id，总数在启动后即可用，不必等物化。
    var beisongTotal: Int {
        content?.beisong.chapters.reduce(0) { $0 + $1.cards.count } ?? 0
    }
    var tiyuTotal: Int {
        content?.tiyu.cards.count ?? 0
    }

    init() {
        cloudSync.setBaseContentProvider { [weak self] in self?.baseContent }
        cloudSync.$overlay
            .dropFirst()
            .sink { [weak self] _ in self?.recomputeContent() }
            .store(in: &cancellables)
        loadLocal()
        // 后台静默拉一次云端增量（有网才更新，没网用本地 overlay，不阻塞启动）。
        // UI 测试跳过：28 个 Firestore 文档串行拉取 + overlay 中途重算会让
        // 目录/卡片内容随真实云端状态变化，断言不再确定（见 UITestMode）。
        guard !UITestMode.isActive else { return }
        Task { [weak self] in
            guard let self else { return }
            await self.cloudSync.refreshFromCloud(baseContent: self.baseContent)
        }
    }

    /// 手动拉一次云端增量（我的页「立即同步」用；内部用 baseContent 做比对）。
    func refreshCloud() async {
        await cloudSync.refreshFromCloud(baseContent: baseContent)
    }

    /// baseContent + cloudSync.overlay → 合并后的生效 content（视图只读 content，不用改）。
    func recomputeContent() {
        guard let base = baseContent else {
            content = nil
            AutoFreqStore.shared.update(content: nil)
            return
        }
        let overlay = cloudSync.overlay
        let deletedChapterIds = Set(overlay.beisongDeletedChapterIds)
        var mergedChapters = base.beisong.chapters
            .filter { !deletedChapterIds.contains($0.id) }
            .map { chapter in
                CloudSyncStore.mergedBeisongChapter(base: chapter, overlayChapter: overlay.beisongChapters[chapter.id])
            }
        // v2.7.0：云端新增的章节拼在末尾（目录里按 part 分组显示）。
        mergedChapters += overlay.beisongAddedChapters.map {
            CloudSyncStore.cloudOnlyChapter(overlayChapter: $0)
        }
        let mergedTiyu = CloudSyncStore.mergedTiyu(base: base.tiyu, overlay: overlay)
        content = StudyContent(
            revision: base.revision, schemaVersion: base.schemaVersion, updatedAt: base.updatedAt,
            beisong: BeisongData(parts: base.beisong.parts, chapters: mergedChapters),
            tiyu: mergedTiyu, figures: base.figures, mindmapUnits: base.mindmapUnits
        )
        // autoFreq 知识点归属按生效内容判定，内容一变就重算聚合（见 AutoFreq.swift）。
        AutoFreqStore.shared.update(content: content)
    }

    // MARK: 本地加载（缓存优先，内置快照兜底；只解索引）

    func loadLocal() {
        loadState = .loading
        let start = Date()
        let cachedData = try? Data(contentsOf: cacheURL)
        let bundledData = Self.bundledContentURL()
            .flatMap { try? Data(contentsOf: $0) }
        let cachedIndex = cachedData.flatMap { Self.decodeIndex($0) }
        let bundledIndex = bundledData.flatMap { Self.decodeIndex($0) }
        // 缓存和包内快照谁新用谁：以前只认缓存，装了新版 App（包内更新）
        // 也会被旧缓存钉死在旧内容上（v2.4.8 真机：分点重排 revision 6 看不到，
        // 设备缓存里还是 revision 4）。包内更新时用包内的，并同步进缓存。
        // 懒解析后这里比对的是索引 revision，语义不变。
        if let cachedIndex, let bundledIndex, let cachedData, let bundledData {
            if bundledIndex.revision > cachedIndex.revision {
                adoptIndex(bundledIndex, data: bundledData)
                try? bundledData.write(to: cacheURL, options: .atomic)
            } else {
                adoptIndex(cachedIndex, data: cachedData)
            }
            finishIndexLoad(start: start)
            return
        }
        if let cachedIndex, let cachedData {
            adoptIndex(cachedIndex, data: cachedData)
            finishIndexLoad(start: start)
            return
        }
        if let bundledIndex, let bundledData {
            adoptIndex(bundledIndex, data: bundledData)
            finishIndexLoad(start: start)
            return
        }
        // 索引都解不出来时退回旧路径全量解码兜底（数据格式异常时不至于白屏）。
        let cached = cachedData.flatMap { try? JSONDecoder().decode(StudyContent.self, from: $0) }
        let bundled = bundledData.flatMap { try? JSONDecoder().decode(StudyContent.self, from: $0) }
        if let cached, let bundled {
            baseContent = bundled.revision > cached.revision ? bundled : cached
        } else {
            baseContent = cached ?? bundled
        }
        if baseContent != nil {
            isFullContentLoaded = true
            recomputeContent()
            loadState = .ready
            AppLog.event(.content, "indexFallbackFullDecode revision=\(revision)")
            return
        }
        loadState = .failed
        AppLog.error(.content, "localLoadFailed noDecodableContent")
    }

    private func adoptIndex(_ index: ContentIndex, data: Data) {
        baseContent = index.skeletonContent
        pendingFullData = data
        isFullContentLoaded = false
        sourceDataBytes = data.count
        indexDecodedBytes = index.encodedByteCount
        indexObjectCount = index.objectCount
        recomputeContent()
    }

    private func finishIndexLoad(start: Date) {
        loadState = .ready
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        AppLog.event(.content,
                     "indexLoaded revision=\(revision) indexBytes=\(indexDecodedBytes) indexObjects=\(indexObjectCount) sourceBytes=\(sourceDataBytes) elapsedMs=\(ms)")
    }

    /// 首次进入需要正文的 Tab/章节时物化完整内容（只发生一次，不在启动路径）。
    /// 同步解码约 5.3MB：调用点都在用户点进章节/页面的导航动作上，解码完
    /// `content` 整体替换，正在显示的目录会原地刷新成完整数据。
    func ensureFullContent() {
        guard !isFullContentLoaded else { return }
        guard let data = pendingFullData else {
            isFullContentLoaded = true
            return
        }
        let start = Date()
        guard let full = try? JSONDecoder().decode(StudyContent.self, from: data) else {
            // 物化失败保留索引骨架继续可用（目录/计数不受影响），下次进入再重试。
            AppLog.error(.content, "materializeFailed revision=\(revision)")
            return
        }
        baseContent = full
        pendingFullData = nil
        isFullContentLoaded = true
        recomputeContent()
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        AppLog.event(.content, "materialized revision=\(full.revision) sourceBytes=\(data.count) elapsedMs=\(ms)")
    }

    /// 内置快照：同步组资源的包内位置有两种可能（Resources 子目录或包根目录），都试；
    /// 实在找不到就枚举包内找 content.json。
    static func bundledContentURL() -> URL? {
        if let url = Bundle.main.url(forResource: "content", withExtension: "json", subdirectory: "Resources") {
            return url
        }
        if let url = Bundle.main.url(forResource: "content", withExtension: "json") {
            return url
        }
        guard let resourceURL = Bundle.main.resourceURL else { return nil }
        let enumerator = FileManager.default.enumerator(at: resourceURL, includingPropertiesForKeys: nil)
        while let file = enumerator?.nextObject() as? URL {
            if file.lastPathComponent == "content.json" { return file }
        }
        return nil
    }

    private static func decodeIndex(_ data: Data) -> ContentIndex? {
        try? JSONDecoder().decode(ContentIndex.self, from: data)
    }

    // MARK: 远端检查与更新

    /// 启动时静默查一次；我的页手动查。
    func checkForUpdate(applyIfAvailable: Bool = false) async {
        guard updateState != .checking else { return }
        updateState = .checking
        do {
            // 先只解索引比 revision（远端 5.3MB 不必为比版本全量解码）。
            let (remoteIndex, data) = try await fetchRemoteIndex()
            guard remoteIndex.revision > revision else {
                updateState = .upToDate
                AppLog.event(.sync, "contentUpdateCheck upToDate revision=\(revision)")
                return
            }
            if applyIfAvailable {
                // P1-5 兜底：下载到的 content 必须先完整解码成功才允许落盘替换；
                // 解码失败时保留现行内容、不写 cache/prev，updateState 报失败。
                guard let decoded = try? JSONDecoder().decode(StudyContent.self, from: data) else {
                    updateState = .failed("内容更新校验失败，已保留现行内容")
                    AppLog.error(.sync, "contentUpdateDecodeFailed remoteRevision=\(remoteIndex.revision) keptRevision=\(revision)")
                    return
                }
                do {
                    try apply(data: data, decoded: decoded)
                    updateState = .applied(revision: decoded.revision)
                    AppLog.event(.sync, "contentUpdateApplied revision=\(decoded.revision)")
                } catch {
                    updateState = .failed("内容更新保存失败，已保留现行内容")
                    AppLog.error(.sync, "contentUpdateApplyFailed remoteRevision=\(decoded.revision)")
                }
            } else {
                updateState = .available(revision: remoteIndex.revision)
            }
        } catch {
            updateState = .failed("内容更新检查失败，请连上网再试")
            AppLog.error(.sync, "contentUpdateCheckFailed")
        }
    }

    /// 我的页「下载内容更新」：拉远端并应用。
    func applyUpdate() async {
        await checkForUpdate(applyIfAvailable: true)
    }

    /// 回滚到上一版（更新后内容有问题时用）。
    func rollback() {
        guard let data = try? Data(contentsOf: prevURL),
              let decoded = try? JSONDecoder().decode(StudyContent.self, from: data) else { return }
        try? fileManager.removeItem(at: cacheURL)
        try? data.write(to: cacheURL, options: .atomic)
        baseContent = decoded
        pendingFullData = nil
        isFullContentLoaded = true
        recomputeContent()
        updateState = .idle
        AppLog.event(.sync, "contentRollback revision=\(decoded.revision)")
    }

    // MARK: 内部

    private func fetchRemoteIndex() async throws -> (ContentIndex, Data) {
        var comps = URLComponents(url: Self.remoteURL, resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970)))]
        let url = comps.url!
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        guard let index = Self.decodeIndex(data) else {
            throw URLError(.cannotParseResponse)
        }
        return (index, data)
    }

    private func apply(data: Data, decoded: StudyContent) throws {
        // 先把现行版留成上一版，再原子替换
        if fileManager.fileExists(atPath: cacheURL.path) {
            try? fileManager.removeItem(at: prevURL)
            try fileManager.copyItem(at: cacheURL, to: prevURL)
        }
        try data.write(to: cacheURL, options: .atomic)
        baseContent = decoded
        pendingFullData = nil
        isFullContentLoaded = true
        recomputeContent()
    }

    // MARK: 查找

    func beisongChapter(id: String) -> BeisongChapter? {
        content?.beisong.chapters.first { $0.id == id }
    }

    func beisongCard(id: String) -> BeisongCard? {
        content?.beisongCard(id: id)
    }

    func tiyuCard(id: String) -> TiyuCard? {
        content?.tiyuCard(id: id)
    }

    func tiyuCards(ids: [String]) -> [TiyuCard] {
        guard let cards = content?.tiyu.cards else { return [] }
        let byId = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
        return ids.compactMap { byId[$0] }
    }

    /// 某小节的全部卡（文件顺序，供详情翻页器用）。
    func tiyuCards(subject: String, subchapter: String) -> [TiyuCard] {
        content?.tiyu.cards.filter { $0.subject == subject && $0.subchapter == subchapter } ?? []
    }

    /// 全部人物（时间线用 sortYear 排序，解析不出的排最后）
    var allFigures: [Figure] {
        let figs = content?.figures.categories.flatMap { $0.figures } ?? []
        return figs.sorted {
            switch ($0.sortYear, $1.sortYear) {
            case let (a?, b?): return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            default: return $0.name < $1.name
            }
        }
    }
}

// MARK: - 按 id 查卡（纯函数，ContentStore 委托此处，单测直调）
///
/// 与原 ContentStore.beisongCard / tiyuCard 逐行一致：教基跨全部章节
/// 按文件顺序找第一张同 id 卡；体育在全量卡里找第一张同 id 卡；
/// 找不到返回 nil，不做模糊匹配。

extension StudyContent {
    func beisongCard(id: String) -> BeisongCard? {
        beisong.chapters.lazy.flatMap { $0.cards }.first { $0.id == id }
    }

    func tiyuCard(id: String) -> TiyuCard? {
        tiyu.cards.first { $0.id == id }
    }
}

// MARK: - P0-2 索引级解码（只解轻量元数据，重字段不进内存）
///
/// 与 content.json 同构的子集：JSONDecoder 对未声明的键（body/detail/mindmap/
/// tree/answer/lines/figures/mindmapUnits 等重字段）直接跳过不物化。
/// Codable 是为了把索引重编码量字节数，给启动量测一个可复现口径。

struct ContentIndex: Codable {
    let revision: Int
    let schemaVersion: Int
    let updatedAt: String
    let beisong: IndexBeisong
    let tiyu: IndexTiyu

    struct IndexBeisong: Codable {
        let parts: [BeisongPart]
        let chapters: [IndexChapter]
    }

    struct IndexChapter: Codable {
        let id: String
        let part: String
        let title: String
        let focus: String
        let exam: String
        let overview: String
        let cards: [IndexBeisongCard]
    }

    struct IndexBeisongCard: Codable {
        let id: String
        let title: String
        let level: Int
        let exam: String
        let webKey: String
    }

    struct IndexTiyu: Codable {
        let subjects: [IndexTiyuSubject]
        let cards: [IndexTiyuCard]
    }

    struct IndexTiyuSubject: Codable {
        let name: String
        let subchapters: [IndexTiyuSubchapter]
    }

    struct IndexTiyuSubchapter: Codable {
        let name: String
        let cardIds: [String]
    }

    struct IndexTiyuCard: Codable {
        let id: String
        let subject: String
        let subchapter: String
        let kind: String
        let type: String
        let title: String
        let stars: Int
        let freq: String
    }

    /// 索引对象数：parts + 章 + 教基卡 + 学科 + 体育卡（子章节计入 subjects 内部，不另计）。
    var objectCount: Int {
        beisong.parts.count + beisong.chapters.count
            + beisong.chapters.reduce(0) { $0 + $1.cards.count }
            + tiyu.subjects.count + tiyu.cards.count
    }

    /// 索引重编码字节数（启动阶段实际物化的数据量口径）。
    var encodedByteCount: Int {
        (try? JSONEncoder().encode(self))?.count ?? 0
    }

    /// 索引骨架内容：结构与完整内容一致，正文/人物/导图为空，
    /// 视图层读 `ContentStore.content` 的方式不变；物化后整体换成完整内容。
    var skeletonContent: StudyContent {
        let chapters = beisong.chapters.map { ch in
            BeisongChapter(
                id: ch.id, part: ch.part, title: ch.title, focus: ch.focus,
                exam: ch.exam, overview: ch.overview, tree: nil,
                cards: ch.cards.map {
                    BeisongCard(id: $0.id, title: $0.title, level: $0.level, exam: $0.exam,
                                body: "", detail: [], webKey: $0.webKey,
                                yihun: nil, koujue: nil, mindmap: nil)
                }
            )
        }
        let tiyuCards = tiyu.cards.map {
            TiyuCard(id: $0.id, subject: $0.subject, subchapter: $0.subchapter,
                     kind: $0.kind, type: $0.type, title: $0.title, answer: "",
                     stars: $0.stars, freq: $0.freq, question: nil, part: nil,
                     bookPage: nil, knowledgePoint: nil, relatedIds: nil, section: nil,
                     qno: nil, statement: nil, correct: nil, explanation: nil,
                     source: nil, warn: nil, mnem: nil, mindmap: nil, lines: nil,
                     pitfalls: nil)
        }
        return StudyContent(
            revision: revision, schemaVersion: schemaVersion, updatedAt: updatedAt,
            beisong: BeisongData(parts: beisong.parts, chapters: chapters),
            tiyu: TiyuData(
                subjects: tiyu.subjects.map {
                    TiyuSubject(name: $0.name, subchapters: $0.subchapters.map {
                        TiyuSubchapter(name: $0.name, cardIds: $0.cardIds)
                    })
                },
                cards: tiyuCards),
            figures: FiguresData(scheme: [], categories: [], schools: nil),
            mindmapUnits: nil
        )
    }
}
