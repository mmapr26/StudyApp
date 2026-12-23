// v2.13.11 自由笔记式 3D 医学模型：卡片深链映射单测。
// 口径：只对运动解剖/运动生理卡给入口；具体结构优先于大类；
// 深链 JS/嵌入 URL 携带结构查询与剥离档（0皮肤…5X光）。
import XCTest
@testable import Study

final class Atlas3DTests: XCTestCase {

    func testHeartChamberBeatsGenericHeart() {
        let link = AtlasCardLink.link(subject: "运动生理学", title: "右心室射血过程",
                                      subchapter: "血液循环", knowledgePoint: nil)
        XCTAssertEqual(link?.structureQuery, "cavity of right ventricle")
        XCTAssertEqual(link?.displayName, "右心室")
        XCTAssertEqual(link?.peelLevel, 3)
    }

    func testPhysiologyHeartRateMapsToHeart() {
        let link = AtlasCardLink.link(subject: "运动生理学", title: "心率与心输出量",
                                      subchapter: "血液循环", knowledgePoint: "心率")
        XCTAssertEqual(link?.structureQuery, "heart")
    }

    func testAnatomyMuscleAndBonePeelLevels() {
        let muscle = AtlasCardLink.link(subject: "运动解剖学", title: "股四头肌的起止点",
                                        subchapter: "肌肉", knowledgePoint: nil)
        XCTAssertEqual(muscle?.peelLevel, 1)
        let bone = AtlasCardLink.link(subject: "运动解剖学", title: "股骨的形态",
                                      subchapter: "骨", knowledgePoint: nil)
        XCTAssertEqual(bone?.structureQuery, "femur")
        XCTAssertEqual(bone?.peelLevel, 4)
    }

    func testNonAnatomySubjectGetsNoEntry() {
        XCTAssertNil(AtlasCardLink.link(subject: "体育心理学", title: "心脏与情绪",
                                        subchapter: "心理", knowledgePoint: nil))
        XCTAssertNil(AtlasCardLink.link(subject: "运动训练学", title: "心率监控",
                                        subchapter: "负荷", knowledgePoint: nil))
    }

    func testUnmappedAnatomyCardGetsNoEntry() {
        XCTAssertNil(AtlasCardLink.link(subject: "运动解剖学", title: "绪论与学习方法",
                                        subchapter: "绪论", knowledgePoint: nil))
    }

    func testDeepLinkJavaScriptAndEmbedURL() {
        let link = AtlasDeepLink(structureQuery: "cavity of right ventricle",
                                 displayName: "右心室", peelLevel: 3)
        XCTAssertTrue(link.javaScript.contains("__atlas3dFocus('cavity of right ventricle', 3)"))
        let url = link.embedURL.absoluteString
        XCTAssertTrue(url.hasPrefix("atlasapp://app/index.html?"))
        XCTAssertTrue(url.contains("embed=1"))
        XCTAssertTrue(url.contains("peel=3"))
        XCTAssertTrue(url.contains("focus=cavity%20of%20right%20ventricle"))
    }
}
