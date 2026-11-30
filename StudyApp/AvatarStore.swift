import SwiftUI
import UIKit

/// 头像：存在 App 沙盒 Documents/avatar.jpg，删 App 才丢；换头像即时生效，下次打开还在。
@MainActor
final class AvatarStore: ObservableObject {
    static let fileName = "avatar.jpg"

    @Published private(set) var image: UIImage?

    var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Self.fileName)
    }

    init() {
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let img = UIImage(data: data) else { return }
        image = img
    }

    func save(_ img: UIImage) {
        let scaled = img.scaled(to: 512)
        guard let data = scaled.jpegData(compressionQuality: 0.85) else { return }
        try? data.write(to: fileURL, options: .atomic)
        image = scaled
    }
}

private extension UIImage {
    /// 等比缩到最长边 maxDimension（头像没必要存原图，省空间）
    func scaled(to maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return self }
        let scale = maxDimension / longest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            self.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
