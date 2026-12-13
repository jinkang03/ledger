import PhotosUI
import SwiftUI

public struct ThemeStudioView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.dismiss) private var dismiss

    public var showDoneButton: Bool = false
    @State private var pickedPhoto: PhotosPickerItem?

    public init(showDoneButton: Bool = false) {
        self.showDoneButton = showDoneButton
    }

    private var effectiveScheme: ColorScheme {
        appState.themeConfig.appearance.colorScheme ?? systemColorScheme
    }

    public var body: some View {
        @Bindable var state = appState

        List {
            // Live Theme & Readability Preview
            Section {
                livePreviewCanvas
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } header: {
                Text("实时效果预览")
            }

            // Appearance Mode
            Section("外观模式") {
                Picker("外观模式", selection: $state.themeConfig.appearance) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            }

            // 5 Curated Themes (A / B / C / D / E)
            Section("选择软件主题") {
                ForEach(AppThemeStyle.allCases) { style in
                    let isSelected = state.themeConfig.style == style
                    Button {
                        Haptics.selection()
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                            state.themeConfig.style = style
                        }
                    } label: {
                        HStack(spacing: 14) {
                            // Swatch Preview Pill
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: style.previewSwatch,
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 46, height: 46)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                                )

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(style.code)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(style.accentColor)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(style.accentColor.opacity(0.14), in: Capsule())
                                    Text(style.title)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                }
                                Text(style.summary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }

                            Spacer(minLength: 8)

                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isSelected ? style.accentColor : Color.secondary.opacity(0.4))
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Theme B Dedicated Controls: Custom Wallpaper + Built-in Presets + Readability Sliders
            if state.themeConfig.style == .frostedWallpaper {
                let hasCustomWallpaper = state.themeConfig.hasCustomWallpaper
                Section {
                    PhotosPicker(selection: $pickedPhoto, matching: .images) {
                        Label(
                            hasCustomWallpaper ? "更换相册自定义背景" : "从相册选择自定义背景",
                            systemImage: "photo.on.rectangle.angled"
                        )
                        .fontWeight(.semibold)
                    }

                    if state.themeConfig.hasCustomWallpaper {
                        Button(role: .destructive) {
                            state.clearCustomWallpaper()
                        } label: {
                            Label("移除自定义图片（改用内置风景）", systemImage: "trash")
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("内置风景渐变背景")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            ForEach(BuiltinWallpaperPreset.allCases) { preset in
                                let active = !state.themeConfig.hasCustomWallpaper && state.themeConfig.builtinWallpaper == preset
                                Button {
                                    Haptics.selection()
                                    state.themeConfig.hasCustomWallpaper = false
                                    state.themeConfig.builtinWallpaper = preset
                                } label: {
                                    VStack(spacing: 4) {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(LinearGradient(colors: preset.previewColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                            .frame(height: 44)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .strokeBorder(active ? Color.accentColor : Color.clear, lineWidth: 2.5)
                                            )
                                        Text(preset.title)
                                            .font(.caption2.weight(active ? .bold : .regular))
                                            .foregroundStyle(active ? Color.accentColor : .secondary)
                                    }
                                }
                                .buttonStyle(.plain)
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("主题 B · 自定义背景图片")
                }

                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("背景模糊度")
                            Spacer()
                            Text("\(Int(state.themeConfig.wallpaperBlur)) pt").monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        Slider(value: $state.themeConfig.wallpaperBlur, in: 0...30, step: 1)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("背景柔化遮罩")
                            Spacer()
                            Text("\(Int((state.themeConfig.wallpaperDim * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        Slider(value: $state.themeConfig.wallpaperDim, in: 0...0.65, step: 0.05)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("卡片磨砂遮罩（保证数字清晰）")
                            Spacer()
                            Text("\(Int((state.themeConfig.cardOpacity * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        Slider(value: $state.themeConfig.cardOpacity, in: 0.45...0.92, step: 0.03)
                    }

                    Button("恢复推荐可读性参数") {
                        Haptics.selection()
                        state.themeConfig.wallpaperBlur = 14
                        state.themeConfig.wallpaperDim = 0.22
                        state.themeConfig.cardOpacity = 0.68
                    }
                } header: {
                    Text("磨砂通透度与可读性精调")
                } footer: {
                    Text("若所选照片色彩较丰富，可适当提高「卡片磨砂遮罩」与「背景模糊度」，兼顾透视美感与数字一眼可读。")
                }
            }
        }
        .navigationTitle("主题与外观")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    appState.setCustomWallpaper(data: data)
                }
                pickedPhoto = nil
            }
        }
        .toolbar {
            if showDoneButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private var livePreviewCanvas: some View {
        ZStack {
            ThemeBackdropView(
                config: appState.themeConfig,
                customImage: appState.customWallpaperImage,
                colorScheme: effectiveScheme,
                reduceTransparency: false
            )

            VStack(spacing: 12) {
                ThemeCardSurface(
                    config: appState.themeConfig,
                    colorScheme: effectiveScheme,
                    padding: 16,
                    moodTint: AppTheme.incomeColor
                ) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("本月结余预览")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text("¥12,480")
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AppTheme.incomeColor)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("收入 ¥18,600")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.incomeColor)
                            Text("支出 ¥6,120")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.expenseColor)
                        }
                    }
                }

                ThemeCardSurface(
                    config: appState.themeConfig,
                    colorScheme: effectiveScheme,
                    padding: 12
                ) {
                    HStack(spacing: 10) {
                        ZStack {
                            Circle().fill(Color(hex: "#ff9500").opacity(0.18)).frame(width: 34, height: 34)
                            Image(systemName: "fork.knife").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(hex: "#ff9500"))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("餐饮").font(.subheadline.weight(.semibold))
                            Text("生活卡 · 午餐").font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("−¥38.5")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.expenseColor)
                    }
                }
            }
            .padding(16)
        }
        .frame(height: 215)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .environment(\.colorScheme, effectiveScheme)
    }
}
