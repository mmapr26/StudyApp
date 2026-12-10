// 临时诊断（fix/portrait-diag 分支）：定位真机肖像全占位的原因。
// 在 App 宿主进程里直接探 Bundle 查找与 PortraitLoader 解码链，
// 结论打进测试日志（PORTRAIT-DIAG 前缀），定位后删除本文件。
import XCTest
@testable import Study

final class PortraitDiagnosticsTests: XCTestCase {

    private func diag(_ s: String) { print("PORTRAIT-DIAG \(s)") }

    func testPortraitPipelineDiagnostics() {
        let fileName = "053-巴甫洛夫.jpg"
        let base = "053-巴甫洛夫"

        diag("bundlePath=\(Bundle.main.bundlePath)")
        diag("resourceURL=\(String(describing: Bundle.main.resourceURL))")

        let u1 = Bundle.main.url(forResource: base, withExtension: "jpg")
        diag("url(forResource:base,jpg)=\(String(describing: u1))")
        let u2 = Bundle.main.url(forResource: base, withExtension: "jpg", subdirectory: "Portraits")
        diag("url(forResource:base,jpg,subdir:Portraits)=\(String(describing: u2))")
        let u3 = Bundle.main.url(forResource: fileName, withExtension: nil)
        diag("url(forResource:fileName,nil)=\(String(describing: u3))")

        // 枚举包内全部文件：jpg 数量、目标文件是否存在、样本名
        var jpgNames: [String] = []
        var total = 0
        var foundURL: URL?
        if let resourceURL = Bundle.main.resourceURL,
           let en = FileManager.default.enumerator(at: resourceURL, includingPropertiesForKeys: nil) {
            while let f = en.nextObject() as? URL {
                total += 1
                if f.pathExtension.lowercased() == "jpg" {
                    jpgNames.append(f.lastPathComponent)
                    if f.lastPathComponent == fileName { foundURL = f }
                }
            }
        }
        diag("枚举总数=\(total) jpg数=\(jpgNames.count) 目标在枚举中=\(foundURL != nil)")
        diag("jpg样本=\(jpgNames.prefix(5).joined(separator: ","))")

        // 直接按枚举到的 URL 读数据解码
        if let fu = foundURL {
            let data = try? Data(contentsOf: fu)
            diag("枚举URL读数据 bytes=\(data?.count ?? -1) UIImage=\(data.flatMap { UIImage(data: $0) } != nil)")
        }

        // 走 PortraitLoader 全链（与界面同一入口）
        let exp = expectation(description: "PortraitLoader.load")
        var loaded: UIImage?
        PortraitLoader.load(portrait: "img/\(fileName)", pixelSize: 264) { img in
            loaded = img
            exp.fulfill()
        }
        wait(for: [exp], timeout: 10)
        diag("PortraitLoader.load 结果 image=\(loaded != nil) size=\(String(describing: loaded?.size))")
        XCTAssertNotNil(loaded, "PortraitLoader 没能解出巴甫洛夫肖像（见上方 PORTRAIT-DIAG 行定位断裂点）")
    }
}
