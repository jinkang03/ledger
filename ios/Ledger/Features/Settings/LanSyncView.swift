import SwiftUI
import UIKit

public struct LanSyncView: View {
    @Environment(AppState.self) private var appState
    @State private var server = LanSyncServer()

    public init() {}

    public var body: some View {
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
                        VStack(spacing: 10) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("在电脑浏览器打开")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(server.serverURLString)
                                        .font(.system(.body, design: .monospaced).weight(.semibold))
                                        .textSelection(.enabled)
                                }
                                Spacer()
                                Button {
                                    UIPasteboard.general.string = server.serverURLString
                                    Haptics.success()
                                    appState.showToast("已复制地址")
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                }
                                .buttonStyle(.bordered)
                            }

                            Divider()

                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("本次一次性配对码")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(server.pairingCode)
                                        .font(.system(size: 32, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .kerning(6)
                                        .foregroundStyle(Color.accentColor)
                                }
                                Spacer()
                            }
                        }
                        .padding(14)
                        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    Button {
                        Haptics.medium()
                        if server.isRunning {
                            server.stop()
                        } else {
                            let state = appState
                            server.start(
                                documentProvider: { @Sendable in
                                    await MainActor.run { state.document }
                                },
                                onUpload: { @Sendable data, filename in
                                    do {
                                        try await state.stageImport(data: data, filename: filename)
                                    } catch {
                                        await MainActor.run {
                                            state.showToast("解析上传文件失败：\(error.localizedDescription)", isError: true)
                                        }
                                    }
                                }
                            )
                        }
                    } label: {
                        Text(server.isRunning ? "停止同步服务" : "开启临时 Wi-Fi 同步")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(server.isRunning ? AppTheme.expenseColor : .accentColor)
                }
                .padding(.vertical, 4)
            } footer: {
                Text("请确保电脑与 iPhone 连接同一个 Wi-Fi。离开此页面时同步服务会自动关闭，平时不占用任何后台端口或电量。")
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
                Label("一键导出无损 .xlsx Excel 工作簿", systemImage: "tablecells")
                Label("上传电脑修改后的 JSON/Excel 到手机确认合并", systemImage: "arrow.up.doc")
            }
            .font(.subheadline)
        }
        .navigationTitle("电脑局域网同步")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            server.stop()
        }
    }
}
