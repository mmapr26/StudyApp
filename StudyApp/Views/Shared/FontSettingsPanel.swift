import SwiftUI

// MARK: - 字体设置（v2.13.x 新增，用户点名要）
//
// 入口只有一个样子：一个「Aa」小按钮，点开一个小面板——
// 里面只有两样东西：界面字号 5 档（全 App 统一：原生 appFont、系统控件
// dynamicTypeSize、Web 模块 pageZoom 同档跟随；与「显示与布局」是同一个
// 设置，都写 DisplaySettings.fontSizeRaw，不存在两套）和一排颜色圆点
// （DisplaySettings.TextColorPreset 5 档预设墨色，只管目录/卡片主色）。
// 点任意一项立即生效、面板随即关掉；没有确认按钮、没有多层菜单。
// 教基/体育目录页、卡片页工具栏、「我的 → 显示与布局」都用同一个按钮组件。

struct FontSettingsButton: View {
    @State private var showPanel = false

    var body: some View {
        Button {
            showPanel = true
        } label: {
            Text("Aa")
                .appFont(16, .bold)
        }
        .accessibilityLabel("界面字号设置")
        .accessibilityIdentifier("fontSettings.button")
        .popover(isPresented: $showPanel) {
            FontSettingsPanel()
        }
    }
}

struct FontSettingsPanel: View {
    @EnvironmentObject var display: DisplaySettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 预览：字号与颜色都是当前真实设置，所见即所得
            Text("界面字号预览")
                .appFont(17, .semibold)
                .foregroundColor(display.textColor)
                .accessibilityIdentifier("fontSettings.preview")

            HStack(spacing: 8) {
                Text("界面字号")
                    .appFont(13, .semibold)
                    .foregroundColor(AppTheme.secondaryText)
                ForEach(DisplaySettings.FontSizeOption.allCases, id: \.self) { opt in
                    sizePill(opt)
                }
            }

            HStack(spacing: 10) {
                Text("颜色")
                    .appFont(13, .semibold)
                    .foregroundColor(AppTheme.secondaryText)
                ForEach(DisplaySettings.TextColorPreset.allCases, id: \.self) { preset in
                    colorDot(preset)
                }
                Spacer()
            }

            Text("颜色只作用于目录与卡片主色")
                .appFont(12, .medium)
                .foregroundColor(AppTheme.secondaryText)
                .accessibilityIdentifier("fontSettings.colorNote")
        }
        .padding(16)
        .frame(maxWidth: 360)
        // iPhone 上 popover 会变成 sheet：钉住小高度，还是一个小面板
        .presentationDetents([.height(238)])
    }

    private func sizePill(_ opt: DisplaySettings.FontSizeOption) -> some View {
        let selected = display.fontSize == opt
        return Button {
            display.fontSizeRaw = opt.rawValue
            closeSoon()
        } label: {
            Text(opt.shortLabel)
                .appFont(13, .semibold)
                .foregroundColor(selected ? .white : AppTheme.blue)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(selected ? AppTheme.blue : AppTheme.noteBackground)
                .cornerRadius(14)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("界面字号\(opt.label)")
        .accessibilityIdentifier("fontSettings.size.\(opt.rawValue)")
    }

    private func colorDot(_ preset: DisplaySettings.TextColorPreset) -> some View {
        let selected = display.textColorPreset == preset
        return Button {
            display.textColorRaw = preset.rawValue
            closeSoon()
        } label: {
            Circle()
                .fill(preset.color)
                .frame(width: 30, height: 30)
                .overlay(
                    Circle().stroke(AppTheme.blue, lineWidth: selected ? 2.5 : 0)
                        .padding(-3)
                )
                .overlay(
                    Circle().stroke(AppTheme.divider, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("字体颜色\(preset.label)")
        .accessibilityIdentifier("fontSettings.color.\(preset.rawValue)")
    }

    /// 点完即生效、即关：留 0.15 秒让选中态闪一下再关。
    private func closeSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            dismiss()
        }
    }
}
