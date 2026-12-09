// 口径出处：StudyApp/Stores/ContentStore.swift 的 ContentIndex（P0-2 懒解析）
// 与 StudyContent 按 id 查卡——启动只解索引级字段（id/标题/星级/webKey 等），
// skeletonContent 正文（教基 body、体育 answer）为空、人物/导图为空，计数与
// 全量一致；完整 StudyContent 解码后正文物化，按 id 跨章节查第一张同 id 卡、
// 查不到返回 nil。fixture 是仓库真实 content.json（revision 7）的裁剪样本：
// 教基第 1 章前 2 卡 + 体育首学科首小节前 2 卡 + 全部 4 个 parts，共 9.3KB。
import XCTest
@testable import StudyApp

final class ContentIndexTests: XCTestCase {

    private func fixtureData() throws -> Data {
        let bundle = Bundle(for: ContentIndexTests.self)
        let url = bundle.url(forResource: "content-sample", withExtension: "json", subdirectory: "Fixtures")
            ?? bundle.url(forResource: "content-sample", withExtension: "json")
        let unwrapped = try XCTUnwrap(url, "测试 bundle 里找不到 content-sample.json fixture")
        return try Data(contentsOf: unwrapped)
    }

    func testIndexDecodesLightweightFieldsAndCounts() throws {
        let data = try fixtureData()
        let index = try JSONDecoder().decode(ContentIndex.self, from: data)
        XCTAssertEqual(index.revision, 7)
        XCTAssertEqual(index.schemaVersion, 1)
        // 对象数口径：parts(4) + 章(1) + 教基卡(2) + 学科(1) + 体育卡(2)
        XCTAssertEqual(index.objectCount, 10)
        XCTAssertEqual(index.beisong.chapters.count, 1)
        XCTAssertEqual(index.beisong.chapters[0].cards.map(\.id), ["bs-ch-edu-1-001", "bs-ch-edu-1-002"])
        XCTAssertEqual(index.tiyu.cards.map(\.id), ["zg-1", "zg-2"])
        // 索引重编码应显著小于样本全量（重字段不进索引）
        XCTAssertGreaterThan(index.encodedByteCount, 0)
        XCTAssertLessThan(index.encodedByteCount, data.count)
    }

    func testSkeletonKeepsStructureButEmptiesBodies() throws {
        let index = try JSONDecoder().decode(ContentIndex.self, from: fixtureData())
        let skeleton = index.skeletonContent
        XCTAssertEqual(skeleton.revision, index.revision)
        XCTAssertEqual(skeleton.beisong.chapters.count, 1)
        let cards = skeleton.beisong.chapters[0].cards
        XCTAssertEqual(cards.count, 2)
        XCTAssertEqual(cards[0].title, "教育的本质与属性")
        XCTAssertEqual(cards[0].level, 3)
        XCTAssertTrue(cards.allSatisfy { $0.body.isEmpty }, "骨架卡正文必须为空（未物化）")
        XCTAssertTrue(skeleton.tiyu.cards.allSatisfy { $0.answer.isEmpty })
        XCTAssertTrue(skeleton.figures.categories.isEmpty, "骨架不带人物")
        XCTAssertNil(skeleton.mindmapUnits)
        // 索引骨架按 id 仍查得到卡（目录/计数/跳转先行），只是正文为空
        XCTAssertEqual(skeleton.beisongCard(id: "bs-ch-edu-1-002")?.id, "bs-ch-edu-1-002")
        XCTAssertEqual(skeleton.tiyuCard(id: "zg-1")?.title, "人体的标准解剖学姿势")
    }

    func testFullDecodeMaterializesBodiesAndLookupById() throws {
        let content = try JSONDecoder().decode(StudyContent.self, from: fixtureData())
        let card = try XCTUnwrap(content.beisongCard(id: "bs-ch-edu-1-001"))
        XCTAssertEqual(card.title, "教育的本质与属性")
        XCTAssertFalse(card.body.isEmpty, "物化后正文应为真实内容")
        XCTAssertFalse(card.detail.isEmpty)
        // 索引与全量的 webKey 必须一致（autoFreq 知识点键）
        let index = try JSONDecoder().decode(ContentIndex.self, from: fixtureData())
        XCTAssertEqual(index.beisong.chapters[0].cards[0].webKey, card.webKey)

        let tiyu = try XCTUnwrap(content.tiyuCard(id: "zg-1"))
        XCTAssertEqual(tiyu.title, "人体的标准解剖学姿势")
        XCTAssertFalse(tiyu.answer.isEmpty)
        XCTAssertEqual(tiyu.subject, "运动解剖学")
    }

    func testLookupMissingIdReturnsNil() throws {
        let content = try JSONDecoder().decode(StudyContent.self, from: fixtureData())
        XCTAssertNil(content.beisongCard(id: "no-such-card"))
        XCTAssertNil(content.tiyuCard(id: "no-such-card"))
        XCTAssertNil(content.beisongCard(id: ""))
    }
}
