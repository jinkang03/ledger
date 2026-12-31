import SwiftUI

public struct BackupHistoryView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var backups: [BackupInfo] = []
    @State private var restoring: BackupInfo?
    @State private var isBusy = false

    public init() {}

    public var body: some View {
        let stacked = typeSize >= .xxLarge
        let rowLayout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        List {
            Section {
                Button {
                    guard !isBusy else { return }
                    isBusy = true
                    Task {
                        defer { isBusy = false }
                        await appState.createManualBackup()
                        backups = await appState.listBackups()
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isBusy {
                            ProgressView()
                            Text("正在处理快照…")
                                .fontWeight(.semibold)
                        } else {
                            Label("立即创建当前账本快照", systemImage: "clock.arrow.circlepath")
                                .fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .disabled(isBusy)
            } footer: {
                Text("系统会在每日首次改动及每次导入/清空前自动保存快照，最多保留最近 20 份。")
            }

            Section("历史快照（\(backups.count)）") {
                if backups.isEmpty {
                    ContentUnavailableView(
                        "暂无本地快照",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("每次导入、恢复或重置前都会自动留存一份安全快照。")
                    )
                } else {
                    ForEach(backups) { info in
                        Button {
                            guard !isBusy else { return }
                            restoring = info
                        } label: {
                            rowLayout {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(info.reason)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Color.primary)
                                    Text(info.createdAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption)
                                        .foregroundStyle(Color.secondary)
                                }
                                if !stacked { Spacer(minLength: 6) }
                                HStack(spacing: 6) {
                                    Text(ByteCountFormatter.string(fromByteCount: Int64(info.byteCount), countStyle: .file))
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(Color.secondary)
                                    Text("恢复")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.secondary)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .disabled(isBusy)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                guard !isBusy else { return }
                                isBusy = true
                                Task {
                                    defer { isBusy = false }
                                    await appState.deleteBackup(info)
                                    backups = await appState.listBackups()
                                }
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            .disabled(isBusy)
                        }
                    }
                }
            }
        }
        .navigationTitle("本地备份")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: appState.bookID) {
            backups = await appState.listBackups()
        }
        .confirmationDialog(
            "恢复到所选快照？",
            isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
            titleVisibility: .visible
        ) {
            Button("确认恢复（先备份当前账本）", role: .destructive) {
                if let target = restoring, !isBusy {
                    isBusy = true
                    Task {
                        defer { isBusy = false }
                        await appState.restoreBackup(target)
                        backups = await appState.listBackups()
                    }
                }
                restoring = nil
            }
            Button("取消", role: .cancel) {}
        } message: {
            if let info = restoring {
                Text("将恢复「\(info.reason)」(\(info.createdAt.formatted(date: .abbreviated, time: .shortened)))，恢复前会自动备份你当前的数据。")
            }
        }
    }
}
