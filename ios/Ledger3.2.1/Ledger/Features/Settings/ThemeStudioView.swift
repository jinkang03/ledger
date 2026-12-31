import SwiftUI
import PhotosUI
import UIKit

public struct ThemeStudioView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    public var showDoneButton: Bool

    public init(showDoneButton: Bool = false) { self.showDoneButton = showDoneButton }

    public var body: some View {
        @Bindable var state = appState
        List {
            Section {
                ThemeSample(config: state.themeConfig)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section("显示模式") {
                if typeSize.isAccessibilitySize {
                    modePicker.pickerStyle(.inline)
                } else {
                    modePicker.pickerStyle(.segmented)
                }
            }
            Section {
                Button { choose(.systemGlass) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "circle.lefthalf.filled").font(.title2).foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Liquid Glass").font(.headline).foregroundStyle(Color.primary)
                            Text("系统默认").font(.caption).foregroundStyle(Color.secondary)
                        }
                        Spacer()
                        if state.themeConfig.style == .systemGlass {
                            Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                        }
                    }.contentShape(Rectangle()).frame(minHeight: 44)
                }
                .accessibilityAddTraits(state.themeConfig.style == .systemGlass ? .isSelected : [])
                NavigationLink { WallpaperSettingsView() } label: {
                    LabeledContent {
                        Text(state.themeConfig.wallpaperSummary)
                    } label: {
                        Label("自定义壁纸", systemImage: "photo.on.rectangle")
                    }
                }
            }
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                         count: typeSize >= .xxLarge ? 1 : 2), spacing: 14) {
                    ForEach(AppThemeStyle.customStyles) { style in
                        themeTile(style)
                    }
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
            } header: {
                Text("自定义主题")
            } footer: {
                Text("轻点即可切换。所有主题都保留系统导航与玻璃控件，切换主题会保留壁纸和总览布局。")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("主题与外观")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showDoneButton {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }

    private var modePicker: some View {
        @Bindable var state = appState
        return Picker("显示模式", selection: $state.themeConfig.appearance) {
            ForEach(AppAppearanceMode.allCases) { mode in Text(mode.title).tag(mode) }
        }
    }

    private func choose(_ style: AppThemeStyle) {
        guard style != appState.themeConfig.style else { return }
        Haptics.selection()
        appState.themeConfig.style = style
    }

    private func themeTile(_ style: AppThemeStyle) -> some View {
        let active = appState.themeConfig.style == style
        let effective = appState.themeConfig.appearance.colorScheme ?? colorScheme
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let accent = appState.accentColor(for: colorScheme)
        let checkFg = appState.onAccentForeground(for: colorScheme)
        return Button { choose(style) } label: {
            VStack(alignment: .leading, spacing: 8) {
                LinearGradient(colors: style.previewSwatch(for: effective), startPoint: .topLeading, endPoint: .bottomTrailing)
                    .frame(height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .bottomTrailing) {
                        if active {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(checkFg, accent)
                                .font(.title2)
                                .padding(2)
                                .background(Circle().fill(Color(uiColor: .secondarySystemGroupedBackground)))
                                .padding(6)
                        }
                    }
                Text(style.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(style.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
            .overlay(shape.strokeBorder(active ? accent : Color.clear, lineWidth: 2))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style.title + "，" + style.summary)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

// No personal ledger data in the appearance preview.
private struct ThemeSample: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduced
    let config: ThemeConfiguration

    var body: some View {
        let effective = config.appearance.colorScheme ?? scheme
        VStack(alignment: .leading, spacing: 6) {
            ThemeCardSurface(config: config, colorScheme: effective, padding: 16) {
                VStack(alignment: .leading, spacing: 9) {
                    Label("本月结余 · 示例", systemImage: "chart.pie")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(state.hideAmounts ? "¥••••" : "¥3,860.00")
                        .font(.title.bold()).monospacedDigit().minimumScaleFactor(0.64).lineLimit(1)
                        .accessibilityLabel(state.hideAmounts ? "金额已隐藏" : "示例结余 3860 元")
                    ProgressView(value: state.hideAmounts ? 0.0 : 0.43)
                        .tint(config.style.tint(for: effective)).accessibilityHidden(true)
                    Text(config.style.title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .background {
                ThemeBackdropView(config: config, customImage: state.customWallpaperImage,
                                  colorScheme: effective, reduceTransparency: reduced)
            }
            .environment(\.colorScheme, effective)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75))
            if reduced {
                Text("系统已开启降低透明度，将显示不透明背景。")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8)
            }
        }
    }
}

struct WallpaperSettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    @State private var selection: PhotosPickerItem?
    @State private var loading = false
    @State private var removePhoto = false
    @State private var errorText: String?

    private var preview: ThemeConfiguration {
        var value = appState.themeConfig
        value.style = .frostedWallpaper
        return value
    }

    var body: some View {
        @Bindable var state = appState
        List {
            Section {
                ThemeSample(config: preview).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                if state.themeConfig.style != .frostedWallpaper {
                    Button("使用这款壁纸") { state.themeConfig.style = .frostedWallpaper }
                }
            } footer: {
                Text(state.themeConfig.style == .frostedWallpaper
                     ? "已启用磨砂透视背景。调整下方参数即可预览。"
                     : "当前为预览。选择照片或内置背景即可启用磨砂透视主题。")
            }
            photoSection
            Section("内置背景") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                         count: typeSize >= .xxLarge ? 1 : 2), spacing: 12) {
                    ForEach(BuiltinWallpaperPreset.allCases) { preset in
                        presetButton(preset)
                    }
                }
                .padding(.vertical, 6)
            }
            Section {
                sliderRow("背景模糊", value: $state.themeConfig.wallpaperBlur, range: 0...30, step: 1, points: true)
                sliderRow("背景柔化", value: $state.themeConfig.wallpaperDim, range: 0...0.65, step: 0.01)
                sliderRow("卡片遮罩", value: $state.themeConfig.cardOpacity, range: 0.45...0.92, step: 0.01)
                Button("恢复推荐参数") { state.themeConfig.resetReadability() }
            } header: {
                Text("可读性")
            } footer: {
                Text("照片颜色较丰富时，提高背景模糊或卡片遮罩，方便看清数字。")
            }
            if state.themeConfig.style == .frostedWallpaper {
                Section {
                    Button("停用壁纸，恢复 Liquid Glass") { state.themeConfig.style = .systemGlass }
                }
            }
        }
        .listStyle(.insetGrouped)
        .disabled(loading)
        .navigationTitle("自定义壁纸")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: selection) {
            guard let item = selection else { return }
            await importPhoto(item)
        }
        .alert("壁纸未更新", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("好") { errorText = nil }
        } message: { Text(errorText ?? "") }
    }

    private var photoSection: some View {
        let isLoading = loading
        let hasSavedPhoto = appState.customWallpaperImage != nil
        return Section {
            PhotosPicker(selection: $selection, matching: .images) {
                if isLoading {
                    HStack { ProgressView(); Text("正在处理照片") }
                } else {
                    Label(hasSavedPhoto ? "更换照片" : "从相册选择", systemImage: "photo")
                }
            }
            if appState.customWallpaperImage != nil {
                if !appState.themeConfig.hasCustomWallpaper || appState.themeConfig.style != .frostedWallpaper {
                    Button("使用已保存的照片") { appState.themeConfig.usePhoto() }
                } else {
                    Label("正在使用已保存的照片", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                }
                Button("移除已保存的壁纸", role: .destructive) { removePhoto = true }
                    .confirmationDialog("移除本应用保存的壁纸副本？", isPresented: $removePhoto, titleVisibility: .visible) {
                        Button("移除副本", role: .destructive) {
                            do { try appState.clearCustomWallpaper() }
                            catch { errorText = "移除失败，原来的壁纸仍保留。" }
                        }
                        Button("取消", role: .cancel) {}
                    }
            }
        } header: {
            Text("相册照片")
        } footer: {
            Text("应用只保留一张本机壁纸副本。切换内置背景时保留副本，移除副本不会删除相册原图。")
        }
    }

    private func presetButton(_ preset: BuiltinWallpaperPreset) -> some View {
        let active = appState.themeConfig.style == .frostedWallpaper && !appState.themeConfig.hasCustomWallpaper && appState.themeConfig.builtinWallpaper == preset
        let accent = appState.accentColor(for: colorScheme)
        let checkFg = appState.onAccentForeground(for: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            Haptics.selection()
            appState.themeConfig.selectPreset(preset)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: preset.previewColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(height: 58)
                    .overlay(alignment: .bottomTrailing) {
                        if active {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(checkFg, accent)
                                .font(.title2)
                                .padding(2)
                                .background(Circle().fill(Color(uiColor: .secondarySystemGroupedBackground)))
                                .padding(6)
                        }
                    }
                Text(preset.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
            .background(Color(uiColor: .tertiarySystemGroupedBackground), in: shape)
            .overlay(shape.strokeBorder(active ? accent : Color.primary.opacity(0.08), lineWidth: active ? 2 : 0.75))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(preset.title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                           step: Double, points: Bool = false) -> some View {
        let description = points ? "\(Int(value.wrappedValue.rounded())) pt" : "\(Int((value.wrappedValue * 100).rounded()))%"
        return VStack(alignment: .leading, spacing: 6) {
            LabeledContent(title, value: description).monospacedDigit()
            Slider(value: value, in: range, step: step) { Text(title) }
                .accessibilityValue(description)
        }.padding(.vertical, 4)
    }

    @MainActor private func importPhoto(_ item: PhotosPickerItem) async {
        loading = true
        defer { loading = false; selection = nil }
        do {
            guard let source = try await item.loadTransferable(type: Data.self) else {
                throw WallpaperStore.PhotoError.invalidImage
            }
            try Task.checkCancellation()
            let data = try await Task.detached(priority: .userInitiated) {
                try WallpaperStore.prepareJPEG(source)
            }.value
            try Task.checkCancellation()
            guard selection == item else { return }
            try appState.applyWallpaperJPEG(data)
            Haptics.success()
        } catch {
            if !Task.isCancelled { errorText = "请确认照片可以读取且存储空间充足，再试一次。原设置已保留。" }
        }
    }
}
