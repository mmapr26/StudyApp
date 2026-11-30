import SwiftUI

// MARK: - 星级徽标（和网页同款：★★★ 红底 / ★★ 蓝底 / ★ 白底黑字）

struct StarBadge: View {
    /// 显示的星数（1–3）；0 不显示
    let stars: Int

    var body: some View {
        if stars > 0 {
            Text(String(repeating: "★", count: min(3, max(1, stars))))
                .font(.system(size: 11, weight: .bold))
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
                .font(.system(size: 22))
                .foregroundColor(checked ? AppTheme.blue : AppTheme.secondaryText)
        }
        .buttonStyle(.borderless)
    }
}

// MARK: - 思维导图式答案（总括 + 分层分点；内容一字不漏）

struct MindmapSectionsView: View {
    let block: MindmapBlock
    /// 自测时隐藏正文，只留标题
    let hidden: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !block.branches.isEmpty {
                Text(block.branches.joined(separator: " · "))
                    .font(.system(size: 13, weight: .semibold))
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
                        .font(.system(size: 16, weight: .bold))
                    ForEach(section.points.indices, id: \.self) { pi in
                        let point = section.points[pi]
                        HStack(alignment: .top, spacing: 6) {
                            if !point.label.isEmpty {
                                Text(point.label)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(AppTheme.blue)
                            }
                            if hidden {
                                Text("••••••")
                                    .font(.system(size: 14))
                                    .foregroundColor(AppTheme.secondaryText)
                            } else {
                                Text(point.text)
                                    .font(.system(size: 14))
                            }
                        }
                        if !hidden, let examples = point.examples, !examples.isEmpty {
                            ForEach(examples.indices, id: \.self) { ei in
                                let eg = examples[ei]
                                Text("例：" + eg)
                                    .font(.system(size: 13))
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
    let hidden: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(lines.indices, id: \.self) { li in
                let line = lines[li]
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 6) {
                        Text("•")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(AppTheme.blue)
                        if hidden {
                            Text("••••••")
                                .font(.system(size: 14))
                                .foregroundColor(AppTheme.secondaryText)
                        } else {
                            Text(line.text)
                                .font(.system(size: 14))
                        }
                    }
                    if !hidden {
                        ForEach(line.examples.indices, id: \.self) { ei in
                            let eg = line.examples[ei]
                            Text("例：" + eg)
                                .font(.system(size: 13))
                                .foregroundColor(AppTheme.secondaryText)
                                .padding(.leading, 14)
                        }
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
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.orange)
                ForEach(pitfalls.indices, id: \.self) { pi in
                    Text("• " + pitfalls[pi])
                        .font(.system(size: 13))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(AppTheme.warnBackground)
            .cornerRadius(10)
        }
    }
}

// MARK: - 人物肖像（有图显示图，无图显示首字占位，绝不编图）

struct PortraitImage: View {
    let name: String
    let portrait: String?
    let size: CGFloat

    var body: some View {
        Group {
            if let image = PortraitLoader.image(for: portrait) {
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
    }
}

enum PortraitLoader {
    /// 包内找肖像：Portraits 子目录 -> 包根目录 -> 枚举包内；都找不到返回 nil。
    static func image(for portrait: String?) -> UIImage? {
        guard let portrait else { return nil }
        let fileName = (portrait as NSString).lastPathComponent
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        if let url = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Portraits"),
           let data = try? Data(contentsOf: url), let img = UIImage(data: data) {
            return img
        }
        if let url = Bundle.main.url(forResource: base, withExtension: ext),
           let data = try? Data(contentsOf: url), let img = UIImage(data: data) {
            return img
        }
        guard let resourceURL = Bundle.main.resourceURL else { return nil }
        let enumerator = FileManager.default.enumerator(at: resourceURL, includingPropertiesForKeys: nil)
        while let file = enumerator?.nextObject() as? URL {
            if file.lastPathComponent == fileName,
               let data = try? Data(contentsOf: file), let img = UIImage(data: data) {
                return img
            }
        }
        return nil
    }
}
