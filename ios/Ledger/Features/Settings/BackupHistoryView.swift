import SwiftUI

public struct BackupHistoryView: View {
    @Environment(AppState.self) private var appState
    @State private var backups: [BackupInfo] = []
    @State private var restoring: BackupInfo?

    public init() {}

    public var body: some View {
        List {
            Section {
                Button {
                    Task {
                        await appState.createManualBackup()
                        backups = await appState.listBackups()
                    }
                } label: {
                    Label("立即创建当前账本快照", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                        .fontWeight(.semibold)
                }
            } footer: {
                Text("系统会在每日首次改动及每次导入/清空前自动保存快照，最多保留最近 20 份。")
            }

            Section("历史快照（\(backups.count)）") {
                if backups.isEmpty {
                    Text("还没有本地快照")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(backups) { info in
                        Button {
                            restoring = info
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(info.reason)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(info.createdAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount: Int64(info.byteCount), countStyle: .file))
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                Task {
                                    await appState.deleteBackup(info)
                                    backups = await appState.listBackups()
                                }
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("时光机备份")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            backups = await appState.listBackups()
        }
        .confirmationDialog(
            "恢复到所选快照？",
            isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
            titleVisibility: .visible
        ) {
            Button("确认恢复（先备份当前账本）", role: .destructive) {
                if let target = restoring {
                    Task {
                        await appState.restoreBackup(target)
                        backups = await appState.listBackups()
                    }
                }
                restoring = nil
            }
        } message: {
            if let info = restoring {
                Text("将恢复「\(info.reason)」(\(info.createdAt.formatted(date: .abbreviated, time: .shortened)))，恢复前会自动备份你当前的数据。")
            }
        }
    }
}
