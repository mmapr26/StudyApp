// 卡片对比：篮子上限/持久化/换位换卡、分节提取与对位并集、已保存对比
// （自动名/改名/删除/恢复）单测。口径出处：StudyApp/Stores/CompareBasket.swift。
import XCTest
@testable import Study

@MainActor
final class CompareTests: XCTestCase {

    private let basketKey = "compare.basket.v1"
    private let savedKey = "compare.saved.v1"
    private let modeKey = "compare.layoutMode"

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: basketKey)
        UserDefaults.standard.removeObject(forKey: savedKey)
        UserDefaults.standard.removeObject(forKey: modeKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: basketKey)
        UserDefaults.standard.removeObject(forKey: savedKey)
        UserDefaults.standard.removeObject(forKey: modeKey)
        super.tearDown()
    }

    private func ref(_ id: String, title: String? = nil, kind: CompareItemKind = .beisong) -> CompareItemRef {
        CompareItemRef(kind: kind, cardId: id, title: title ?? id, stars: 3)
    }

    private func beisongCard(id: String = "bs-1", body: String = "正文内容", detail: [String] = ["分点一", "分点二"],
                             koujue: String? = "口诀一") -> BeisongCard {
        BeisongCard(id: id, title: "卡\(id)", level: 3, exam: "", body: body, detail: detail,
                    webKey: id, yihun: nil, koujue: koujue, mindmap: nil)
    }

    private func tiyuCard(id: String = "zg-1", kind: String = "zg", answer: String = "答案正文",
                          pitfalls: [String]? = ["易错一"]) -> TiyuCard {
        TiyuCard(id: id, subject: "运动生理学", subchapter: "第一章", kind: kind, type: "简答题",
                 title: "题\(id)", answer: answer, stars: 3, freq: "", question: nil, part: nil,
                 bookPage: nil, knowledgePoint: nil, relatedIds: nil, section: nil, qno: nil,
                 statement: nil, correct: nil, explanation: nil, source: nil, warn: nil,
                 mnem: nil, mindmap: nil, lines: nil, pitfalls: pitfalls)
    }

    private func figure(name: String, points: [String] = ["观点一"], keywords: [String] = ["关键词一"],
                        notes: [String] = []) -> Figure {
        Figure(name: name, years: "1859—1952", sortYear: 1859, country: "美国", school: "机能主义",
               subcategory: "教育家", identity: "教育家、哲学家", points: points, keywords: keywords,
               examAngles: [], answerPhrases: [], notes: notes, alsoIn: [],
               alsoSchool: nil, importance: "★★★", portrait: nil)
    }

    // MARK: 篮子增删与上限（6 张；第 7 张被拒并计数提示）

    func testToggleAddAndRemove() {
        let basket = CompareBasketStore()
        XCTAssertTrue(basket.toggle(ref("a")))
        XCTAssertTrue(basket.contains(ref("a")))
        XCTAssertFalse(basket.toggle(ref("a")))
        XCTAssertTrue(basket.refs.isEmpty)
    }

    func testCapAtSixRejectsSeventh() {
        let basket = CompareBasketStore()
        for i in 1...6 {
            XCTAssertTrue(basket.toggle(ref("c\(i)")), "第 \(i) 张应能加入")
        }
        XCTAssertEqual(basket.refs.count, 6)
        XCTAssertFalse(basket.toggle(ref("c7")), "第 7 张必须被拒")
        XCTAssertEqual(basket.refs.count, 6)
        XCTAssertEqual(basket.fullNoticeCount, 1)
        // 满篮时点已在篮子里的卡仍可移出（toggle 语义优先于上限）
        XCTAssertFalse(basket.toggle(ref("c1")))
        XCTAssertEqual(basket.refs.count, 5)
        XCTAssertEqual(basket.fullNoticeCount, 1)
    }

    func testBasketPersistenceRoundTrip() {
        let basket = CompareBasketStore()
        basket.toggle(ref("a", title: "杜威", kind: .figure))
        basket.toggle(ref("b", title: "赫尔巴特", kind: .figure))
        let reloaded = CompareBasketStore()
        XCTAssertEqual(reloaded.refs.map { $0.title }, ["杜威", "赫尔巴特"])
        reloaded.clear()
        XCTAssertTrue(CompareBasketStore().refs.isEmpty)
    }

    func testMoveAndReplace() {
        let basket = CompareBasketStore()
        basket.toggle(ref("a")); basket.toggle(ref("b")); basket.toggle(ref("c"))
        basket.move(from: 0, to: 2)
        XCTAssertEqual(basket.refs.map { $0.cardId }, ["b", "c", "a"])
        basket.replace(at: 1, with: ref("x", title: "新卡"))
        XCTAssertEqual(basket.refs.map { $0.cardId }, ["b", "x", "a"])
        // 换成已在篮子别处的卡会被拒绝（防重复）
        basket.replace(at: 0, with: ref("a"))
        XCTAssertEqual(basket.refs.map { $0.cardId }, ["b", "x", "a"])
    }

    // MARK: 分节提取与对位并集

    func testFigureSectionsExtraction() {
        let content = compareContent(figure: figure(name: "杜威"))
        XCTAssertEqual(content.title, "杜威")
        XCTAssertEqual(content.stars, 3)
        XCTAssertEqual(content.sections.map { $0.heading }, ["简介", "主要观点", "关键词"])
        XCTAssertEqual(content.lines(for: "主要观点"), ["观点一"])
        XCTAssertNil(content.lines(for: "注意点"), "没有的分节必须返回 nil（对比页显示「无此项」）")
    }

    func testBeisongPlainCardSections() {
        let content = compareContent(beisong: beisongCard(), overrides: nil)
        XCTAssertEqual(content.sections.map { $0.heading }, ["正文", "口诀"])
        XCTAssertEqual(content.lines(for: "正文"), ["分点一", "分点二", "正文内容"])
    }

    func testTiyuCardSections() {
        let content = compareContent(tiyu: tiyuCard(), overrides: nil)
        XCTAssertEqual(content.sections.map { $0.heading }, ["答案", "易错点"])
        XCTAssertEqual(content.lines(for: "答案"), ["答案正文"])
    }

    func testAlignedHeadingsUnionInFirstAppearanceOrder() {
        let a = compareContent(figure: figure(name: "甲", points: ["p"], keywords: [], notes: ["n"]))
        // 甲：简介 / 主要观点 / 注意点（无关键词）
        let b = compareContent(figure: figure(name: "乙"))
        // 乙：简介 / 主要观点 / 关键词
        let headings = compareAlignedHeadings([a, b])
        XCTAssertEqual(headings, ["简介", "主要观点", "注意点", "关键词"])
        XCTAssertNil(a.lines(for: "关键词"))
        XCTAssertNil(b.lines(for: "注意点"))
    }

    // MARK: 已保存对比

    func testAutoName() {
        XCTAssertEqual(SavedCompareStore.autoName(for: [ref("杜威", kind: .figure), ref("赫尔巴特", kind: .figure)]),
                       "杜威 × 赫尔巴特")
        let four = (1...4).map { ref("卡\($0)") }
        XCTAssertEqual(SavedCompareStore.autoName(for: four), "卡1 × 卡2 等 4 张")
    }

    func testSavedCompareSaveRenameDeleteAndPersistence() {
        let store = SavedCompareStore()
        store.save(name: "", refs: [ref("杜威", kind: .figure), ref("赫尔巴特", kind: .figure)], modeRaw: "grid")
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items[0].name, "杜威 × 赫尔巴特", "空名时落自动名")
        XCTAssertEqual(store.items[0].modeRaw, "grid")
        let id = store.items[0].id
        store.rename(id: id, name: "教育家对比")
        XCTAssertEqual(store.items[0].name, "教育家对比")
        // 持久化：新 store 实例能读回
        XCTAssertEqual(SavedCompareStore().items.first?.name, "教育家对比")
        store.delete(id: id)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertTrue(SavedCompareStore().items.isEmpty)
    }

    func testRestoreReplacesBasketSetsModeAndRequestsOpen() {
        let basket = CompareBasketStore()
        basket.toggle(ref("old"))
        let saved = [ref("杜威", kind: .figure), ref("赫尔巴特", kind: .figure)]
        basket.restore(refs: saved, modeRaw: "grid")
        XCTAssertEqual(basket.refs.map { $0.cardId }, ["杜威", "赫尔巴特"])
        XCTAssertEqual(UserDefaults.standard.string(forKey: modeKey), "grid")
        XCTAssertEqual(basket.openRequestCount, 1)
    }
}
