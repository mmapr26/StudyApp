// 肖像加载回归（v2.13.1）：防「真机侧载后肖像全占位」再次静默回退。
//
// 根因（2026-12-10 定位）：IPA 是 zip，旧肖像名「053-巴甫洛夫.jpg」在 zip 条目里
// 是 UTF-8 字节但无 UTF-8 标志位，侧载安装的解压按 CP437 等传统编码解释后
// 落盘成乱码名——文件在包里、计数核对也过，但 PortraitLoader 按名查找全部落空。
// 模拟器/Xcode 直装不走 zip 解压，所以 CI 一直绿、真机全灭。
//
// 本组测试在 App 宿主进程里验三件事：
// 1. 包内全部 jpg 文件名必须是纯 ASCII（乱码在任何解压编码下都不可能发生）；
// 2. PortraitLoader 对抽样人物（含已发布旧内容值「img/053-巴甫洛夫.jpg」与
//    新内容值「img/053.jpg」两种写法）都能解出图；
// 3. 内置 content.json 里全部 137 位有图人物的 portrait 值都能被 Loader 命中。
import XCTest
@testable import Study

final class PortraitLoadingTests: XCTestCase {

    /// 包内全部 jpg 的相对路径（递归，含 AnatomyModule/exercise-images 等子目录）。
    private func bundleJpgRelativePaths() -> [String] {
        guard let resourceURL = Bundle.main.resourceURL,
              let en = FileManager.default.enumerator(at: resourceURL, includingPropertiesForKeys: nil)
        else { return [] }
        var paths: [String] = []
        while let f = en.nextObject() as? URL {
            if f.pathExtension.lowercased() == "jpg" {
                paths.append(f.path.replacingOccurrences(of: resourceURL.path + "/", with: ""))
            }
        }
        return paths
    }

    func testBundledPortraitFileNamesAreASCII() {
        let paths = bundleJpgRelativePaths()
        // 不变式一（v2.13.1 乱码根因守则，范围扩到包内全部 jpg）：任何 jpg 的
        // 路径都不许带非 ASCII 字符——解剖模块示范图（exercise-images）自
        // v2.13.2 起同包，同样受侧载解压编码影响，一并守住。
        let nonASCII = paths.filter { !$0.allSatisfy { $0.isASCII } }
        XCTAssertTrue(nonASCII.isEmpty,
                      "包内 jpg 路径必须纯 ASCII（防侧载解压乱码），违规：\(nonASCII.prefix(5))")
        // 不变式二：肖像本体 137 张。肖像经同步组平铺在包根、名为纯数字
        // NNN.jpg；示范图在 AnatomyModule/ 子目录里，不计入肖像数。
        let portraits = paths.filter {
            !$0.contains("/") && $0.dropLast(4).allSatisfy { $0.isNumber }
        }
        XCTAssertEqual(portraits.count, 137, "包内肖像应为 137 张，实际 \(portraits.count)")
    }

    private func loadImage(_ portrait: String) -> UIImage? {
        let exp = expectation(description: "load \(portrait)")
        var result: UIImage?
        PortraitLoader.load(portrait: portrait, pixelSize: 264) { img in
            result = img
            exp.fulfill()
        }
        wait(for: [exp], timeout: 10)
        return result
    }

    func testPortraitLoaderResolvesSampleFigures() {
        // 巴甫洛夫 / 桑代克 / 华生：旧内容值（带中文名）与新内容值（纯数字）都要命中
        for portrait in ["img/053-巴甫洛夫.jpg", "img/053.jpg",
                         "img/076-桑代克.jpg", "img/076.jpg",
                         "img/083-华生.jpg", "img/083.jpg",
                         "img/094-托尔曼.jpg", "img/133-斯金纳.jpg"] {
            XCTAssertNotNil(loadImage(portrait), "肖像没解出来：\(portrait)")
        }
    }

    func testPortraitLoaderResolvesEveryFigureInBundledContent() throws {
        // 直接枚举包内 content.json（与 ContentStore.bundledContentURL 同口径的兜底找法）
        let resourceURL = try XCTUnwrap(Bundle.main.resourceURL)
        let en = FileManager.default.enumerator(at: resourceURL, includingPropertiesForKeys: nil)
        var contentURL: URL?
        while let f = en?.nextObject() as? URL {
            if f.lastPathComponent == "content.json" { contentURL = f; break }
        }
        let url = try XCTUnwrap(contentURL, "包内找不到 content.json")
        let content = try JSONDecoder().decode(StudyContent.self, from: Data(contentsOf: url))
        let portraits = content.figures.categories.flatMap { $0.figures }.compactMap { $0.portrait }
        XCTAssertEqual(portraits.count, 137, "内置内容里有图人物应为 137 位，实际 \(portraits.count)")

        var missing: [String] = []
        for portrait in portraits where loadImage(portrait) == nil {
            missing.append(portrait)
        }
        XCTAssertTrue(missing.isEmpty, "以下肖像在包里命中不了：\(missing.prefix(10))")
    }
}
