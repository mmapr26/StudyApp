import Combine
import Foundation

// MARK: - 内容源（content.json）
///
/// 数据层：内容只换 JSON，不用重编代码。
/// - 内置快照：StudyApp/Resources/content.json（首装离线也能全量背，不是示例内容）
/// - 远端：https://mmapr26.github.io/study-app/content.json（Actions 每次发版一起发布）
/// - 拉取：带 cache-buster；revision 变大才下载；校验通过才替换；
///   替换前把旧版留成 content-prev.json 回滚；失败静默，继续用本地版。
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
    private var baseContent: StudyContent?
    private var cancellables = Set<AnyCancellable>()

    private let fileManager = FileManager.default

    var documentsURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    var cacheURL: URL { documentsURL.appendingPathComponent("content.json") }
    var prevURL: URL { documentsURL.appendingPathComponent("content-prev.json") }

    var revision: Int { content?.revision ?? 0 }
    var updatedAt: String { content?.updatedAt ?? "" }

    /// 总数以 content.json 实际卡数为准（编辑器新增/删除后会变，不写死）；
    /// 内容还没加载出来时为 0（App 启动即同步加载内置快照，正常不会走到这里）。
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

    // MARK: 本地加载（缓存优先，内置快照兜底）

    func loadLocal() {
        loadState = .loading
        let cached = (try? Data(contentsOf: cacheURL))
            .flatMap { try? JSONDecoder().decode(StudyContent.self, from: $0) }
        let bundledData = Self.bundledContentURL()
            .flatMap { try? Data(contentsOf: $0) }
        let bundled = bundledData
            .flatMap { try? JSONDecoder().decode(StudyContent.self, from: $0) }
        // 缓存和包内快照谁新用谁：以前只认缓存，装了新版 App（包内更新）
        // 也会被旧缓存钉死在旧内容上（v2.4.8 真机：分点重排 revision 6 看不到，
        // 设备缓存里还是 revision 4）。包内更新时用包内的，并同步进缓存。
        if let cached, let bundled {
            if bundled.revision > cached.revision {
                baseContent = bundled
                if let data = bundledData {
                    try? data.write(to: cacheURL, options: .atomic)
                }
            } else {
                baseContent = cached
            }
            recomputeContent()
            loadState = .ready
            return
        }
        if let cached {
            baseContent = cached
            recomputeContent()
            loadState = .ready
            return
        }
        if let bundled {
            baseContent = bundled
            recomputeContent()
            loadState = .ready
            return
        }
        loadState = .failed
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

    // MARK: 远端检查与更新

    /// 启动时静默查一次；我的页手动查。
    func checkForUpdate(applyIfAvailable: Bool = false) async {
        guard updateState != .checking else { return }
        updateState = .checking
        do {
            let (remote, data) = try await fetchRemote()
            guard remote.revision > revision else {
                updateState = .upToDate
                return
            }
            if applyIfAvailable {
                try apply(data: data, decoded: remote)
                updateState = .applied(revision: remote.revision)
            } else {
                updateState = .available(revision: remote.revision)
            }
        } catch {
            updateState = .failed("内容更新检查失败，请连上网再试")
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
        recomputeContent()
        updateState = .idle
    }

    // MARK: 内部

    private func fetchRemote() async throws -> (StudyContent, Data) {
        var comps = URLComponents(url: Self.remoteURL, resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970)))]
        let url = comps.url!
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoded = try JSONDecoder().decode(StudyContent.self, from: data)
        return (decoded, data)
    }

    private func apply(data: Data, decoded: StudyContent) throws {
        // 先把现行版留成上一版，再原子替换
        if fileManager.fileExists(atPath: cacheURL.path) {
            try? fileManager.removeItem(at: prevURL)
            try fileManager.copyItem(at: cacheURL, to: prevURL)
        }
        try data.write(to: cacheURL, options: .atomic)
        baseContent = decoded
        recomputeContent()
    }

    // MARK: 查找

    func beisongChapter(id: String) -> BeisongChapter? {
        content?.beisong.chapters.first { $0.id == id }
    }

    func beisongCard(id: String) -> BeisongCard? {
        content?.beisong.chapters.lazy.flatMap { $0.cards }.first { $0.id == id }
    }

    func tiyuCard(id: String) -> TiyuCard? {
        content?.tiyu.cards.first { $0.id == id }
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
