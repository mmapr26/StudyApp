import SwiftUI

// MARK: - 星级徽标（和网页同款：★★★ 红底 / ★★ 蓝底 / ★ 白底黑字）

struct StarBadge: View {
    /// 显示的星数（1–3）；0 不显示
    let stars: Int

    var body: some View {
        if stars > 0 {
            Text(String(repeating: "★", count: min(3, max(1, stars))))
                .appFont(12, .bold)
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
                                .appFontSerif(15, .semibold)
                        }
                        if let examples = point.examples, !examples.isEmpty {
                            ForEach(examples.indices, id: \.self) { ei in
                                let eg = examples[ei]
                                Text("例：" + eg)
                                    .appFontSerif(14, .semibold)
                                    .foregroundColor(AppTheme.deepSecondaryText)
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
                            .appFontSerif(15, .semibold)
                    }
                    ForEach(line.examples.indices, id: \.self) { ei in
                        let eg = line.examples[ei]
                        Text("例：" + eg)
                            .appFontSerif(14, .semibold)
                            .foregroundColor(AppTheme.deepSecondaryText)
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
                        .appFontSerif(14, .semibold)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(AppTheme.warnBackground)
            .cornerRadius(10)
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
                .appFontSerif(15, .semibold)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppTheme.noteBackground)
        .cornerRadius(10)
    }
}

// MARK: - 搜索结果组行（浏览器同款）
///
/// 主行点进最佳出现的那张卡（直接进详情）；同一题在多个章节出现时，
/// 下面挂一排章节标签，点哪个跳哪个。
/// 行里不用 NavigationLink，全部走按钮 + 调用方的选择态，避免一行里两个链接互相抢点。

struct SearchHitGroupRow: View {
    @EnvironmentObject var display: DisplaySettings
    let group: SearchHitGroup
    let chipLabel: (SearchHit) -> String
    let onSelect: (SearchHit) -> Void
    /// 卡片对比入口（搜索结果同样可加入对比篮）；nil = 不显示。
    var compareRef: CompareItemRef? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // 徽标与导航按钮并列独立：整行容器会吞徽标 identifier
            // （教基 CI 三轮实测）。
            HStack(spacing: 6) {
                StarBadge(stars: group.best.stars)
                AutoFreqKnowledgeBadge(knowledgeId: group.best.autoFreqKey,
                                       accessibilityId: "autofreq.knowledge.\(group.best.cardId)",
                                       jumpTitle: group.best.title)
                Spacer()
                if let compareRef {
                    CompareToggleButton(ref: compareRef)
                }
            }
            Button { onSelect(group.best) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.best.title)
                        .appFont(15, .semibold)
                        .foregroundColor(display.textColor)
                        .multilineTextAlignment(.leading)
                    Text(group.best.subtitle)
                        .appFont(12, .medium)
                        .foregroundColor(AppTheme.secondaryText)
                    if !group.best.snippet.isEmpty {
                        Text(group.best.snippet)
                            .appFont(13, .medium)
                            .foregroundColor(AppTheme.secondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("search.hit.\(group.best.cardId)")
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
        .directoryRow()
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
                    .accessibilityIdentifier("portrait.image")
            } else {
                ZStack {
                    AppTheme.noteBackground
                    Text(String(name.prefix(1)))
                        .font(.system(size: (size * 0.42).rounded(), weight: .bold))
                        .foregroundColor(AppTheme.blue)
                        .accessibilityIdentifier("portrait.placeholder")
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

    /// 候选文件名：原名 + 纯数字编号名（053-巴甫洛夫.jpg → 053.jpg）。
    ///
    /// v2.13.1 根因修复：包内肖像自本版起只用 ASCII 数字名（053.jpg）。
    /// IPA 本质是 zip，旧中文名条目在 zip 里是「UTF-8 字节但无 UTF-8 标志位」，
    /// 侧载安装的解压环节按 CP437 等传统编码解释就会落盘成乱码名——文件在包里、
    /// 数量也对，但按正确名一个都找不到（v2.13.0 真机实锤：模拟器/Xcode 直装
    /// 不走 zip 解压所以一切正常，真机侧载则 137 张全灭、只剩首字占位）。
    /// ASCII 名在任何编码解释下字节不变，从根上免疫；这里再按编号派生候选名，
    /// 是为了让已发布的旧内容值（img/053-巴甫洛夫.jpg）也能命中新文件名。
    private static func candidateNames(for fileName: String) -> [String] {
        var names = [fileName]
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        let digits = base.prefix { $0.isNumber }
        if !digits.isEmpty {
            let ascii = "\(digits).\(ext)"
            if ascii != fileName { names.append(ascii) }
        }
        return names
    }

    /// 包内定位肖像文件：逐个候选名试 Portraits 子目录 -> 包根目录，最后枚举兜底。
    private static func locate(fileName: String) -> URL? {
        let candidates = candidateNames(for: fileName)
        for name in candidates {
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            if let u = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Portraits") {
                return u
            }
            if let u = Bundle.main.url(forResource: base, withExtension: ext) {
                return u
            }
        }
        if let resourceURL = Bundle.main.resourceURL {
            let wanted = Set(candidates)
            let enumerator = FileManager.default.enumerator(at: resourceURL, includingPropertiesForKeys: nil)
            while let file = enumerator?.nextObject() as? URL {
                if wanted.contains(file.lastPathComponent) { return file }
            }
        }
        return nil
    }

    /// 按显示尺寸等比裁成缩略图（和界面上的 scaledToFill 裁法一致，不拉伸）。
    private static func decode(fileName: String, pixelSize: CGFloat) -> UIImage? {
        guard let u = locate(fileName: fileName),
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
