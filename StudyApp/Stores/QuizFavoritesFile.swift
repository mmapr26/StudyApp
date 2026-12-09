import Foundation

// MARK: - 收藏持久化（纯编解码 + 文件落盘，可注入路径）
//
// 口径出处：原 QuizStore 的收藏三处逻辑逐行下沉，行为不变——
// - 收藏集合是题目 id 的 Set<String>，与作答记录相互独立；
// - 落盘格式是「排序后的 [String] JSON 数组」写 quiz/favorites.json
//   （JSONEncoder sortedKeys + iso8601，与 records.json 同一套编码器口径；
//   对 [String] 而言实际产物就是排序数组，解码端读回再转 Set）；
// - 文件不存在 / 内容损坏时 load 返回 nil，调用方保持空收藏，不崩不编造。
// 单测用临时目录注入路径验证落盘读回，不碰真实 Documents（见
// StudyAppTests/FavoritesPersistenceTests.swift）。

enum QuizFavoritesFile {
    /// 增删切换：已收藏则移除、未收藏则加入（原 toggleFavorite 的集合部分）。
    static func toggled(_ ids: Set<String>, questionId: String) -> Set<String> {
        var copy = ids
        if copy.contains(questionId) {
            copy.remove(questionId)
        } else {
            copy.insert(questionId)
        }
        return copy
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    /// 编码：排序后编码，保证同一集合落盘字节确定。
    static func encode(_ ids: Set<String>) throws -> Data {
        try encoder.encode(ids.sorted())
    }

    /// 解码：格式不对返回 nil（与原 `try? decode` 失败即保持空集合同口径）。
    static func decode(_ data: Data) -> Set<String>? {
        guard let loaded = try? decoder.decode([String].self, from: data) else { return nil }
        return Set(loaded)
    }

    /// 落盘：父目录不存在先建（等价原 ensureQuizDirectory 对 favorites 的作用），原子写。
    static func save(ids: Set<String>, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encode(ids).write(to: url, options: .atomic)
    }

    /// 读回：文件缺失或损坏返回 nil。
    static func load(from url: URL) -> Set<String>? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }
}
