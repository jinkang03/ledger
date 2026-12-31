import SwiftUI
import UIKit

public struct LanSyncView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var server = LanSyncServer()

    public init() {}

    public var body: some View {
        let accent = appState.accentColor(for: colorScheme)
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: server.isRunning ? "wifi.circle.fill" : "wifi.slash")
                            .font(.title2)
                            .foregroundStyle(server.isRunning ? AppTheme.incomeColor : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(server.isRunning ? "局域网同步已开启" : "局域网同步未开启")
                                .font(.headline)
                            Text(server.statusMessage)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    if server.isRunning {
                        let stacked = typeSize >= .xxLarge
                        let rowLayout = stacked
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
                        VStack(spacing: 10) {
                            rowLayout {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("在电脑浏览器打开")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(server.serverURLString)
                                        .font(.system(.body, design: .monospaced).weight(.semibold))
                                        .textSelection(.enabled)
                                }
                                if !stacked { Spacer() }
                                Button {
                                    UIPasteboard.general.string = server.serverURLString
                                    Haptics.success()
                                    appState.showToast("已复制地址")
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                        .frame(minWidth: 30, minHeight: 30)
                                }
                                .buttonStyle(.glass)
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("复制同步地址")
                            }

                            Divider()

                            rowLayout {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("本次配对码 · 服务最多开启 15 分钟")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(server.pairingCode)
                                        .font(.title.bold())
                                        .fontDesign(.rounded)
                                        .monospacedDigit()
                                        .kerning(6)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                        .foregroundStyle(accent)
                                }
                                if !stacked { Spacer() }
                                Button {
                                    UIPasteboard.general.string = server.pairingCode
                                    Haptics.success()
                                    appState.showToast("已复制配对码")
                                } label: {
                                    Label("复制配对码", systemImage: "doc.on.doc")
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                        .frame(minHeight: 30)
                                }
                                .buttonStyle(.glass)
                                .frame(minHeight: 44)
                                .accessibilityLabel("复制配对码")
                            }
                        }
                        .padding(14)
                        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    if !server.isRunning && appState.hideAmounts {
                        Label("已开启隐藏金额，请先显示金额后再开启局域网同步", systemImage: "eye.slash")
                            .font(.caption)
                            .foregroundStyle(AppTheme.warningColor)
                    }

                    Button {
                        Haptics.medium()
                        if server.isRunning {
                            server.stop()
                        } else {
                            let state = appState
                            let servingBook = state.bookID
                            server.start(
                                documentProvider: { @Sendable in
                                    await MainActor.run { () -> LedgerDocument? in
                                        guard state.bookID == servingBook,
                                              state.canUseBook,
                                              !state.isSceneInactive,
                                              !state.hideAmounts else { return nil }
                                        return state.document
                                    }
                                },
                                statusProvider: { @Sendable id in
                                    await MainActor.run { () -> String? in
                                        guard state.bookID == servingBook,
                                              state.canUseBook,
                                              !state.isSceneInactive,
                                              !state.hideAmounts else { return nil }
                                        return state.importStatus(id)
                                    }
                                },
                                onUpload: { @Sendable data, filename in
                                    do {
                                        guard await MainActor.run(body: {
                                            state.bookID == servingBook
                                                && state.canUseBook
                                                && state.pendingImport == nil
                                                && !state.isSceneInactive
                                                && !state.hideAmounts
                                        }) else { return nil }
                                        let stagedID = try await state.stageImport(data: data, filename: filename, fromNetwork: true)
                                        return stagedID.uuidString
                                    } catch {
                                        await MainActor.run {
                                            state.showToast("解析上传文件失败：\(error.localizedDescription)", isError: true)
                                        }
                                        return nil
                                    }
                                }
                            )
                        }
                    } label: {
                        Text(server.isRunning ? "停止同步服务" : "开启临时 Wi-Fi 同步")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(server.isRunning ? AppTheme.onSemanticFillForeground(for: colorScheme) : appState.onAccentForeground(for: colorScheme))
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .disabled(!server.isRunning && (appState.hideAmounts || !appState.canUseBook))
                    .buttonStyle(.glassProminent)
                    .tint(server.isRunning ? AppTheme.expenseColor : accent)
                }
                .padding(.vertical, 4)
            } footer: {
                Text("仅在可信私人 Wi-Fi 上使用，传输使用 HTTP。请先关闭隐藏金额。电脑配对后可读取当前账本和凭证，离开页面或切后台时服务停止。")
            }

            if let activity = server.lastActivity {
                Section("最近动态") {
                    Label(activity, systemImage: "arrow.left.arrow.right.circle")
                        .font(.subheadline)
                }
            }

            Section("你可以用电脑浏览器做什么") {
                Label("查看手机账本实时净值与本月收支", systemImage: "chart.bar.doc.horizontal")
                Label("一键下载最新 ledger.json 给 Windows 端使用", systemImage: "arrow.down.doc")
                Label("一键导出 Excel 明细报表", systemImage: "tablecells")
                Label("上传电脑修改后的 JSON/Excel 到手机确认合并", systemImage: "arrow.up.doc")
            }
            .font(.subheadline)
        }
        .navigationTitle("电脑局域网同步")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: appState.isSceneInactive) { _, inactive in if inactive { server.stop() } }
        .onChange(of: appState.hideAmounts) { _, hidden in if hidden { server.stop() } }
        .onChange(of: appState.bookID) { _, _ in server.stop() }
        .onChange(of: appState.lanSyncStopNonce) { _, _ in server.stop() }
        .onDisappear {
            server.stop()
        }
    }
}
