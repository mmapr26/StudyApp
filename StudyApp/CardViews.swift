import SwiftUI

// MARK: - 星级徽标（和网页同款：★★★ 红底 / ★★ 蓝底 / ★ 白底黑字）

struct StarBadge: View {
    /// 显示的星数（1–3）；0 不显示
    let stars: Int

    var body: some View {
        if stars > 0 {
            Text(String(repeating: "★", count: min(3, max(1, stars))))
                .appFont(11, .bold)
                .foregroundColor(stars >= 3 ? .white : (stars == 2 ? .white : AppTheme.star1Text))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(stars >= 3 ? AppTheme.star3Background : (stars == 2 ? AppTheme.star2Background : AppTheme.star1Background))
                .cornerRadius(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(stars == 1 ? AppTheme.divider : Color.clear, lineWidth: 1)
                )
        }
    }
}

// MARK: - 勾选按钮

struct CheckButton: View {
    let checked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                .appFont(22)
                .foregroundColor(checked ? AppTheme.blue : AppTheme.secondaryText)
        }
        .buttonStyle(.borderless)
    }
}

// MARK: - 思维导图式答案（总括 + 分层分点；内容一字不漏）

struct MindmapSectionsView: View {
    let block: MindmapBlock

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !block.branches.isEmpty {
                Text(block.branches.joined(separator: " · "))
                    .appFont(13, .semibold)
                    .foregroundColor(AppTheme.blue)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(AppTheme.noteBackground)
                    .cornerRadius(8)
            }
            ForEach(block.sections.indices, id: \.self) { si in
                let section = block.sections[si]
                VStack(alignment: .leading, spacing: 8) {
                    Text(section.heading)
                        .appFont(16, .bold)
                    ForEach(section.points.indices, id: \.self) { pi in
                        let point = section.points[pi]
                        HStack(alignment: .top, spacing: 6) {
                            if !point.label.isEmpty {
                                Text(point.label)
                                    .appFont(14, .semibold)
                                    .foregroundColor(AppTheme.blue)
                            }
                            Text(point.text)
                                .appFont(14, .medium)
                        }
                        if let examples = point.examples, !examples.isEmpty {
                            ForEach(examples.indices, id: \.self) { ei in
                                let eg = examples[ei]
                                Text("例：" + eg)
                                    .appFont(13)
                                    .foregroundColor(AppTheme.secondaryText)
                                    .padding(.leading, 12)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 普通答案分条（例子跟在分点下面）

struct AnswerLinesView: View {
    let lines: [AnswerLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(lines.indices, id: \.self) { li in
                let line = lines[li]
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 6) {
                        Text("•")
                            .appFont(14, .bold)
                            .foregroundColor(AppTheme.blue)
                        Text(line.text)
                            .appFont(14, .medium)
                    }
                    ForEach(line.examples.indices, id: \.self) { ei in
                        let eg = line.examples[ei]
                        Text("例：" + eg)
                            .appFont(13)
                            .foregroundColor(AppTheme.secondaryText)
                            .padding(.leading, 14)
                    }
                }
            }
        }
    }
}

// MARK: - 易错点（单独放卡片下方）

struct PitfallsView: View {
    let pitfalls: [String]

    var body: some View {
        if !pitfalls.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("⚠ 易错点")
                    .appFont(14, .bold)
                    .foregroundColor(.orange)
                ForEach(pitfalls.indices, id: \.self) { pi in
                    Text("• " + pitfalls[pi])
                        .appFont(13)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(AppTheme.warnBackground)
            .cornerRadius(10)
        }
    }
}

// MARK: - 收起状态只显示总括 + 口诀（和浏览器同款；分节标题属于展开内容，不放这里）

struct CollapsedMindmapView: View {
    let block: MindmapBlock
    let koujue: String?
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !block.branches.isEmpty {
                Text(block.branches.joined(separator: " · "))
                    .appFont(13, .semibold)
                    .foregroundColor(AppTheme.blue)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(AppTheme.noteBackground)
                    .cornerRadius(8)
            }
            if let koujue, !koujue.isEmpty {
                NoteBlock(title: "口诀", text: koujue)
            }
            Button("展开全文") { toggle() }
                .appFont(14, .semibold)
                .foregroundColor(AppTheme.blue)
        }
    }
}

// MARK: - 口诀 / 易混提示块（蓝底小卡）

struct NoteBlock: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .appFont(14, .bold)
                .foregroundColor(AppTheme.blue)
            Text(text)
                .appFont(14, .medium)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppTheme.noteBackground)
        .cornerRadius(10)
    }
}

// MARK: - 自测遮住块（按浏览器：整块正文隐藏，只留标题；点一下显示答案）

struct MaskedPlaceholder: View {
    let onReveal: () -> Void

    var body: some View {
        Button(action: onReveal) {
            VStack(alignment: .leading, spacing: 8) {
                Text("••••••••••")
                    .appFont(15)
                    .foregroundColor(AppTheme.secondaryText)
                Text("已遮住 · 点一下显示答案")
                    .appFont(13)
                    .foregroundColor(AppTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(AppTheme.noteBackground)
            .cornerRadius(10)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 搜索结果组行（浏览器同款）
///
/// 主行点进最佳出现的那张卡（直接进详情）；同一题在多个章节出现时，
/// 下面挂一排章节标签，点哪个跳哪个。
/// 行里不用 NavigationLink，全部走按钮 + 调用方的选择态，避免一行里两个链接互相抢点。

struct SearchHitGroupRow: View {
    let group: SearchHitGroup
    let chipLabel: (SearchHit) -> String
    let onSelect: (SearchHit) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: { onSelect(group.best) }) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        StarBadge(stars: group.best.stars)
                        Text(group.best.title)
                            .appFont(15, .semibold)
                    }
                    Text(group.best.subtitle)
                        .appFont(12)
                        .foregroundColor(AppTheme.secondaryText)
                    if !group.best.snippet.isEmpty {
                        Text(group.best.snippet)
                            .appFont(13)
                            .foregroundColor(AppTheme.secondaryText)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if group.occurrences.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(group.occurrences) { occ in
                            Button(action: { onSelect(occ) }) {
                                Text(chipLabel(occ))
                                    .appFont(12, .semibold)
                                    .foregroundColor(AppTheme.blue)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(AppTheme.noteBackground)
                                    .cornerRadius(8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 人物肖像（有图显示图，无图显示首字占位，绝不编图）
///
/// v2.1.0：先读缓存（主线程只取缓存、不读文件），未命中才后台解码；
/// 解码按显示尺寸裁成缩略图再缓存，列表滚动不再反复解原图（帧率关键）。
/// 加载中的一瞬间先显示首字占位，图一到就换上。

struct PortraitImage: View {
    let name: String
    let portrait: String?
    let size: CGFloat
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    AppTheme.noteBackground
                    Text(String(name.prefix(1)))
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundColor(AppTheme.blue)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .onAppear { load() }
        .onChange(of: portrait) { _ in load() }
    }

    private func load() {
        let pixelSize = size * UIScreen.main.scale
        if let cached = PortraitLoader.cachedImage(for: portrait, pixelSize: pixelSize) {
            image = cached
            return
        }
        PortraitLoader.load(portrait: portrait, pixelSize: pixelSize) { img in
            image = img
        }
    }
}

enum PortraitLoader {
    private static let cache = NSCache<NSString, UIImage>()
    private static var missing = Set<String>()
    private static let lock = NSLock()
    private static let queue = DispatchQueue(label: "study.portrait.decode", qos: .userInitiated)

    private static func cacheKey(fileName: String, pixelSize: CGFloat) -> NSString {
        "\(fileName)@\(Int(pixelSize))" as NSString
    }

    /// 同步取缓存（主线程调用，绝不读文件、不解码）。
    static func cachedImage(for portrait: String?, pixelSize: CGFloat) -> UIImage? {
        guard let portrait else { return nil }
        let fileName = (portrait as NSString).lastPathComponent
        return cache.object(forKey: cacheKey(fileName: fileName, pixelSize: pixelSize))
    }

    /// 未命中时后台解码并缓存；完成回调在主线程。找不到图的记下来，不再重复找。
    static func load(portrait: String?, pixelSize: CGFloat, completion: @escaping (UIImage?) -> Void) {
        guard let portrait else { completion(nil); return }
        let fileName = (portrait as NSString).lastPathComponent
        if let img = cache.object(forKey: cacheKey(fileName: fileName, pixelSize: pixelSize)) {
            completion(img)
            return
        }
        lock.lock()
        let isMissing = missing.contains(fileName)
        lock.unlock()
        if isMissing {
            completion(nil)
            return
        }
        queue.async {
            guard let img = decode(fileName: fileName, pixelSize: pixelSize) else {
                lock.lock()
                missing.insert(fileName)
                lock.unlock()
                DispatchQueue.main.async { completion(nil) }
                return
            }
            cache.setObject(img, forKey: cacheKey(fileName: fileName, pixelSize: pixelSize))
            DispatchQueue.main.async { completion(img) }
        }
    }

    /// 包内找肖像：Portraits 子目录 -> 包根目录 -> 枚举包内（兜底，只在首次缺失时跑一次）。
    /// 按显示尺寸等比裁成缩略图（和界面上的 scaledToFill 裁法一致，不拉伸）。
    private static func decode(fileName: String, pixelSize: CGFloat) -> UIImage? {
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var url: URL?
        if let u = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Portraits") {
            url = u
        } else if let u = Bundle.main.url(forResource: base, withExtension: ext) {
            url = u
        } else if let resourceURL = Bundle.main.resourceURL {
            let enumerator = FileManager.default.enumerator(at: resourceURL, includingPropertiesForKeys: nil)
            while let file = enumerator?.nextObject() as? URL {
                if file.lastPathComponent == fileName { url = file; break }
            }
        }
        guard let u = url,
              let data = try? Data(contentsOf: u),
              let img = UIImage(data: data) else { return nil }
        let target = CGSize(width: pixelSize, height: pixelSize)
        let scale = max(target.width / img.size.width, target.height / img.size.height)
        let drawSize = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let origin = CGPoint(x: (target.width - drawSize.width) / 2,
                             y: (target.height - drawSize.height) / 2)
        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { _ in img.draw(in: CGRect(origin: origin, size: drawSize)) }
    }
}
