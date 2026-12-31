import SwiftUI
import UniformTypeIdentifiers
import CryptoKit
@preconcurrency import UserNotifications

struct BookManager: View {
    @Environment(AppState.self) var state
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    @State private var name = ""
    @State private var summaries: [String: BookSummary] = [:]
    @State private var renamingBookId: String? = nil
    @State private var renameDraft = ""
    @State private var softDeleteTarget: BookSummary? = nil
    @State private var permanentDeleteStep1: DeletedBookRecord? = nil
    @State private var permanentDeleteStep2: DeletedBookRecord? = nil
    @State private var exportDoc: ArchiveFile? = nil
    @State private var exportFilename = "Ledger-Backup.json"
    @State private var showExporter = false

    private struct SummaryKey: Equatable {
        let id: String
        let revision: Int
        let names: [String: String]
        let deleted: [DeletedBookRecord]
    }

    private var duplicateCreateName: Bool {
        state.hasDuplicateBookName(name)
    }

    private func reloadSummaries() {
        var map: [String: BookSummary] = [:]
        for key in state.activeBookIds() {
            map[key] = state.bookSummary(for: key, deleted: false)
        }
        summaries = map
    }

    private func summary(for key: String) -> BookSummary {
        summaries[key] ?? BookSummary(
            id: key,
            name: state.displayName(forBookId: key),
            transactionCount: key == state.bookID ? state.document.transactions.count : 0,
            accountCount: key == state.bookID ? state.document.accounts.count : 0,
            backupCount: 0,
            quarantineCount: 0,
            hasLedgerFile: key == state.bookID
        )
    }

    var body: some View {
        let activeIds = state.activeBookIds()
        let deletedHeaderLayout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        Form {
            Section {
                ForEach(activeIds, id: \.self) { key in
                    let summary = summary(for: key)
                    HStack(spacing: 10) {
                        Button {
                            guard key != state.bookID else { return }
                            Task { await state.switchBook(key) }
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(summary.name)
                                            .foregroundStyle(.primary)
                                            .fontWeight(key == state.bookID ? .semibold : .regular)
                                        if key.isEmpty {
                                            Text("主账本")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(Color.secondary.opacity(0.14), in: Capsule())
                                        }
                                    }
                                    Text("\(summary.transactionCount) 笔流水 · \(summary.accountCount) 个账户 · \(summary.backupCount) 份本地快照")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if key == state.bookID {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(state.accentColor(for: colorScheme))
                                }
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Menu {
                            Button {
                                renamingBookId = key
                                renameDraft = summary.name
                            } label: {
                                Label("重命名", systemImage: "pencil")
                            }
                            if !key.isEmpty {
                                Button(role: .destructive) {
                                    softDeleteTarget = summary
                                } label: {
                                    Label("移入最近删除", systemImage: "trash")
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("管理账本「\(summary.name)」")
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if !key.isEmpty {
                            Button(role: .destructive) {
                                softDeleteTarget = summary
                            } label: {
                                Label("移入最近删除", systemImage: "trash")
                            }
                        }
                        Button {
                            renamingBookId = key
                            renameDraft = summary.name
                        } label: {
                            Label("重命名", systemImage: "pencil")
                        }
                        .tint(state.accentColor(for: colorScheme))
                    }
                }
            } header: {
                Text("当前账本 · \(state.currentName)")
            } footer: {
                Text("重命名只修改显示名称，不改变账本编号、目录或历史关联。主账本不可整目录删除，如需重置请前往「账本存储与维护」执行带备份清空。")
            }

            Section("新建独立账本") {
                TextField("名称，例如旅行、家庭", text: $name)
                if duplicateCreateName {
                    Text("已存在同名账本，请更换名称。")
                        .font(.caption)
                        .foregroundStyle(AppTheme.expenseColor)
                }
                Button("创建并切换") {
                    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    Task {
                        if await state.createAndSwitchBook(name: title) != nil {
                            name = ""
                        }
                    }
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || duplicateCreateName)
                Text("账户、流水、规划与本地快照按账本分别保存。快捷指令和系统通知仅对当前账本生效。")
                    .font(.caption)
            }

            if !state.deletedBooks.isEmpty {
                Section {
                    ForEach(state.deletedBooks) { item in
                        VStack(alignment: .leading, spacing: 8) {
                            deletedHeaderLayout {
                                Text(item.name).font(.subheadline.weight(.semibold))
                                if typeSize < .xxLarge { Spacer() }
                                Text(Date(timeIntervalSince1970: item.deletedAt).formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text("含 \(item.transactionCount) 笔流水、\(item.accountCount) 个账户、\(item.backupCount) 份本地快照\(item.quarantineCount > 0 ? "、\(item.quarantineCount) 份隔离副本" : "")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if typeSize >= .xLarge {
                                VStack(alignment: .leading, spacing: 8) {
                                    deletedBookActionButtons(item: item, stacked: true)
                                }
                            } else {
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: 8) {
                                        deletedBookActionButtons(item: item, stacked: false)
                                    }
                                    VStack(alignment: .leading, spacing: 8) {
                                        deletedBookActionButtons(item: item, stacked: true)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("最近删除的副账本（不会自动清理）")
                } footer: {
                    Text("移入最近删除的副账本保留其全部记录与本地快照，可随时恢复。永久删除前建议先导出可独立恢复的 JSON 副本。")
                }
            }
        }
        .navigationTitle("管理账本")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(state.replacing)
        .task(id: SummaryKey(id: state.bookID, revision: state.revision, names: state.bookNames, deleted: state.deletedBooks)) {
            guard !Task.isCancelled else { return }
            reloadSummaries()
        }
        .alert("重命名账本", isPresented: Binding(get: { renamingBookId != nil }, set: { if !$0 { renamingBookId = nil } })) {
            TextField("输入新名称", text: $renameDraft)
            Button("保存") {
                if let id = renamingBookId {
                    _ = state.renameBook(id: id, to: renameDraft)
                }
                renamingBookId = nil
            }
            Button("取消", role: .cancel) { renamingBookId = nil }
        } message: {
            Text("重命名仅变更显示名，不会改动账本标识、目录或历史数据。")
        }
        .alert("移入最近删除？", isPresented: Binding(get: { softDeleteTarget != nil }, set: { if !$0 { softDeleteTarget = nil } })) {
            Button("移入最近删除", role: .destructive) {
                if let target = softDeleteTarget {
                    Task { await state.softDeleteBook(id: target.id) }
                }
                softDeleteTarget = nil
            }
            Button("取消", role: .cancel) { softDeleteTarget = nil }
        } message: {
            if let target = softDeleteTarget {
                let currentTip = target.id == state.bookID ? "将先保存当前修改并安全切回主账本。" : "当前正在使用的账本不会被切换。"
                Text("将把副账本「\(target.name)」（含 \(target.transactionCount) 笔流水、\(target.backupCount) 份本地快照）移入最近删除，不会立即清除数据，可随时恢复。\(currentTip)")
            }
        }
        .alert("准备永久删除副账本", isPresented: Binding(get: { permanentDeleteStep1 != nil }, set: { if !$0 { permanentDeleteStep1 = nil } })) {
            Button("先导出独立 JSON 副本") {
                if let item = permanentDeleteStep1 {
                    do {
                        let data = try state.exportDeletedBookJSONData(id: item.id)
                        exportDoc = ArchiveFile(bytes: data)
                        exportFilename = "\(item.name)-\(state.today).json"
                        showExporter = true
                    } catch {
                        state.showToast("导出副账本失败：\(error.localizedDescription)", isError: true)
                    }
                }
                permanentDeleteStep1 = nil
            }
            Button("我已备份，继续永久删除", role: .destructive) {
                permanentDeleteStep2 = permanentDeleteStep1
                permanentDeleteStep1 = nil
            }
            Button("取消", role: .cancel) { permanentDeleteStep1 = nil }
        } message: {
            if let item = permanentDeleteStep1 {
                Text("副账本「\(item.name)」包含 \(item.transactionCount) 笔流水与 \(item.backupCount) 份本地快照。永久删除会同时清空其目录内全部快照，只有另存到外部的可恢复 JSON/加密备份才不受影响。")
            }
        }
        .alert("最后确认：永久删除且不可恢复", isPresented: Binding(get: { permanentDeleteStep2 != nil }, set: { if !$0 { permanentDeleteStep2 = nil } })) {
            Button("彻底永久删除", role: .destructive) {
                if let item = permanentDeleteStep2 {
                    _ = state.permanentlyDeleteBook(id: item.id)
                }
                permanentDeleteStep2 = nil
            }
            Button("取消", role: .cancel) { permanentDeleteStep2 = nil }
        } message: {
            if let item = permanentDeleteStep2 {
                Text("确认彻底删除「\(item.name)」及其全部 \(item.backupCount) 份本地快照？此操作无法撤销。")
            }
        }
        .fileExporter(isPresented: $showExporter, document: exportDoc, contentType: .json, defaultFilename: exportFilename) { result in
            switch result {
            case .success:
                state.showToast("已导出独立 JSON 备份副本")
            case .failure(let err):
                state.showToast("导出失败：\(err.localizedDescription)", isError: true)
            }
            exportDoc = nil
        }
    }

    @ViewBuilder
    private func deletedBookActionButtons(item: DeletedBookRecord, stacked: Bool) -> some View {
        Button {
            _ = state.restoreDeletedBook(id: item.id)
        } label: {
            Text("恢复账本")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: !stacked, vertical: false)
                .frame(maxWidth: stacked ? .infinity : nil, minHeight: 28)
        }
        .buttonStyle(.glass)
        .frame(minHeight: 44)

        Button {
            do {
                let data = try state.exportDeletedBookJSONData(id: item.id)
                exportDoc = ArchiveFile(bytes: data)
                exportFilename = "\(item.name)-\(state.today).json"
                showExporter = true
            } catch {
                state.showToast("导出副账本失败：\(error.localizedDescription)", isError: true)
            }
        } label: {
            Text("导出 JSON 副本")
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .fixedSize(horizontal: !stacked, vertical: false)
                .frame(maxWidth: stacked ? .infinity : nil, minHeight: 28)
        }
        .buttonStyle(.glass)
        .frame(minHeight: 44)

        Button(role: .destructive) {
            permanentDeleteStep1 = item
        } label: {
            Text("永久删除")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: !stacked, vertical: false)
                .frame(maxWidth: stacked ? .infinity : nil, minHeight: 28)
        }
        .buttonStyle(.glass)
        .frame(minHeight: 44)
    }
}

struct RecoveryView: View {
    @Environment(AppState.self) var state
    @State private var list:[BackupInfo]=[]
    @State private var file:URL?
    @State private var confirm:BackupInfo?
    @State private var error=""
    var body: some View {
        NavigationStack {
            List {
                Section("已暂停自动保存") {
                    Text(state.loadError ?? "载入失败")
                    Button("重试") { Task { await state.loadInitialData() } }
                    Button("提取原文件副本") {
                        Task { do { file=try await state.exportRecovery() } catch { self.error=error.localizedDescription } }
                    }
                    if let file { ShareLink(item:file) { Text("保存副本到文件") } }
                    if !error.isEmpty { Text(error).foregroundStyle(AppTheme.expenseColor) }
                    if !state.bookID.isEmpty { Button("切回主账本") { Task { await state.switchBook("") } } }
                }
                Section("选择可用快照恢复") {
                    if list.isEmpty {
                        Text("暂无可用快照")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(list) { item in
                            Button(item.reason + "  " + item.createdAt.formatted()) { confirm=item }
                        }
                    }
                }
            }.navigationTitle("恢复账本")
            .task(id: state.bookID) { list = await state.listBackups() }
            .alert("校验快照并备份当前文件后恢复？",isPresented:Binding(get:{ confirm != nil },set:{ if !$0 {confirm=nil} })) {
                Button("恢复") { if let item=confirm { Task { await state.restoreBackup(item) } } }
                Button("取消",role:.cancel) {}
            }
        }
    }
}

enum SecureArchive {
    private static let magic=Data("LEDGER3\n".utf8)
    static func newKey()->String {
        SymmetricKey(size:.bits256).withUnsafeBytes { Data($0).base64EncodedString() }
    }
    private static func key(_ text:String)throws->SymmetricKey {
        guard let bytes=Data(base64Encoded:text.trimmingCharacters(in:.whitespacesAndNewlines)),bytes.count==32 else {
            throw LedgerStoreError.invalidDocument("请提供生成备份时的完整恢复密钥")
        }
        return SymmetricKey(data:bytes)
    }
    static func seal(_ data:Data, using text:String)throws->Data {
        let box=try AES.GCM.seal(data,using:key(text),authenticating:magic)
        guard let bytes=box.combined else { throw LedgerStoreError.invalidDocument("无法封装备份") }
        return magic + bytes
    }
    static func open(_ data:Data, using text:String)throws->Data {
        guard data.starts(with:magic) else { throw LedgerStoreError.invalidDocument("文件不是记账 3 加密备份") }
        let box=try AES.GCM.SealedBox(combined:data.dropFirst(magic.count))
        return try AES.GCM.open(box,using:key(text),authenticating:magic)
    }
}
private struct ArchiveFile: FileDocument {
    static var readableContentTypes:[UTType] { [.data, .json] }
    var bytes:Data
    init(bytes:Data){self.bytes=bytes}
    init(configuration:ReadConfiguration)throws { bytes=configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper { FileWrapper(regularFileWithContents:bytes) }
}

struct SecureArchiveView: View {
    @Environment(AppState.self) var state
    @State private var key=""
    @State private var confirmed=false
    @State private var backup:ArchiveFile?
    @State private var exporting=false
    @State private var importing=false
    @State private var busy=false
    @State private var status=""
    @State private var statusIsError=false
    @State private var visible=false
    var body:some View {
        Form {
            Section("第 1 步 · 恢复密钥") {
                if visible { TextField("恢复密钥",text:$key).textInputAutocapitalization(.never).autocorrectionDisabled() }
                else { SecureField("粘贴已有恢复密钥",text:$key) }
                Toggle("显示密钥",isOn:$visible)
                if visible && !key.isEmpty { Text(key).font(.caption.monospaced()).textSelection(.enabled) }
                Button("生成新密钥") { key=SecureArchive.newKey(); confirmed=false; visible=true }.disabled(!key.isEmpty)
                Text("请单独保存在密码管理器中。应用不保存密钥，丢失后无法解密。恢复旧备份时需使用原来的密钥。").font(.caption)
            }
            Section("第 2 步 · 当前账本") {
                Toggle("已单独保存密钥",isOn:$confirmed)
                Button("加密并选择 iCloud 云盘或本地位置") {
                    busy=true
                    status=""
                    let secret=key
                    Task {
                        defer { busy=false }
                        do {
                            let raw=try await state.exportJSONData()
                            let bytes=try await Task.detached { try SecureArchive.seal(raw,using:secret) }.value
                            backup=ArchiveFile(bytes:bytes); exporting=true
                        } catch {
                            statusIsError=true
                            status=error.localizedDescription
                        }
                    }
                }.disabled(!confirmed || key.isEmpty)
                Button("选择加密文件并预览恢复") { importing=true }.disabled(key.isEmpty)
                if busy {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("正在处理加密备份…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                if !status.isEmpty {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(statusIsError ? AppTheme.expenseColor : AppTheme.incomeColor)
                }
                Text("手动备份，包含当前账本和凭证。默认的本地 JSON 与历史快照不受此密钥保护。").font(.caption)
            }
        }
        .disabled(busy)
        .navigationTitle("加密备份")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented:$exporting,document:backup,contentType:.data,defaultFilename:"Ledger-"+state.today+".ledger3") { result in
            switch result {
            case .failure(let e):
                statusIsError=true
                status=e.localizedDescription
            case .success:
                statusIsError=false
                status="加密备份已保存"
            }
            backup=nil
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.item]) { result in
            let secret=key
            Task {
                busy=true
                status=""
                defer { busy=false }
                do {
                    let url=try result.get()
                    let raw=try await Task.detached {
                        let scoped=url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        return try SecureArchive.open(Data(contentsOf:url),using:secret)
                    }.value
                    try await state.stageImport(data:raw,filename:"已解密备份.json",trusted:true)
                    statusIsError=false
                    status="已解密，请确认导入方式"
                } catch {
                    statusIsError=true
                    status="恢复失败，请核对密钥和备份文件。"+error.localizedDescription
                }
            }
        }
    }
}

public enum NotificationAuthState: Equatable, Sendable {
    case authorized
    case denied
    case notDetermined
}

public struct ScheduledNotificationPayload: Equatable, Sendable {
    public let identifier: String
    public let title: String
    public let body: String
    public let year: Int
    public let month: Int
    public let day: Int
    public let hour: Int
    public let minute: Int
    public let fireDate: Date
}

public struct ScheduledReminderEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public let bookId: String
    public let source: String // "loan" | "recurring" | "credit" | "budget"
    public let itemId: String
    public let title: String
    public let dueDate: String
    public let fireDate: Date
    public let daysBefore: Int
}

public enum NotificationQueueStatus: Equatable, Sendable {
    case disabledInApp
    case systemUnauthorized
    case waitingAuthorization
    case idleNoUpcoming
    case scheduled(count: Int, truncatedCount: Int, nextFireDate: Date?, entries: [ScheduledReminderEntry])
    case failed(String)

    public var summaryText: String {
        switch self {
        case .disabledInApp:
            return "应用内提醒已关闭"
        case .systemUnauthorized:
            return "系统通知未授权（请在系统设置中开启）"
        case .waitingAuthorization:
            return "等待系统通知授权"
        case .idleNoUpcoming:
            return "提醒已开启，当前范围内暂无待触发的未来提醒"
        case .scheduled(let count, let truncated, let nextFireDate, _):
            let nextPart = nextFireDate.map { " · 下次 \(Self.formatFireDate($0))" } ?? ""
            let capPart = truncated > 0 ? "（另 \(truncated) 条超出 60 条系统队列上限）" : ""
            return "已排入系统通知队列 \(count) 条\(nextPart)\(capPart)"
        case .failed(let reason):
            return "通知排程失败：\(reason)"
        }
    }

    public static func formatFireDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "MM-dd HH:mm"
        return fmt.string(from: date)
    }
}

public protocol NotificationCenterClient: Sendable {
    func authorizationState() async -> NotificationAuthState
    func pendingIdentifiers(prefix: String) async -> [String]
    func removePending(identifiers: [String]) async
    func add(_ payload: ScheduledNotificationPayload) async throws
}

public struct SystemNotificationCenterClient: NotificationCenterClient {
    public init() {}

    public func authorizationState() async -> NotificationAuthState {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return .authorized
        case .denied:
            return .denied
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .denied
        }
    }

    public func pendingIdentifiers(prefix: String) async -> [String] {
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
    }

    public func removePending(identifiers: [String]) async {
        guard !identifiers.isEmpty else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    public func add(_ payload: ScheduledNotificationPayload) async throws {
        let content = UNMutableNotificationContent()
        content.title = payload.title
        content.body = payload.body
        content.sound = .default
        var comps = DateComponents()
        comps.year = payload.year
        comps.month = payload.month
        comps.day = payload.day
        comps.hour = payload.hour
        comps.minute = payload.minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let req = UNNotificationRequest(identifier: payload.identifier, content: content, trigger: trigger)
        try await UNUserNotificationCenter.current().add(req)
    }
}

@MainActor
final class ReminderCoordinator {
    static let shared = ReminderCoordinator()
    private var generation = 0

    func clearAll(client: any NotificationCenterClient = SystemNotificationCenterClient()) async {
        generation += 1
        let ids = await client.pendingIdentifiers(prefix: "ledger.")
        await client.removePending(identifiers: ids)
    }

    @discardableResult
    func refresh(
        _ doc: LedgerDocument,
        result: PlanResult,
        bookId: String = "",
        now: Date = Date(),
        calendar: Calendar = .current,
        client: any NotificationCenterClient = SystemNotificationCenterClient(),
        privacyMasked: Bool? = nil
    ) async -> NotificationQueueStatus? {
        generation += 1
        let token = generation

        let existingIds = await client.pendingIdentifiers(prefix: "ledger.")
        guard token == generation else { return nil }
        await client.removePending(identifiers: existingIds)
        guard token == generation else { return nil }

        guard doc.plan.remind || doc.plan.warnBudget else {
            return .disabledInApp
        }

        let auth = await client.authorizationState()
        guard token == generation else { return nil }
        switch auth {
        case .denied:
            return .systemUnauthorized
        case .notDetermined:
            return .waitingAuthorization
        case .authorized:
            break
        }

        let bookTag = bookId.isEmpty ? "main" : String(bookId.prefix(8))
        let todayISO = LedgerDate.todayISO(now: now, calendar: calendar)
        var candidates: [(entry: ScheduledReminderEntry, bodyText: String)] = []
        var seenIds = Set<String>()

        func sanitize(_ raw: String) -> String {
            raw.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
        }

        func appendOffsets(source: String, itemId: String, dateISO: String, title: String) {
            guard let original = LedgerDate.date(from: dateISO, calendar: calendar) else { return }
            for offset in [3, 1, 0] {
                guard let targetDay = calendar.date(byAdding: .day, value: -offset, to: original),
                      let fireAt = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: targetDay),
                      fireAt > now else { continue }
                let identifier = "ledger.\(bookTag).\(source).\(sanitize(itemId)).d\(offset)"
                guard seenIds.insert(identifier).inserted else { continue }
                let entry = ScheduledReminderEntry(
                    id: identifier,
                    bookId: bookId,
                    source: source,
                    itemId: itemId,
                    title: title,
                    dueDate: dateISO,
                    fireDate: fireAt,
                    daysBefore: offset
                )
                let msg = title + (offset == 0 ? "今天到期" : "还有 \(offset) 天到期")
                candidates.append((entry, msg))
            }
        }

        if doc.plan.remind {
            for b in result.scheduled {
                let src = b.kind == "loan" ? "loan" : "recurring"
                appendOffsets(source: src, itemId: b.id, dateISO: b.date, title: b.title)
            }
            for acc in doc.activeAccounts where acc.effectiveKind == .credit {
                guard let due = acc.dueDay, doc.statementDue(acc, now: now) > 0 else { continue }
                let left = LedgerCalculator.daysUntil(dayOfMonth: due, from: now, calendar: calendar)
                if let day = calendar.date(byAdding: .day, value: left, to: now) {
                    appendOffsets(
                        source: "credit",
                        itemId: acc.id,
                        dateISO: LedgerDate.isoString(from: day, calendar: calendar),
                        title: acc.name + "还款"
                    )
                }
            }
        }

        if doc.plan.warnBudget {
            let b = LedgerCalculator.budgetOverview(
                year: calendar.component(.year, from: now),
                month: calendar.component(.month, from: now),
                in: doc,
                now: now,
                asOf: todayISO
            )
            if b.ratio >= 0.8 || result.alerts.contains(where: { $0.contains("支出") || $0.contains("不足") }) {
                if let when = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: now), when > now {
                    let identifier = "ledger.\(bookTag).budget.daily.\(todayISO)"
                    if seenIds.insert(identifier).inserted {
                        let entry = ScheduledReminderEntry(
                            id: identifier,
                            bookId: bookId,
                            source: "budget",
                            itemId: "budget",
                            title: "预算与消费提醒",
                            dueDate: todayISO,
                            fireDate: when,
                            daysBefore: 0
                        )
                        candidates.append((entry, "有预算或消费提醒，请打开账本查看"))
                    }
                }
            }
        }

        candidates.sort { a, b in
            if a.entry.fireDate != b.entry.fireDate { return a.entry.fireDate < b.entry.fireDate }
            return a.entry.id < b.entry.id
        }

        let limited = Array(candidates.prefix(ReminderCenter.maxSystemRequests))
        let truncatedCount = max(0, candidates.count - limited.count)
        let masked = privacyMasked ?? (UserDefaults.standard.bool(forKey: "ledger.pref.lockEnabled")
            || UserDefaults.standard.bool(forKey: "ledger.pref.hideAmounts"))

        var addedEntries: [ScheduledReminderEntry] = []
        var firstError: String? = nil

        for item in limited {
            guard token == generation else { return nil }
            let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: item.entry.fireDate)
            let payload = ScheduledNotificationPayload(
                identifier: item.entry.id,
                title: "记账提醒",
                body: masked ? "有一项安排需要确认，打开记账查看。" : item.bodyText,
                year: comps.year ?? 2026,
                month: comps.month ?? 1,
                day: comps.day ?? 1,
                hour: comps.hour ?? 9,
                minute: comps.minute ?? 0,
                fireDate: item.entry.fireDate
            )
            do {
                try await client.add(payload)
                addedEntries.append(item.entry)
            } catch {
                if firstError == nil { firstError = error.localizedDescription }
            }
        }

        guard token == generation else { return nil }
        if let err = firstError {
            if addedEntries.isEmpty {
                return .failed(err)
            }
            return .failed("部分排程失败（已入队 \(addedEntries.count) 条）：\(err)")
        }
        if addedEntries.isEmpty {
            return .idleNoUpcoming
        }
        return .scheduled(
            count: addedEntries.count,
            truncatedCount: truncatedCount,
            nextFireDate: addedEntries.first?.fireDate,
            entries: addedEntries
        )
    }
}

@MainActor
enum ReminderCenter {
    static let maxSystemRequests = 60

    static func clearAll(client: any NotificationCenterClient = SystemNotificationCenterClient()) async {
        let coordinator = (client is SystemNotificationCenterClient) ? ReminderCoordinator.shared : ReminderCoordinator()
        await coordinator.clearAll(client: client)
    }

    @discardableResult
    static func refresh(
        _ doc: LedgerDocument,
        result: PlanResult,
        bookId: String = "",
        now: Date = Date(),
        calendar: Calendar = .current,
        client: any NotificationCenterClient = SystemNotificationCenterClient(),
        privacyMasked: Bool? = nil
    ) async -> NotificationQueueStatus {
        let coordinator = (client is SystemNotificationCenterClient) ? ReminderCoordinator.shared : ReminderCoordinator()
        return await coordinator.refresh(
            doc,
            result: result,
            bookId: bookId,
            now: now,
            calendar: calendar,
            client: client,
            privacyMasked: privacyMasked
        ) ?? .idleNoUpcoming
    }

    /// Per-item human-readable notification state for LoanList / BillCheckSheet.
    static func nextReminderDescription(
        for itemId: String,
        dueDate: String,
        inScheduledWindow: Bool,
        status: NotificationQueueStatus,
        remindEnabled: Bool = true,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        if !remindEnabled {
            return "账单到期提醒已关闭（可在「预算 → 发薪与预留」开启）"
        }
        switch status {
        case .disabledInApp:
            return "应用内提醒已关闭（可在「预算 → 发薪与预留」开启）"
        case .systemUnauthorized:
            return "系统通知未授权（请在 iOS 设置中允许通知）"
        case .waitingAuthorization:
            return "等待系统通知授权"
        case .failed(let msg):
            return "通知排程出错：\(msg)"
        case .idleNoUpcoming:
            if !inScheduledWindow {
                return "尚未进入 62 天日程提醒窗口（到期日 \(dueDate)）"
            }
            return "本期提醒时刻已过，不再补发"
        case .scheduled(_, let truncated, _, let entries):
            if let hit = entries.first(where: { $0.itemId == itemId }) {
                return "已入系统队列 · 下次 \(NotificationQueueStatus.formatFireDate(hit.fireDate))"
            }
            if !inScheduledWindow {
                return "尚未进入 62 天日程提醒窗口（到期日 \(dueDate)）"
            }
            if let due = LedgerDate.date(from: dueDate, calendar: calendar),
               let nineAM = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: due),
               nineAM <= now {
                return "本期提醒时刻已过，不再补发"
            }
            if truncated > 0 {
                return "超出 60 条系统队列上限，暂未入队"
            }
            return "暂未入队（请确认提醒开关已开启）"
        }
    }
}
