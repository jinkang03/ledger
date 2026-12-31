import AppKit
import SwiftUI

public struct MacThemeStudioView: View {
    @Environment(MacAppState.self) private var appState
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init() {}

    private var effectiveScheme: ColorScheme {
        appState.themeConfig.appearance.colorScheme ?? systemColorScheme
    }

    private var activeAccent: Color {
        appState.accentColor(for: effectiveScheme)
    }

    public var body: some View {
        @Bindable var state = appState
        let themeColumns = [GridItem(.adaptive(minimum: 260), spacing: 14)]

        ScrollView {
            VStack(spacing: 18) {
                // 1. Live Interactive Preview + Appearance Mode
                MacCard(padding: 20) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("实时效果预览").font(.headline)
                                Text("切换主题、外观模式或调节下方磨砂参数时，主窗口与预览区同步生效。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Picker("外观模式", selection: $state.themeConfig.appearance) {
                                ForEach(AppAppearanceMode.allCases) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 248)
                        }

                        livePreviewCanvas
                    }
                }

                // 2. Five Curated Themes (A / B / C / D / E)
                MacCard(padding: 20) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("选择软件主题").font(.headline)
                            Spacer()
                            Button {
                                state.activeSheet = .homeLayout
                            } label: {
                                Label("自定义总览板块顺序", systemImage: "square.grid.2x2")
                            }
                            .adaptiveSecondaryButtonStyle()
                            .controlSize(.small)
                        }

                        LazyVGrid(columns: themeColumns, spacing: 14) {
                            ForEach(AppThemeStyle.allCases) { style in
                                let isSelected = state.themeConfig.style == style
                                let styleTint = style.tint(for: effectiveScheme)
                                Button {
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                        state.themeConfig.style = style
                                    }
                                } label: {
                                    HStack(spacing: 14) {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(
                                                LinearGradient(
                                                    colors: style.previewSwatch,
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                            .frame(width: 48, height: 48)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                                            )

                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Text(style.code)
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(styleTint)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(styleTint.opacity(0.14), in: Capsule())
                                                Text(style.title)
                                                    .font(.subheadline.weight(.bold))
                                                    .foregroundStyle(.primary)
                                            }
                                            Text(style.summary)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }

                                        Spacer(minLength: 4)

                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(isSelected ? styleTint : Color.secondary.opacity(0.35))
                                    }
                                    .padding(12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(isSelected ? styleTint.opacity(0.10) : Color.primary.opacity(0.035))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(isSelected ? styleTint : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 0.75)
                                    )
                                    .macHoverHighlight(cornerRadius: 14)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // 3. Theme B Custom Wallpaper + Readability Controls
                if state.themeConfig.style == .frostedWallpaper {
                    HStack(alignment: .top, spacing: 18) {
                        MacCard(padding: 20) {
                            VStack(alignment: .leading, spacing: 14) {
                                Label("主题 B · 自定义背景图片", systemImage: "photo.on.rectangle.angled")
                                    .font(.headline)

                                Text("从本地选择任意照片作为背景，系统会自动压缩缓存并叠加高斯模糊与磨砂卡片遮罩，保持清晰美观。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                HStack(spacing: 10) {
                                    Button {
                                        state.pickCustomWallpaperWithPanel()
                                    } label: {
                                        Label(
                                            state.themeConfig.hasCustomWallpaper ? "更换自定义图片…" : "从访达选择自定义背景…",
                                            systemImage: "folder.badge.plus"
                                        )
                                    }
                                    .adaptivePrimaryButtonStyle()

                                    if state.themeConfig.hasCustomWallpaper {
                                        Button("移除图片", role: .destructive) {
                                            do { try state.clearCustomWallpaper() } catch { state.showToast("未能移除原壁纸", isError:true) }
                                        }
                                        .adaptiveSecondaryButtonStyle()
                                    }
                                }

                                Divider()

                                Text("内置风景渐变背景（未选照片时使用）")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)

                                HStack(spacing: 10) {
                                    ForEach(BuiltinWallpaperPreset.allCases) { preset in
                                        let active = !state.themeConfig.hasCustomWallpaper && state.themeConfig.builtinWallpaper == preset
                                        Button {
                                            state.themeConfig.hasCustomWallpaper = false
                                            state.themeConfig.builtinWallpaper = preset
                                        } label: {
                                            VStack(spacing: 5) {
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .fill(LinearGradient(colors: preset.previewColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                                    .frame(height: 46)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                            .strokeBorder(active ? activeAccent : Color.primary.opacity(0.10), lineWidth: active ? 2.2 : 0.75)
                                                    )
                                                Text(preset.title)
                                                    .font(.caption2.weight(active ? .bold : .regular))
                                                    .foregroundStyle(active ? activeAccent : .secondary)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                        .frame(maxWidth: .infinity)
                                    }
                                }
                            }
                        }

                        MacCard(padding: 20) {
                            VStack(alignment: .leading, spacing: 14) {
                                HStack {
                                    Label("磨砂通透度与可读性精调", systemImage: "slider.horizontal.3")
                                        .font(.headline)
                                    Spacer()
                                    Button("恢复推荐值") {
                                        state.themeConfig.wallpaperBlur = 14
                                        state.themeConfig.wallpaperDim = 0.22
                                        state.themeConfig.cardOpacity = 0.68
                                    }
                                    .adaptiveSecondaryButtonStyle()
                                    .controlSize(.small)
                                }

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

                                Text("若所选照片色彩较丰富，可适当调高「卡片磨砂遮罩」与「背景模糊度」，兼顾透视质感与数据一眼可读。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 1240)
            .padding(24)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 32)
        }
    }

    private var livePreviewCanvas: some View {
        ZStack {
            MacThemeBackdropView(
                config: appState.themeConfig,
                customImage: appState.customWallpaperImage,
                colorScheme: effectiveScheme,
                reduceTransparency: reduceTransparency
            )

            HStack(spacing: 16) {
                MacThemeCardSurface(
                    config: appState.themeConfig,
                    colorScheme: effectiveScheme,
                    padding: 18,
                    moodTint: AppTheme.incomeColor
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("本月结余预览")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text("¥12,480")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.incomeColor)
                        HStack(spacing: 12) {
                            Text("收入 ¥18,600").foregroundStyle(AppTheme.incomeColor)
                            Text("支出 ¥6,120").foregroundStyle(AppTheme.expenseColor)
                        }
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                    }
                }

                MacThemeCardSurface(
                    config: appState.themeConfig,
                    colorScheme: effectiveScheme,
                    padding: 16
                ) {
                    VStack(spacing: 10) {
                        previewRow(icon: "fork.knife", hex: "#ff9500", title: "餐饮", sub: "生活卡 · 午餐", amount: "−¥38.5", isIncome: false)
                        Divider()
                        previewRow(icon: "banknote.fill", hex: "#16a34a", title: "工资", sub: "工资卡 · 月薪", amount: "+¥18,600", isIncome: true)
                    }
                }
            }
            .padding(20)
        }
        .frame(height: 176)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
        )
        .environment(\.colorScheme, effectiveScheme)
    }

    private func previewRow(icon: String, hex: String, title: String, sub: String, amount: String, isIncome: Bool) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Color(hex: hex).opacity(0.18)).frame(width: 32, height: 32)
                Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: hex))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(sub).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Text(amount)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isIncome ? AppTheme.incomeColor : AppTheme.expenseColor)
        }
    }
}
