import SwiftUI

/// v2.6.0：体育思维导图 55 单元（中匠未来《天津版体育学科思维导图-55单元》）。
/// 独立入口（学科体育目录「思维导图」区），不并入 21 学科。
/// 单元详情 = 章首卡四件套（核心考点 / 匠心小贴士 / 易混易错 / 流程链）+ 层级导图树
/// （结构化大纲式：逐级缩进、可折叠；节点保留真题出处标注）。
/// 55 单元 → 现有学科对应表（《整合报告》第一阶段对应表，2026-12-04）。
/// 单元主体按书中体系归属一个学科；第 23 单元含奥林匹克时政、第 55 单元为
/// 教案与教学过程设计，各双挂一个学科。体育概论、体育游戏无对应单元。
enum MindmapUnitIndex {
    static let subjectsByUnit: [Int: [String]] = {
        var m: [Int: [String]] = [:]
        func put(_ range: ClosedRange<Int>, _ subject: String) {
            for u in range { m[u, default: []].append(subject) }
        }
        put(1...7, "运动解剖学")
        put(8...13, "运动生理学")
        put(14...17, "体育保健学")
        put(18...24, "学校体育学")
        put(25...25, "体育心理学")
        put(26...30, "运动训练学")
        put(31...34, "田径运动")
        put(35...36, "篮球运动")
        put(37...38, "足球运动")
        put(39...40, "排球运动")
        put(41...42, "乒羽运动")
        put(43...45, "体操类运动")
        put(46...47, "武术运动")
        put(48...48, "游泳运动")
        put(49...49, "义务教育阶段课程标准（2022版）")
        put(50...50, "普通高中阶段课程标准（2017版2020年修订）")
        put(51...55, "体育教学论")
        m[23, default: []].append("奥林匹克与其他运动会")
        m[55, default: []].append("教学实践能力")
        return m
    }()

    static func units(for subject: String, in all: [MindmapUnit]) -> [MindmapUnit] {
        all.filter { subjectsByUnit[$0.unit]?.contains(subject) == true }
    }
}

/// 单元行（独立入口列表与学科页共用）。
struct MindmapUnitRow: View {
    let unit: MindmapUnit

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(unit.title)
                .appFont(16, .medium)
                .foregroundColor(Color.primary)
            HStack(spacing: 8) {
                Text(String(repeating: "★", count: max(0, min(3, unit.stars))))
                    .foregroundColor(.orange)
                if !unit.starLabel.isEmpty {
                    Text(unit.starLabel)
                        .foregroundColor(AppTheme.secondaryText)
                }
                Text("真题 \(unit.examStats.questions) 题 · \(unit.examStats.papers) 套 · \(unit.examStats.years)")
                    .foregroundColor(AppTheme.secondaryText)
            }
            .appFont(12)
        }
        .padding(.vertical, 2)
    }
}

struct MindmapUnitsView: View {
    @EnvironmentObject var contentStore: ContentStore

    private var units: [MindmapUnit] { contentStore.content?.mindmapUnits ?? [] }

    /// 按 part 分组，保持数据里的出现顺序。
    private var parts: [(name: String, units: [MindmapUnit])] {
        var result: [(name: String, units: [MindmapUnit])] = []
        for u in units {
            if let idx = result.firstIndex(where: { $0.name == u.part }) {
                result[idx].units.append(u)
            } else {
                result.append((name: u.part, units: [u]))
            }
        }
        return result
    }

    var body: some View {
        List {
            ForEach(parts, id: \.name) { part in
                Section(part.name) {
                    ForEach(part.units) { unit in
                        NavigationLink(destination: MindmapUnitDetailView(unit: unit)) {
                            MindmapUnitRow(unit: unit)
                        }
                    }
                }
            }
        }
        .pageListStyle()
        .appTextColor()
        .navigationTitle("体育思维导图")
        // P0-2 懒解析：导图单元是重数据，进导图列表时才物化完整内容。
        .onAppear { contentStore.ensureFullContent() }
    }
}

struct MindmapUnitDetailView: View {
    let unit: MindmapUnit

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if !unit.headCard.core.isEmpty {
                    headSection(title: "核心考点", icon: "target", items: unit.headCard.core)
                }
                if !unit.headCard.tips.isEmpty {
                    headSection(title: "匠心小贴士", icon: "lightbulb", items: unit.headCard.tips)
                }
                if !unit.headCard.confusables.isEmpty {
                    headSection(title: "易混易错", icon: "exclamationmark.triangle", items: unit.headCard.confusables)
                }
                if !unit.headCard.flow.isEmpty {
                    flowSection
                }
                treeSection
            }
            .appTextColor()
            .padding(16)
        }
        .background(AppTheme.pageBackground)
        .navigationTitle(unit.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(String(repeating: "★", count: max(0, min(3, unit.stars))))
                    .foregroundColor(.orange)
                    .appFont(15, .semibold)
                if !unit.starLabel.isEmpty {
                    Text(unit.starLabel)
                        .appFont(13)
                        .foregroundColor(AppTheme.secondaryText)
                }
                if !unit.pages.isEmpty {
                    Text("原书 \(unit.pages)")
                        .appFont(13)
                        .foregroundColor(AppTheme.secondaryText)
                }
            }
            Text("真题考情：\(unit.examStats.questions) 题 · \(unit.examStats.papers) 套卷 · \(unit.examStats.years)")
                .appFont(13)
                .foregroundColor(AppTheme.secondaryText)
        }
    }

    private func headSection(title: String, icon: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .appFont(16, .semibold)
                .foregroundColor(Color.primary)
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 8) {
                    Text("·")
                        .foregroundColor(AppTheme.secondaryText)
                    Text(item)
                        .appFontSerif(15)
                        .foregroundColor(Color.primary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppTheme.cardBackground)
        .cornerRadius(12)
    }

    private var flowSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("流程链", systemImage: "arrow.right.circle")
                .appFont(16, .semibold)
                .foregroundColor(Color.primary)
            Text(unit.headCard.flow.joined(separator: " → "))
                .appFontSerif(15)
                .foregroundColor(Color.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppTheme.cardBackground)
        .cornerRadius(12)
    }

    private var treeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("导图结构", systemImage: "list.bullet.indent")
                .appFont(16, .semibold)
                .foregroundColor(Color.primary)
            ForEach(Array(unit.tree.enumerated()), id: \.offset) { _, node in
                MindmapTreeNodeRow(node: node, depth: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppTheme.cardBackground)
        .cornerRadius(12)
    }
}

/// 导图树节点行：缩进 + 可折叠；真题出处（examRefs）以橙色小签呈现。
struct MindmapTreeNodeRow: View {
    let node: MindmapTreeNode
    let depth: Int
    @State private var expanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 6) {
                if node.children.isEmpty {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 5))
                        .foregroundColor(AppTheme.secondaryText)
                        .padding(.top, 7)
                } else {
                    Button {
                        expanded.toggle()
                    } label: {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .appFont(12, .semibold)
                            .foregroundColor(AppTheme.secondaryText)
                            .frame(width: 16, height: 20)
                    }
                    .buttonStyle(.plain)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(node.label)
                        .appFontSerif(15, depth == 0 ? .bold : .semibold)
                        .foregroundColor(Color.primary)
                    if let refs = node.examRefs, !refs.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(Array(refs.enumerated()), id: \.offset) { _, ref in
                                Text(ref)
                                    .appFont(12, .medium)
                                    .foregroundColor(.orange)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Color.orange.opacity(0.12))
                                    .cornerRadius(6)
                            }
                        }
                    }
                    if let note = node.note, !note.isEmpty {
                        Text(note)
                            .appFont(12)
                            .foregroundColor(AppTheme.secondaryText)
                    }
                    if let examNote = node.examNote, !examNote.isEmpty {
                        Text(examNote)
                            .appFont(12)
                            .foregroundColor(AppTheme.secondaryText)
                    }
                }
            }
            if expanded {
                ForEach(Array(node.children.enumerated()), id: \.offset) { _, child in
                    MindmapTreeNodeRow(node: child, depth: depth + 1)
                        .padding(.leading, 18)
                }
            }
        }
    }
}
