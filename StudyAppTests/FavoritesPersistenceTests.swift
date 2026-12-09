// 口径出处：StudyApp/Stores/QuizFavoritesFile.swift（原 QuizStore 收藏逻辑下沉）——
// 收藏是题目 id 的 Set<String>；落盘格式为排序后的 [String] JSON 数组
// （favorites.json）；增删为 toggle（有则删、无则加）；文件缺失/损坏读回 nil、
// 调用方保持空收藏。落盘测试一律用临时目录注入路径，不碰真实 Documents。
import XCTest
@testable import StudyApp

final class FavoritesPersistenceTests: XCTestCase {

    // MARK: 增删（toggle）

    func testToggleAddsThenRemoves() {
        var ids: Set<String> = []
        ids = QuizFavoritesFile.toggled(ids, questionId: "q1")
        XCTAssertEqual(ids, ["q1"])
        ids = QuizFavoritesFile.toggled(ids, questionId: "q2")
        XCTAssertEqual(ids, ["q1", "q2"])
        ids = QuizFavoritesFile.toggled(ids, questionId: "q1")
        XCTAssertEqual(ids, ["q2"])
        ids = QuizFavoritesFile.toggled(ids, questionId: "q2")
        XCTAssertTrue(ids.isEmpty)
    }

    func testToggleDoesNotMutateInput() {
        let original: Set<String> = ["q1"]
        _ = QuizFavoritesFile.toggled(original, questionId: "q2")
        XCTAssertEqual(original, ["q1"])
    }

    // MARK: 编解码

    func testEncodeIsSortedAndDeterministic() throws {
        let ids: Set<String> = ["q-c", "q-a", "q-b"]
        let data1 = try QuizFavoritesFile.encode(ids)
        let data2 = try QuizFavoritesFile.encode(ids)
        XCTAssertEqual(data1, data2, "同一集合两次编码字节必须一致")
        let raw = try JSONDecoder().decode([String].self, from: data1)
        XCTAssertEqual(raw, ["q-a", "q-b", "q-c"], "落盘数组按 id 排序")
    }

    func testCodecRoundTrip() throws {
        for ids: Set<String> in [[], ["only"], ["b", "a", "c"]] {
            let data = try QuizFavoritesFile.encode(ids)
            XCTAssertEqual(QuizFavoritesFile.decode(data), ids)
        }
    }

    func testDecodeCorruptDataReturnsNil() {
        XCTAssertNil(QuizFavoritesFile.decode(Data("not json".utf8)))
        XCTAssertNil(QuizFavoritesFile.decode(Data("{\"a\":1}".utf8)))
        XCTAssertNil(QuizFavoritesFile.decode(Data()))
    }

    // MARK: 落盘读回（临时目录）

    func testSaveAndLoadRoundTripInTempDirectory() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("favorites-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // 嵌套路径：父目录不存在时 save 应先建目录
        let url = dir.appendingPathComponent("quiz/favorites.json")
        XCTAssertNil(QuizFavoritesFile.load(from: url), "文件不存在时读回 nil")

        try QuizFavoritesFile.save(ids: ["q2", "q1"], to: url)
        XCTAssertEqual(QuizFavoritesFile.load(from: url), ["q1", "q2"])

        // 覆盖写：新集合完全替换旧集合
        try QuizFavoritesFile.save(ids: ["q9"], to: url)
        XCTAssertEqual(QuizFavoritesFile.load(from: url), ["q9"])

        // 空收藏也能落盘读回（空集，不是 nil）
        try QuizFavoritesFile.save(ids: [], to: url)
        XCTAssertEqual(QuizFavoritesFile.load(from: url), [])
    }

    func testLoadCorruptFileReturnsNil() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("favorites-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("favorites.json")
        try Data("garbage".utf8).write(to: url)
        XCTAssertNil(QuizFavoritesFile.load(from: url))
    }
}
