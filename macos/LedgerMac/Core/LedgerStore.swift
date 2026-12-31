import Foundation
import CryptoKit
import Darwin

public struct BackupInfo: Identifiable, Equatable, Sendable {
    public var id: String { url.lastPathComponent }
    public let url: URL
    public let filename: String
    public let reason: String
    public let createdAt: Date
    public let byteCount: Int
}

public struct LedgerStorageMetrics: Equatable, Sendable {
    public let jsonByteCount: Int
    public let receiptCount: Int
    public let receiptBase64ByteCount: Int
    public let backupCount: Int
    public let quarantineCount: Int
    public let maxImportBytes: Int

    public var receiptRatio: Double {
        jsonByteCount > 0 ? min(1.0, Double(receiptBase64ByteCount) / Double(jsonByteCount)) : 0
    }
    public var exceedsPlainImportLimit: Bool { jsonByteCount > maxImportBytes }
    public var approachingPlainImportLimit: Bool { jsonByteCount >= Int(Double(maxImportBytes) * 0.8) }
}

public struct ImportDiff: Equatable, Sendable {
    public let sourceName: String
    public let incomingTransactionCount: Int
    public let newTransactionsCount: Int
    public let updatedTransactionsCount: Int
    public let unchangedTransactionsCount: Int
    public let currentTransactionCount: Int
    public let newAccountsCount: Int
    public let incomingAllocationsCount: Int
    public let incomingGoalsCount: Int
    public let dateRangeText: String
    let deletions: [Transaction]
    let balanceChange: Double
    let futureBalanceChange: Double
    public let refundConflicts: [RefundConflict]
    public let overwriteRefundConflicts: [RefundConflict]
    public let blockedByDeletionCount: Int
    public let planChanges: [String]
    public let oldBackupWarning: String?
}

public enum ImportMode: String, CaseIterable, Sendable {
    case merge
    case overwrite

    public var title: String {
        switch self {
        case .merge: return "智能合并（推荐）"
        case .overwrite: return "全量覆盖（自动备份当前账本）"
        }
    }
}

public enum LedgerStoreError: LocalizedError, Sendable {
    case corruptedFile(backupPath: String)
    case invalidDocument(String)
    case fileTooLarge
    case diskChangedDuringImport(LedgerDocument)

    public var errorDescription: String? {
        switch self {
        case .corruptedFile(let path):
            return "本地账本文件格式损坏，已隔离副本至 quarantine/\(path)。"
        case .invalidDocument(let msg):
            return msg
        case .fileTooLarge:
            return "文件超过 25MB 限制，无法直接导入普通 JSON。若原账本含较多凭证照片，请改用「加密备份（.ledger3）」恢复。"
        case .diskChangedDuringImport:
            return "预览期间账本有新记录写入（如快捷指令），已为您刷新预览。"
        }
    }
}

public struct DeletedBookRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let deletedAt: Double
    public let transactionCount: Int
    public let accountCount: Int
    public let backupCount: Int
    public let quarantineCount: Int
}

public struct BookSummary: Equatable, Sendable {
    public let id: String
    public let name: String
    public let transactionCount: Int
    public let accountCount: Int
    public let backupCount: Int
    public let quarantineCount: Int
    public let hasLedgerFile: Bool
}

public enum BookDirectoryManager {
    static let bookKey = "ledger.book"
    static let bookNamesKey = "ledger.booknames"
    static let deletedBooksKey = "ledger.deletedBooks"

    public static var defaultRootDirectory: URL {
        #if LEDGER_TESTING
        if let path = ProcessInfo.processInfo.environment["LEDGER_TEST_ROOT"] { return URL(fileURLWithPath: path, isDirectory: true) }
        return FileManager.default.temporaryDirectory.appendingPathComponent("ledger-testing-\(ProcessInfo.processInfo.processIdentifier)",isDirectory:true)
        #else
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("记账", isDirectory: true)
        #endif
    }

    public static func activeBooksRoot(in root: URL) -> URL {
        root.appendingPathComponent("books", isDirectory: true)
    }

    public static func deletedBooksRoot(in root: URL) -> URL {
        root.appendingPathComponent("deleted_books", isDirectory: true)
    }

    public static func loadDeletedBooks(from defaults: UserDefaults = .standard) -> [DeletedBookRecord] {
        guard let data = defaults.data(forKey: deletedBooksKey),
              let list = try? JSONDecoder().decode([DeletedBookRecord].self, from: data) else {
            return []
        }
        return list
    }

    public static func saveDeletedBooks(_ list: [DeletedBookRecord], to defaults: UserDefaults = .standard) throws {
        let data = try JSONEncoder().encode(list)
        defaults.set(data, forKey: deletedBooksKey)
    }

    public static func deletedBookIds(from defaults: UserDefaults = .standard) -> Set<String> {
        Set(loadDeletedBooks(from: defaults).map { UUID(uuidString: $0.id)?.uuidString ?? $0.id })
    }

    /// Strict validator ensuring only registered canonical sub-book UUIDs can be moved or deleted.
    /// Never permits empty ID (main book), path separators, parent traversal, or unregistered IDs.
    public static func validatedSubBookUUID(_ rawId: String, registeredIds: Set<String>) throws -> UUID {
        let trimmed = rawId.trimmingCharacters(in: .whitespacesAndNewlines)
        let canonicalRegistered = Set(registeredIds.map { UUID(uuidString: $0)?.uuidString ?? $0 })
        guard !trimmed.isEmpty,
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains(".."),
              let uuid = UUID(uuidString: trimmed),
              canonicalRegistered.contains(uuid.uuidString) else {
            throw LedgerStoreError.invalidDocument("仅允许对已登记的有效副账本执行此操作，禁止操作主账本或无效路径")
        }
        return uuid
    }

    public static func subBookDirectory(uuid: UUID, in root: URL, deleted: Bool = false) throws -> URL {
        let parent = (deleted ? deletedBooksRoot(in: root) : activeBooksRoot(in: root)).standardizedFileURL
        let target = parent.appendingPathComponent(uuid.uuidString, isDirectory: true).standardizedFileURL
        guard target.deletingLastPathComponent().path == parent.path,
              target.path != root.standardizedFileURL.path else {
            throw LedgerStoreError.invalidDocument("检测到非法账本目录路径，已中止操作")
        }
        return target
    }

    public static func storeDirectory(forBookId id: String, in root: URL, defaults: UserDefaults = .standard) -> URL {
        let deleted = deletedBookIds(from: defaults)
        guard !id.isEmpty,
              let uuid = UUID(uuidString: id),
              !deleted.contains(uuid.uuidString),
              let dir = try? subBookDirectory(uuid: uuid, in: root, deleted: false) else {
            return root
        }
        return dir
    }

    public static func inspectBook(id: String, name: String, in root: URL, deleted: Bool = false) -> BookSummary {
        let dir: URL
        if id.isEmpty {
            dir = root
        } else if let uuid = UUID(uuidString: id),
                  let sub = try? subBookDirectory(uuid: uuid, in: root, deleted: deleted) {
            dir = sub
        } else {
            return BookSummary(id: id, name: name, transactionCount: 0, accountCount: 0, backupCount: 0, quarantineCount: 0, hasLedgerFile: false)
        }
        let fm = FileManager.default
        let stateURL = dir.appendingPathComponent("ledger.json")
        let hasFile = fm.fileExists(atPath: stateURL.path)
        var txCount = 0
        var accCount = 0
        if hasFile, let data = try? Data(contentsOf: stateURL),
           let doc = try? JSONDecoder().decode(LedgerDocument.self, from: data) {
            txCount = doc.transactions.count
            accCount = doc.accounts.count
        }
        let backupsDir = dir.appendingPathComponent("backups", isDirectory: true)
        let quarantineDir = dir.appendingPathComponent("quarantine", isDirectory: true)
        let backupCount = (try? fm.contentsOfDirectory(atPath: backupsDir.path).filter { $0.hasSuffix(".json") }.count) ?? 0
        let quarantineCount = (try? fm.contentsOfDirectory(atPath: quarantineDir.path).filter { $0.hasSuffix(".json") }.count) ?? 0
        return BookSummary(
            id: id,
            name: name,
            transactionCount: txCount,
            accountCount: accCount,
            backupCount: backupCount,
            quarantineCount: quarantineCount,
            hasLedgerFile: hasFile
        )
    }

    public static func moveSubBookToDeleted(uuid: UUID, in root: URL) throws {
        let fm = FileManager.default
        let src = try subBookDirectory(uuid: uuid, in: root, deleted: false)
        let dst = try subBookDirectory(uuid: uuid, in: root, deleted: true)
        try fm.createDirectory(at: deletedBooksRoot(in: root), withIntermediateDirectories: true)
        if fm.fileExists(atPath: dst.path) {
            throw LedgerStoreError.invalidDocument("最近删除目录已存在同编号账本，请先核对恢复或清理")
        }
        if fm.fileExists(atPath: src.path) {
            try fm.moveItem(at: src, to: dst)
        } else {
            try fm.createDirectory(at: dst, withIntermediateDirectories: true)
        }
    }

    public static func restoreSubBookFromDeleted(uuid: UUID, in root: URL) throws {
        let fm = FileManager.default
        let src = try subBookDirectory(uuid: uuid, in: root, deleted: true)
        let dst = try subBookDirectory(uuid: uuid, in: root, deleted: false)
        try fm.createDirectory(at: activeBooksRoot(in: root), withIntermediateDirectories: true)
        if fm.fileExists(atPath: dst.path) {
            throw LedgerStoreError.invalidDocument("活跃账本目录中已存在同编号账本，已中止恢复以避免覆盖")
        }
        if fm.fileExists(atPath: src.path) {
            try fm.moveItem(at: src, to: dst)
        }
    }

    public static func permanentlyRemoveDeletedSubBook(uuid: UUID, in root: URL) throws {
        let fm = FileManager.default
        let target = try subBookDirectory(uuid: uuid, in: root, deleted: true)
        guard target.deletingLastPathComponent().path == deletedBooksRoot(in: root).standardizedFileURL.path else {
            throw LedgerStoreError.invalidDocument("禁止删除最近删除目录之外的任何路径")
        }
        if fm.fileExists(atPath: target.path) {
            try fm.removeItem(at: target)
        }
    }

    public static func exportJSONData(forDeletedUUID uuid: UUID, in root: URL) throws -> Data {
        let dir = try subBookDirectory(uuid: uuid, in: root, deleted: true)
        let file = dir.appendingPathComponent("ledger.json")
        if FileManager.default.fileExists(atPath: file.path) {
            return try Data(contentsOf: file)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(LedgerDocument.empty())
    }
}

/// Thread-safe, actor-isolated atomic file store for `ledger.json`, rotating healthy backups, and isolated quarantine.
public actor LedgerStore {
    public static let shared = LedgerStore()
    static var current: LedgerStore {
        let defaults = UserDefaults.standard
        guard let id = defaults.string(forKey: BookDirectoryManager.bookKey),
              let uuid = UUID(uuidString: id),
              !BookDirectoryManager.deletedBookIds(from: defaults).contains(id),
              !BookDirectoryManager.deletedBookIds(from: defaults).contains(uuid.uuidString) else {
            return shared
        }
        return LedgerStore(baseDirectory: BookDirectoryManager.storeDirectory(forBookId: uuid.uuidString, in: BookDirectoryManager.defaultRootDirectory, defaults: defaults))
    }

    private let baseDirectory: URL
    private let stateURL: URL
    private let backupsDirectory: URL
    private let quarantineDirectory: URL
    private let maxBackups = 20
    private let maxQuarantines = 10
    public static let plainImportLimitBytes = 25 * 1024 * 1024
    private let maxImportBytes = LedgerStore.plainImportLimitBytes
    private var lastDailyBackupDay: String?

    public init(baseDirectory: URL? = nil) {
        let dir = baseDirectory ?? BookDirectoryManager.defaultRootDirectory
        self.baseDirectory = dir
        self.stateURL = dir.appendingPathComponent("ledger.json")
        self.backupsDirectory = dir.appendingPathComponent("backups", isDirectory: true)
        self.quarantineDirectory = dir.appendingPathComponent("quarantine", isDirectory: true)
    }

    public func ledgerFileURL() -> URL {
        stateURL
    }

    public func quarantineDirectoryURL() -> URL {
        quarantineDirectory
    }

    public func ledgerModificationDate() -> Date? {
        let vals = try? stateURL.resourceValues(forKeys: [.contentModificationDateKey])
        return vals?.contentModificationDate
    }

    public func storageMetrics(for doc: LedgerDocument) -> LedgerStorageMetrics {
        let encodedSize = (try? encodeDocument(doc).count) ?? ((try? Data(contentsOf: stateURL).count) ?? 0)
        var receiptCount = 0
        var receiptBytes = 0
        for tx in doc.transactions {
            if let r = tx.receipt, !r.isEmpty {
                receiptCount += 1
                receiptBytes += r.utf8.count
            }
        }
        return LedgerStorageMetrics(
            jsonByteCount: encodedSize,
            receiptCount: receiptCount,
            receiptBase64ByteCount: receiptBytes,
            backupCount: listBackups().count,
            quarantineCount: listQuarantineFiles().count,
            maxImportBytes: maxImportBytes
        )
    }

    public func load() throws -> LedgerDocument {
        let fm = FileManager.default
        if !fm.fileExists(atPath: stateURL.path) {
            return LedgerDocument.empty()
        }
        let data = try Data(contentsOf: stateURL)
        do {
            return try decodeDocument(from: data, external: false)
        } catch {
            // Quarantine corrupted file OUTSIDE `backups/` with SHA-256 content dedup so repeated relaunches
            // can NEVER pollute or evict the 20 healthy snapshots.
            let quarantineName = try quarantineCorruptedData(data)
            throw LedgerStoreError.corruptedFile(backupPath: quarantineName)
        }
    }

    private func quarantineCorruptedData(_ data: Data) throws -> String {
        let fm = FileManager.default
        let digest = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
        let quarantineName = "corrupted-\(digest).json"
        try fm.createDirectory(at: quarantineDirectory, withIntermediateDirectories: true)
        let dest = quarantineDirectory.appendingPathComponent(quarantineName)
        if !fm.fileExists(atPath: dest.path) {
            try data.write(to: dest, options: .atomic)
            try? fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: dest.path)
            rotateQuarantine()
        }
        return quarantineName
    }

    public func save(_ document: LedgerDocument, autoDailySnapshot: Bool = true) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: baseDirectory, withIntermediateDirectories: true)

        if autoDailySnapshot {
            let today = LedgerDate.todayISO()
            let marker = baseDirectory.appendingPathComponent(".snapshot-day")
            if lastDailyBackupDay != today, fm.fileExists(atPath: stateURL.path),
               (try? String(contentsOf: marker, encoding: .utf8)) != today {
                _ = try createBackup(reason: "每日自动快照")
                try? today.write(to: marker, atomically: true, encoding: .utf8)
                lastDailyBackupDay = today
            }
        }

        let data = try encodeDocument(document)
        let tmp = baseDirectory.appendingPathComponent(".ledger-\(UUID().uuidString).tmp")
        do {
            try data.write(to: tmp, options: .atomic)
            if fm.fileExists(atPath: stateURL.path) {
                _ = try fm.replaceItemAt(stateURL, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: stateURL)
            }
            try? fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: stateURL.path)
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
    }

    @discardableResult
    public func createBackup(reason: String, document: LedgerDocument? = nil) throws -> BackupInfo {
        let fm = FileManager.default
        try fm.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)

        let data: Data
        if let doc = document {
            data = try encodeDocument(doc)
        } else if fm.fileExists(atPath: stateURL.path) {
            data = try Data(contentsOf: stateURL)
        } else {
            data = try encodeDocument(LedgerDocument.empty())
        }

        let safeReason = reason
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let filename = "ledger-\(timestampSlug())-\(safeReason.isEmpty ? "备份" : safeReason).json"
        let dest = backupsDirectory.appendingPathComponent(filename)
        try data.write(to: dest, options: .atomic)
        try? fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: dest.path)

        rotateBackups()
        return BackupInfo(url: dest, filename: filename, reason: safeReason, createdAt: Date(), byteCount: data.count)
    }

    public func listBackups() -> [BackupInfo] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: backupsDirectory,
            includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return urls
            .filter { $0.pathExtension.lowercased() == "json" && !$0.lastPathComponent.hasPrefix("corrupted-") }
            .compactMap { url in
                let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .fileSizeKey])
                let date = values?.contentModificationDate ?? values?.creationDate ?? Date.distantPast
                let size = values?.fileSize ?? 0
                let name = url.lastPathComponent
                let reason = parseReason(from: name)
                return BackupInfo(url: url, filename: name, reason: reason, createdAt: date, byteCount: size)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    public func listQuarantineFiles() -> [URL] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: quarantineDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return urls
            .filter { $0.pathExtension.lowercased() == "json" }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
    }

    public func loadBackup(_ info: BackupInfo) throws -> LedgerDocument {
        let data = try Data(contentsOf: info.url)
        return try decodeDocument(from: data, external: false)
    }

    public func deleteBackup(_ info: BackupInfo) throws {
        try FileManager.default.removeItem(at: info.url)
    }

    private func rotateBackups() {
        let all = listBackups()
        guard all.count > maxBackups else { return }
        for old in all.dropFirst(maxBackups) {
            try? FileManager.default.removeItem(at: old.url)
        }
    }

    private func rotateQuarantine() {
        let all = listQuarantineFiles()
        guard all.count > maxQuarantines else { return }
        for old in all.dropFirst(maxQuarantines) {
            try? FileManager.default.removeItem(at: old)
        }
    }

    // MARK: - Codec & Validation

    public func encodeDocument(_ document: LedgerDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(document)
    }

    public func decodeDocument(from data: Data, external: Bool = true) throws -> LedgerDocument {
        guard !external || data.count <= maxImportBytes else {
            throw LedgerStoreError.fileTooLarge
        }
        guard let rawObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawTxs = rawObject["transactions"] as? [Any] else {
            throw LedgerStoreError.invalidDocument("这不是有效的账本 JSON 文件（缺少 transactions 数组）。")
        }
        if let meta = rawObject["meta"] as? [String: Any],
           let schema = meta["schema"] as? Int, schema > 1 {
            throw LedgerStoreError.invalidDocument("该账本文件格式版本（schema \(schema)）高于当前应用支持范围，已暂停导入。")
        }
        let validTypes: Set<String> = ["expense", "income", "transfer"]
        for (idx, elem) in rawTxs.enumerated() {
            guard let obj = elem as? [String: Any] else {
                throw LedgerStoreError.invalidDocument("第 \(idx + 1) 笔流水不是有效的对象，已暂停导入。")
            }
            guard let rawType = obj["type"] as? String, validTypes.contains(rawType) else {
                let shown = obj["type"].map { String(describing: $0) } ?? "缺失"
                throw LedgerStoreError.invalidDocument("第 \(idx + 1) 笔流水包含无效或缺失的类型（\(shown)），已暂停导入。")
            }
            if let incVal = obj["include"], !(incVal is NSNull) {
                guard CFGetTypeID(incVal as CFTypeRef) == CFBooleanGetTypeID() else {
                    throw LedgerStoreError.invalidDocument("第 \(idx + 1) 笔流水的计入标记（include）类型无效，应为布尔值 true/false，已暂停导入。")
                }
            }
        }
        let decoder = JSONDecoder()
        var doc: LedgerDocument
        do {
            doc = try decoder.decode(LedgerDocument.self, from: data)
        } catch let err as DecodingError {
            throw LedgerStoreError.invalidDocument(Self.describeDecodingError(err))
        }
        try Self.validate(doc)
        sanitize(&doc)
        doc.reconcileOffsets(Set(doc.transactions.compactMap(\.refundForTxId)))
        return doc
    }

    private static func describeDecodingError(_ error: DecodingError) -> String {
        func formatPath(_ path: [CodingKey]) -> String {
            guard !path.isEmpty else { return "根节点" }
            return path.map { key in
                if let idx = key.intValue { return "[\(idx)]" }
                return key.stringValue
            }.joined(separator: ".")
        }
        switch error {
        case .keyNotFound(let key, let ctx):
            let p = formatPath(ctx.codingPath + [key])
            return "账本字段「\(p)」缺少必要内容，已拒绝导入以保护原有数据。"
        case .typeMismatch(_, let ctx):
            let p = formatPath(ctx.codingPath)
            return "账本字段「\(p)」数据类型不匹配，已拒绝导入以保护原有数据。"
        case .valueNotFound(_, let ctx):
            let p = formatPath(ctx.codingPath)
            return "账本字段「\(p)」为空值，已拒绝导入以保护原有数据。"
        case .dataCorrupted(let ctx):
            let p = formatPath(ctx.codingPath)
            return "账本字段「\(p)」内容损坏（\(ctx.debugDescription)），已拒绝导入。"
        @unknown default:
            return "账本数据格式无法解析，已拒绝导入以保护原有数据。"
        }
    }

    private func sanitize(_ doc: inout LedgerDocument) {
        var incSet = Set(doc.incomeCategories)
        var expSet = Set(doc.expenseCategories.map(\.name))
        for tx in doc.transactions {
            switch tx.type {
            case .income:
                if !doc.plan.archivedIncomes.contains(tx.category) && !tx.category.isEmpty && !incSet.contains(tx.category) {
                    doc.incomeCategories.append(tx.category)
                    incSet.insert(tx.category)
                }
            case .expense:
                if !doc.plan.archivedExpenses.contains(tx.category) && !tx.category.isEmpty && !expSet.contains(tx.category) {
                    doc.expenseCategories.append(ExpenseCategory(name: tx.category, budget: 0))
                    expSet.insert(tx.category)
                }
            case .transfer:
                break
            }
        }
    }

    static func validate(_ doc: LedgerDocument) throws {
        let accounts = Set(doc.accounts.map(\.id))
        let pocketEntryIds = doc.plan.pockets.flatMap { $0.entries.map(\.id) }
        let ids = [doc.transactions.map(\.id), doc.accounts.map(\.id), doc.goals.map(\.id),
                   doc.allocations.map(\.id), doc.templates.map(\.id), doc.recurringRules.map(\.id),
                   doc.expenseCategories.map(\.name), doc.incomeCategories, doc.plan.loans.map(\.id),
                   doc.plan.pockets.map(\.id), pocketEntryIds]
        guard ids.allSatisfy({ !($0.contains("")) && Set($0).count == $0.count }),
              doc.transactions.allSatisfy({ row in
                  accounts.contains(row.accountId) && row.amount > 0 && row.amount <= 9_999_999_999.99 &&
                  (row.type != .transfer || (row.accountId != row.toAccountId && accounts.contains(row.toAccountId ?? ""))) &&
                  LedgerDate.date(from: row.date).map({ LedgerDate.isoString(from: $0) == row.date }) == true
              }),
              doc.plan.loans.allSatisfy({ loan in
                  let historyIndices = (loan.lockedHistory ?? []).map(\.index)
                  let historyValid = historyIndices.allSatisfy({ $0 >= 0 }) && Set(historyIndices).count == historyIndices.count
                  return (1...600).contains(loan.term) && loan.principal > 0 && loan.installment > 0 &&
                  (1...31).contains(loan.day) &&
                  (accounts.isEmpty || accounts.contains(loan.account)) &&
                  LedgerDate.date(from: loan.start) != nil &&
                  historyValid
              }),
              doc.recurringRules.allSatisfy({ (1...31).contains($0.dayOfMonth) && $0.amount > 0 }),
              doc.plan.extraDays.allSatisfy({ (1...31).contains($0) }),
              doc.goals.allSatisfy({ (0...999_999_999_999).contains($0.monthlyCents ?? 0) }),
              doc.allocations.allSatisfy({ (0...10000).contains($0.share ?? 0) }),
              (1...31).contains(doc.plan.salary), (1...31).contains(doc.plan.bonus)
        else { throw LedgerStoreError.invalidDocument("账本有重复编号、无效日期、金额或账户关联，已停止写入") }
    }

    // App and App Intents coordinate independent readers with an advisory file lock.
    private func exclusive<T>(_ action: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        let fd = open(baseDirectory.appendingPathComponent(".ledger.lock").path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { throw LedgerStoreError.invalidDocument("无法打开账本锁") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw LedgerStoreError.invalidDocument("账本忙，请重试") }
        defer { flock(fd, LOCK_UN) }
        return try action()
    }

    func repair(_ target: LedgerDocument) throws {
        try exclusive {
            try Self.validate(target)
            let fm = FileManager.default
            if fm.fileExists(atPath: stateURL.path), let existingData = try? Data(contentsOf: stateURL) {
                if let healthyDoc = try? decodeDocument(from: existingData, external: false) {
                    _ = try createBackup(reason: "恢复前原件", document: healthyDoc)
                } else {
                    _ = try quarantineCorruptedData(existingData)
                }
            }
            try save(target, autoDailySnapshot: false)
        }
    }

    func appendIntent(_ t: Transaction, candidates: [Account], deletedBookIds: Set<String>? = nil) throws -> LedgerDocument {
        // Prevent Shortcut/Intent writes from recreating a ghost directory for a soft-deleted sub-book.
        let stdBase = baseDirectory.standardizedFileURL
        if stdBase.deletingLastPathComponent().lastPathComponent == "books",
           let subUUID = UUID(uuidString: stdBase.lastPathComponent),
           (deletedBookIds ?? BookDirectoryManager.deletedBookIds()).contains(subUUID.uuidString) {
            throw LedgerStoreError.invalidDocument("该副账本已移入最近删除，已中止快捷记账写入")
        }
        return try exclusive {
            var current = try load()
            for a in candidates where current.account(by: a.id) == nil && a.name == "默认账户" && current.activeAccounts.isEmpty {
                current.accounts.append(a)
            }
            guard current.validAccounts(t.accountId, t.toAccountId, t.type), t.amount > 0,
                  t.amount <= 999_999_999.99 else {
                throw LedgerStoreError.invalidDocument("金额或账户不可用，请重新选择")
            }
            if !current.transactions.contains(where: { $0.id == t.id }) {
                var candidate = current.transactions
                candidate.append(t)
                if let conflictMsg = current.validateRefundInvariants(for: candidate) {
                    throw LedgerStoreError.invalidDocument(conflictMsg)
                }
                current.transactions = candidate
                sanitize(&current)
                try Self.validate(current)
                try save(current)
            }
            return current
        }
    }

    func commit(_ doc: LedgerDocument, baseline: LedgerDocument, reason: String? = nil) throws -> LedgerDocument {
        try exclusive {
            let disk = try load()
            var target = doc
            if disk != baseline {
                // Only auto-rebase append-only shortcut writes. Other conflicts need an explicit reload.
                let known = Set(baseline.transactions.map(\.id))
                guard reason == nil, disk.transactions.filter({known.contains($0.id)}) == baseline.transactions,
                      disk.accounts.starts(with: baseline.accounts), disk.plan == baseline.plan,
                      disk.allocations == baseline.allocations, disk.goals == baseline.goals,
                      disk.deletedIds == baseline.deletedIds, disk.settings == baseline.settings,
                      disk.recurringRules == baseline.recurringRules, disk.templates == baseline.templates,
                      disk.categoryStyles == baseline.categoryStyles, disk.incomeCategories.starts(with: baseline.incomeCategories),
                      disk.expenseCategories.starts(with: baseline.expenseCategories)
                else { throw LedgerStoreError.invalidDocument("其他入口更新了账本，请先导出未保存副本，再重新载入") }
                target.absorbAppends(disk, since: baseline)
            }
            try Self.validate(target)
            sanitize(&target)
            target.reconcileOffsets(Set(target.transactions.compactMap(\.refundForTxId)))
            if let reason { _ = try createBackup(reason: reason, document: disk) }
            try save(target, autoDailySnapshot: reason == nil)
            return target
        }
    }

    /// Atomic import commit verified against the exact disk snapshot seen when building the import preview.
    func commitImport(_ doc: LedgerDocument, expectedBaseline: LedgerDocument, reason: String) throws -> LedgerDocument {
        try exclusive {
            let disk = try load()
            guard disk == expectedBaseline else {
                throw LedgerStoreError.diskChangedDuringImport(disk)
            }
            var target = doc
            try Self.validate(target)
            sanitize(&target)
            target.reconcileOffsets(Set(target.transactions.compactMap(\.refundForTxId)))
            _ = try createBackup(reason: reason, document: disk)
            try save(target, autoDailySnapshot: false)
            return target
        }
    }

    public static func analyzeImport(incoming: LedgerDocument, current: LedgerDocument, sourceName: String, preview: LedgerDocument? = nil, asOf: String = LedgerDate.todayISO()) -> ImportDiff {
        let mergeReport = mergeWithReport(incoming: incoming, into: current)
        let merged = preview ?? mergeReport.document
        let old = Dictionary(uniqueKeysWithValues: current.transactions.map { ($0.id, $0) })
        let mergedById = Dictionary(uniqueKeysWithValues: merged.transactions.map { ($0.id, $0) })
        let ids = Set(merged.transactions.map(\.id))
        let newCount = merged.transactions.filter { old[$0.id] == nil }.count
        let updated = merged.transactions.filter { old[$0.id] != nil && old[$0.id] != $0 }.count

        var idRemap: [String: String] = [:]
        for acc in incoming.accounts {
            if !current.accounts.contains(where: { $0.id == acc.id }),
               let match = current.accounts.first(where: { $0.name == acc.name && $0.bank == acc.bank && $0.tail == acc.tail }) {
                idRemap[acc.id] = match.id
            }
        }
        var legacyFingerprints = Dictionary(grouping: current.transactions, by: fingerprint(of:)).mapValues { $0.count }
        var legacyRefundBaseFingerprints = Dictionary(
            grouping: current.transactions.filter { $0.refundForTxId != nil || $0.offsetExpenseCategory != nil },
            by: baseFingerprint(of:)
        ).mapValues { $0.count }
        var unchangedCount = 0
        var blockedByDeletionCount = 0
        for var tx in incoming.transactions {
            tx.accountId = idRemap[tx.accountId] ?? tx.accountId
            if let to = tx.toAccountId { tx.toAccountId = idRemap[to] ?? to }
            if let mergedRow = mergedById[tx.id] {
                if let oldRow = old[tx.id], oldRow == mergedRow {
                    unchangedCount += 1
                }
            } else if isSequentialLegacyId(tx.id) {
                let fp = fingerprint(of: tx)
                if legacyFingerprints[fp, default: 0] > 0 {
                    legacyFingerprints[fp, default: 0] -= 1
                    unchangedCount += 1
                } else if tx.refundForTxId == nil && tx.offsetExpenseCategory == nil {
                    let bfp = baseFingerprint(of: tx)
                    if legacyRefundBaseFingerprints[bfp, default: 0] > 0 {
                        legacyRefundBaseFingerprints[bfp, default: 0] -= 1
                        unchangedCount += 1
                    }
                }
            } else if current.deletedIds[tx.id] != nil || incoming.deletedIds[tx.id] != nil {
                blockedByDeletionCount += 1
            }
        }

        let dates = incoming.transactions.map(\.date).sorted()
        let range = dates.first.map { $0 + " 至 " + (dates.last ?? $0) } ?? "无流水日期"

        // Summarize plan-level changes transparently for ImportPreviewSheet
        var planChanges: [String] = []
        let oldLoanIds = Set(current.plan.loans.map(\.id))
        let newLoanIds = Set(merged.plan.loans.map(\.id))
        for loan in merged.plan.loans where !oldLoanIds.contains(loan.id) {
            planChanges.append("新增贷款计划：\(loan.name)")
        }
        for loan in merged.plan.loans where oldLoanIds.contains(loan.id) {
            if let oldLoan = current.plan.loans.first(where: { $0.id == loan.id }), oldLoan != loan {
                if oldLoan.payoff == nil && loan.payoff != nil {
                    planChanges.append("贷款已提前结清：\(loan.name)")
                } else {
                    planChanges.append("更新贷款计划：\(loan.name)")
                }
            }
        }
        for loan in current.plan.loans where !newLoanIds.contains(loan.id) {
            planChanges.append("移除贷款计划：\(loan.name)")
        }
        let oldPocketIds = Set(current.plan.pockets.map(\.id))
        let newPocketIds = Set(merged.plan.pockets.map(\.id))
        for p in merged.plan.pockets where !oldPocketIds.contains(p.id) {
            planChanges.append("新增储蓄计划：\(p.name)")
        }
        for p in current.plan.pockets where !newPocketIds.contains(p.id) {
            planChanges.append("移除储蓄计划：\(p.name)")
        }
        let oldDistIds = Set(current.plan.distributions.map(\.id))
        let newDistIds = Set(merged.plan.distributions.map(\.id))
        for d in merged.plan.distributions where !oldDistIds.contains(d.id) {
            planChanges.append("新增分配规则：\(d.name)")
        }
        for d in current.plan.distributions where !newDistIds.contains(d.id) {
            planChanges.append("移除分配规则：\(d.name)")
        }
        if merged.plan.salary != current.plan.salary || merged.plan.bonus != current.plan.bonus {
            planChanges.append("发薪日变更：\(current.plan.salary)/\(current.plan.bonus) 日 → \(merged.plan.salary)/\(merged.plan.bonus) 日")
        }
        if merged.plan.firstLimit != current.plan.firstLimit || merged.plan.secondLimit != current.plan.secondLimit {
            planChanges.append("阶段消费上限有调整")
        }
        if mergeReport.detachedDuplicateLoanLinks > 0 {
            planChanges.append("检测到 \(mergeReport.detachedDuplicateLoanLinks) 处同一贷款期次重复关联，合并时保留最新一条并解除较早重复关联（原流水保留）")
        }

        // Warn when incoming backup is older than 180-day tombstone window
        var oldBackupWarning: String? = nil
        let newestIncomingTs = max(
            incoming.transactions.compactMap { $0.updatedAt ?? $0.createdAt }.max() ?? 0,
            incoming.plan.revisions.values.max() ?? 0
        )
        let nowTs = Date().timeIntervalSince1970
        if newestIncomingTs > 0 && (nowTs - newestIncomingTs) > 180 * 86400 && !current.transactions.isEmpty {
            oldBackupWarning = "该备份距今已超过 180 天，超过删除墓碑保留期，合并可能带回历史已删记录；建议新建独立账本导入核对。"
        } else if let latestDateStr = dates.last,
                  let latestDate = LedgerDate.date(from: latestDateStr),
                  Date().timeIntervalSince(latestDate) > 180 * 86400,
                  newestIncomingTs == 0,
                  !current.transactions.isEmpty {
            oldBackupWarning = "该文件最新日期距今超过 180 天，建议先新建独立账本导入预览。"
        }

        return ImportDiff(
            sourceName: sourceName,
            incomingTransactionCount: incoming.transactions.count,
            newTransactionsCount: newCount,
            updatedTransactionsCount: updated,
            unchangedTransactionsCount: unchangedCount,
            currentTransactionCount: current.transactions.count,
            newAccountsCount: merged.accounts.count - current.accounts.count,
            incomingAllocationsCount: incoming.allocations.count,
            incomingGoalsCount: incoming.goals.count,
            dateRangeText: range,
            deletions: current.transactions.filter { !ids.contains($0.id) },
            balanceChange: MoneyMath.round2(LedgerCalculator.netWorth(in: merged, asOf: asOf) - LedgerCalculator.netWorth(in: current, asOf: asOf)),
            futureBalanceChange: MoneyMath.round2(LedgerCalculator.netWorth(in: merged) - LedgerCalculator.netWorth(in: current)),
            refundConflicts: merged.refundConflicts(),
            overwriteRefundConflicts: incoming.refundConflicts(),
            blockedByDeletionCount: blockedByDeletionCount,
            planChanges: planChanges,
            oldBackupWarning: oldBackupWarning
        )
    }

    public static func merge(incoming: LedgerDocument, into current: LedgerDocument) -> LedgerDocument {
        mergeWithReport(incoming: incoming, into: current).document
    }

    static func mergeWithReport(incoming: LedgerDocument, into current: LedgerDocument) -> (document: LedgerDocument, detachedDuplicateLoanLinks: Int) {
        var result = current

        // 1. Merge accounts (map incoming IDs to existing IDs if matched by id or exact identity).
        var idRemap: [String: String] = [:]
        for acc in incoming.accounts {
            if let idx = result.accounts.firstIndex(where: { $0.id == acc.id }) {
                var merged = result.accounts[idx]
                if merged.bank.isEmpty && !acc.bank.isEmpty { merged.bank = acc.bank }
                if merged.tail.isEmpty && !acc.tail.isEmpty { merged.tail = acc.tail }
                if merged.initialBalance == nil, let initBal = acc.initialBalance { merged.initialBalance = initBal }
                if merged.creditLimit == nil, let lim = acc.creditLimit { merged.creditLimit = lim }
                if merged.statementDay == nil, let sd = acc.statementDay { merged.statementDay = sd }
                if merged.dueDay == nil, let dd = acc.dueDay { merged.dueDay = dd }
                result.accounts[idx] = merged
            } else if let existingByName = result.accounts.first(where: { $0.name == acc.name && $0.bank == acc.bank && $0.tail == acc.tail }) {
                idRemap[acc.id] = existingByName.id
            } else {
                result.accounts.append(acc)
            }
        }

        // 2. Merge archived category sets FIRST so archived categories never resurrect from older devices.
        let allArchivedExpenses = current.plan.archivedExpenses.union(incoming.plan.archivedExpenses)
        let allArchivedIncomes = current.plan.archivedIncomes.union(incoming.plan.archivedIncomes)
        var resolvedArchivedExpenses: Set<String> = []
        for cat in allArchivedExpenses {
            let addTs = max(current.plan.revisions["cat:exp:add:\(cat)"] ?? 0, incoming.plan.revisions["cat:exp:add:\(cat)"] ?? 0)
            let delTs = max(current.plan.revisions["cat:exp:del:\(cat)"] ?? 0, incoming.plan.revisions["cat:exp:del:\(cat)"] ?? 0)
            if addTs == 0 || delTs >= addTs {
                resolvedArchivedExpenses.insert(cat)
            }
        }
        var resolvedArchivedIncomes: Set<String> = []
        for cat in allArchivedIncomes {
            let addTs = max(current.plan.revisions["cat:inc:add:\(cat)"] ?? 0, incoming.plan.revisions["cat:inc:add:\(cat)"] ?? 0)
            let delTs = max(current.plan.revisions["cat:inc:del:\(cat)"] ?? 0, incoming.plan.revisions["cat:inc:del:\(cat)"] ?? 0)
            if addTs == 0 || delTs >= addTs {
                resolvedArchivedIncomes.insert(cat)
            }
        }
        result.plan.archivedExpenses = resolvedArchivedExpenses
        result.plan.archivedIncomes = resolvedArchivedIncomes

        // Merge categories, budgets & monthly total budget (excluding archived categories).
        if result.settings.monthlyTotalBudget == nil, let incomingTotal = incoming.settings.monthlyTotalBudget, incomingTotal > 0 {
            result.settings.monthlyTotalBudget = incomingTotal
        }
        result.incomeCategories.removeAll { resolvedArchivedIncomes.contains($0) }
        for cat in incoming.incomeCategories where !resolvedArchivedIncomes.contains(cat) && !result.incomeCategories.contains(cat) {
            result.incomeCategories.append(cat)
        }
        result.expenseCategories.removeAll { resolvedArchivedExpenses.contains($0.name) }
        for exp in incoming.expenseCategories where !resolvedArchivedExpenses.contains(exp.name) {
            if let idx = result.expenseCategories.firstIndex(where: { $0.name == exp.name }) {
                if result.expenseCategories[idx].budget == 0 && exp.budget > 0 {
                    result.expenseCategories[idx].budget = exp.budget
                }
            } else {
                result.expenseCategories.append(exp)
            }
        }

        // 3. Merge tombstones (prune entries older than 180 days) & resolve transactions with Last-Write-Wins.
        let cutoff = Date().timeIntervalSince1970 - 180 * 86400
        var mergedDeleted: [String: Double] = [:]
        for (id, ts) in result.deletedIds where ts >= cutoff { mergedDeleted[id] = ts }
        for (id, ts) in incoming.deletedIds where ts >= cutoff {
            mergedDeleted[id] = max(mergedDeleted[id] ?? 0, ts)
        }
        result.deletedIds = mergedDeleted

        // Apply incoming tombstones to local records if deleted more recently than local edit.
        result.transactions.removeAll { tx in
            if let delTs = mergedDeleted[tx.id] {
                return delTs >= (tx.updatedAt ?? tx.createdAt ?? 0)
            }
            return false
        }
        // Merge custom category styles.
        for (catName, style) in incoming.categoryStyles where result.categoryStyles[catName] == nil {
            result.categoryStyles[catName] = style
        }

        var legacyCounts = Dictionary(grouping: result.transactions, by: fingerprint(of:)).mapValues { $0.count }
        var legacyRefundBaseCounts = Dictionary(
            grouping: result.transactions.filter { $0.refundForTxId != nil || $0.offsetExpenseCategory != nil },
            by: baseFingerprint(of:)
        ).mapValues { $0.count }
        var existingIdIndex = Dictionary(uniqueKeysWithValues: result.transactions.enumerated().map { ($1.id, $0) })
        var txIdRemap: [String: String] = [:]
        var appendedIndices: [Int] = []

        for rawTx in incoming.transactions {
            var tx = rawTx
            if let remapped = idRemap[tx.accountId] { tx.accountId = remapped }
            if let toId = tx.toAccountId, let remapped = idRemap[toId] { tx.toAccountId = remapped }

            // Respect deletion tombstone if record was deleted more recently.
            if let delTs = mergedDeleted[tx.id], delTs >= (tx.updatedAt ?? tx.createdAt ?? 0) {
                continue
            }

            let fp = fingerprint(of: tx)
            if isSequentialLegacyId(tx.id) {
                if legacyCounts[fp, default: 0] > 0 {
                    legacyCounts[fp, default: 0] -= 1
                    continue
                }
                if tx.refundForTxId == nil && tx.offsetExpenseCategory == nil {
                    let bfp = baseFingerprint(of: tx)
                    if legacyRefundBaseCounts[bfp, default: 0] > 0 {
                        legacyRefundBaseCounts[bfp, default: 0] -= 1
                        continue
                    }
                }
            }
            if let idx = existingIdIndex[tx.id] {
                if isSequentialLegacyId(tx.id) {
                    // Sequential ID collision from Excel import: give it a fresh UUID and record remap so linked refunds follow it.
                    let oldId = tx.id
                    let newId = "tx-" + UUID().uuidString.lowercased()
                    tx.id = newId
                    txIdRemap[oldId] = newId
                    result.transactions.append(tx)
                    appendedIndices.append(result.transactions.count - 1)
                } else {
                    // Last-Write-Wins arbitration based on `updatedAt` (falls back to incoming if timestamps equal/absent).
                    let existingTs = result.transactions[idx].updatedAt ?? result.transactions[idx].createdAt ?? 0
                    let incomingTs = tx.updatedAt ?? tx.createdAt ?? 0
                    if incomingTs >= existingTs {
                        result.transactions[idx] = tx
                    }
                }
            } else {
                result.transactions.append(tx)
                existingIdIndex[tx.id] = result.transactions.count - 1
                appendedIndices.append(result.transactions.count - 1)
            }
        }
        if !txIdRemap.isEmpty {
            for idx in appendedIndices {
                if let refId = result.transactions[idx].refundForTxId, let mapped = txIdRemap[refId] {
                    result.transactions[idx].refundForTxId = mapped
                }
            }
        }

        // 4. Granular Plan Merge (Sec 03.4): merge loans, pockets+entries, distributions, budgets, and notifications independently!
        func rev(_ doc: LedgerDocument, _ key: String, fallback: String? = nil) -> Double {
            if let v = doc.plan.revisions[key] { return v }
            if let fb = fallback, let v = doc.plan.revisions[fb] { return v }
            return 0
        }
        func newer(_ key: String, fallback: String? = nil) -> Bool {
            rev(incoming, key, fallback: fallback) > rev(current, key, fallback: fallback)
        }
        func deleted(_ id: String, revKey: String? = nil) -> Bool {
            guard let time = mergedDeleted[id] else { return false }
            let rk = revKey ?? id
            return time >= max(rev(incoming, rk, fallback: id), rev(current, rk, fallback: id))
        }

        var incomingPlan = incoming.plan
        incomingPlan.accounts = incomingPlan.accounts.map { idRemap[$0] ?? $0 }
        for i in incomingPlan.loans.indices {
            incomingPlan.loans[i].account = idRemap[incomingPlan.loans[i].account] ?? incomingPlan.loans[i].account
            if var hist = incomingPlan.loans[i].lockedHistory {
                for j in hist.indices {
                    if let acc = hist[j].account, let mapped = idRemap[acc] { hist[j].account = mapped }
                }
                incomingPlan.loans[i].lockedHistory = hist
            }
            if var revs = incomingPlan.loans[i].revisions {
                for j in revs.indices {
                    revs[j].account = idRemap[revs[j].account] ?? revs[j].account
                }
                incomingPlan.loans[i].revisions = revs
            }
            if var po = incomingPlan.loans[i].payoff {
                po.account = idRemap[po.account] ?? po.account
                if let mappedTxId = txIdRemap[po.txId] { po.txId = mappedTxId }
                incomingPlan.loans[i].payoff = po
            }
        }
        for i in incomingPlan.pockets.indices {
            if let id = incomingPlan.pockets[i].accountID {
                incomingPlan.pockets[i].accountID = idRemap[id] ?? id
            }
        }
        for i in incomingPlan.distributions.indices {
            incomingPlan.distributions[i].to = idRemap[incomingPlan.distributions[i].to] ?? incomingPlan.distributions[i].to
        }

        // 4a. Core payday settings (independent of loans/pockets/distributions/notify)
        if newer("planCore", fallback: "plan") {
            let coreChangedOnIncoming = incomingPlan.frequency != current.plan.frequency
                || incomingPlan.extraDays != current.plan.extraDays
                || incomingPlan.salary != current.plan.salary
                || incomingPlan.bonus != current.plan.bonus
                || incomingPlan.firstLimit != current.plan.firstLimit
                || incomingPlan.secondLimit != current.plan.secondLimit
                || incomingPlan.reserve != current.plan.reserve
                || incomingPlan.rollover != current.plan.rollover
                || incomingPlan.showCycle != current.plan.showCycle
                || incomingPlan.accounts != current.plan.accounts
                || incomingPlan.vehicle != current.plan.vehicle
                || incomingPlan.refundRestoresPhaseCap != current.plan.refundRestoresPhaseCap
                || incomingPlan.reserveSameDayPaydayBills != current.plan.reserveSameDayPaydayBills
                || incomingPlan.matchPaydayByCategory != current.plan.matchPaydayByCategory
                || incomingPlan.useCustomAccounts != current.plan.useCustomAccounts
                || incomingPlan.salaryRuleId != current.plan.salaryRuleId
                || incomingPlan.bonusRuleId != current.plan.bonusRuleId
                || incomingPlan.salaryTxIds != current.plan.salaryTxIds
                || incomingPlan.livingBudget != current.plan.livingBudget
            if coreChangedOnIncoming {
                result.plan.frequency = incomingPlan.frequency
                result.plan.extraDays = incomingPlan.extraDays
                result.plan.salary = incomingPlan.salary
                result.plan.bonus = incomingPlan.bonus
                result.plan.firstLimit = incomingPlan.firstLimit
                result.plan.secondLimit = incomingPlan.secondLimit
                result.plan.reserve = incomingPlan.reserve
                result.plan.rollover = incomingPlan.rollover
                result.plan.showCycle = incomingPlan.showCycle
                result.plan.accounts = incomingPlan.accounts
                result.plan.vehicle = incomingPlan.vehicle
                result.plan.refundRestoresPhaseCap = incomingPlan.refundRestoresPhaseCap
                result.plan.reserveSameDayPaydayBills = incomingPlan.reserveSameDayPaydayBills
                result.plan.matchPaydayByCategory = incomingPlan.matchPaydayByCategory
                result.plan.useCustomAccounts = incomingPlan.useCustomAccounts
                result.plan.salaryRuleId = incomingPlan.salaryRuleId
                result.plan.bonusRuleId = incomingPlan.bonusRuleId
                result.plan.salaryTxIds = incomingPlan.salaryTxIds
                result.plan.livingBudget = incomingPlan.livingBudget
            }
        }

        // 4b. Notification preferences (independent from financial plan)
        if newer("notify", fallback: "plan") {
            result.plan.remind = incomingPlan.remind
            result.plan.warnBudget = incomingPlan.warnBudget
        }

        // 4c. Loans merged independently by stable ID
        result.plan.loans.removeAll { deleted($0.id, revKey: "loan:\($0.id)") }
        for loan in incomingPlan.loans where !deleted(loan.id, revKey: "loan:\(loan.id)") {
            if let i = result.plan.loans.firstIndex(where: { $0.id == loan.id }) {
                if newer("loan:\(loan.id)", fallback: "plan") {
                    result.plan.loans[i] = loan
                }
            } else {
                result.plan.loans.append(loan)
            }
        }

        // 4d. Pockets merged independently by ID, unioning GoalPayment entries by ID
        result.plan.pockets.removeAll { deleted($0.id, revKey: "pocket:\($0.id)") }
        for pocket in incomingPlan.pockets where !deleted(pocket.id, revKey: "pocket:\(pocket.id)") {
            if let i = result.plan.pockets.firstIndex(where: { $0.id == pocket.id }) {
                var mergedPocket = newer("pocket:\(pocket.id)", fallback: "plan") ? pocket : result.plan.pockets[i]
                var entriesById: [String: GoalPayment] = [:]
                var orderedIds: [String] = []
                for e in result.plan.pockets[i].entries where !deleted(e.id) {
                    entriesById[e.id] = e
                    orderedIds.append(e.id)
                }
                for e in pocket.entries where !deleted(e.id) {
                    if entriesById[e.id] == nil {
                        orderedIds.append(e.id)
                        entriesById[e.id] = e
                    }
                }
                mergedPocket.entries = orderedIds.compactMap { entriesById[$0] }
                result.plan.pockets[i] = mergedPocket
            } else {
                var clean = pocket
                clean.entries.removeAll { deleted($0.id) }
                result.plan.pockets.append(clean)
            }
        }

        // 4e. Distributions merged independently by ID
        result.plan.distributions.removeAll { deleted($0.id, revKey: "dist:\($0.id)") }
        for dist in incomingPlan.distributions where !deleted(dist.id, revKey: "dist:\(dist.id)") {
            if let i = result.plan.distributions.firstIndex(where: { $0.id == dist.id }) {
                if newer("dist:\(dist.id)", fallback: "plan") {
                    result.plan.distributions[i] = dist
                }
            } else {
                result.plan.distributions.append(dist)
            }
        }

        // 4f. Monthly & category budget overrides merged per (month) / (month, category) key without resurrecting cleared overrides
        let allMonthlyKeys = Set(result.plan.monthly.keys).union(incomingPlan.monthly.keys)
        for ym in allMonthlyKeys {
            let revKey = "budget:m:\(ym)"
            let localRev = rev(current, revKey)
            if let val = incomingPlan.monthly[ym] {
                let localHas = result.plan.monthly[ym] != nil
                if (!localHas && localRev == 0) || newer(revKey, fallback: "plan") {
                    result.plan.monthly[ym] = val
                }
            } else if result.plan.monthly[ym] != nil && rev(incoming, revKey) > 0 && newer(revKey, fallback: "plan") {
                result.plan.monthly.removeValue(forKey: ym)
            }
        }
        let allCatMonths = Set(result.plan.byCategory.keys).union(incomingPlan.byCategory.keys)
        for ym in allCatMonths {
            let localMap = result.plan.byCategory[ym] ?? [:]
            let incomingMap = incomingPlan.byCategory[ym] ?? [:]
            let allCats = Set(localMap.keys).union(incomingMap.keys)
            for cat in allCats {
                let revKey = "budget:c:\(ym):\(cat)"
                let localRev = rev(current, revKey)
                if let val = incomingMap[cat] {
                    let localHas = localMap[cat] != nil
                    if (!localHas && localRev == 0) || newer(revKey, fallback: "plan") {
                        result.plan.byCategory[ym, default: [:]][cat] = val
                    }
                } else if localMap[cat] != nil && rev(incoming, revKey) > 0 && newer(revKey, fallback: "plan") {
                    result.plan.byCategory[ym]?.removeValue(forKey: cat)
                    if result.plan.byCategory[ym]?.isEmpty == true {
                        result.plan.byCategory.removeValue(forKey: ym)
                    }
                }
            }
        }

        result.plan.revisions.merge(incoming.plan.revisions, uniquingKeysWith: max)

        // 5. Goals, allocations, templates, recurring rules
        result.goals.removeAll { deleted($0.id) }
        result.allocations.removeAll { deleted($0.id) }
        result.templates.removeAll { deleted($0.id) }
        result.recurringRules.removeAll { deleted($0.id) }
        var allocLegacyCounts = Dictionary(grouping: result.allocations, by: allocationFingerprint(of:)).mapValues { $0.count }
        for var a in incoming.allocations where !deleted(a.id) {
            if let id = a.incomeID { a.incomeID = txIdRemap[id] ?? id }
            a.fromAccountId = idRemap[a.fromAccountId] ?? a.fromAccountId
            a.toAccountId = idRemap[a.toAccountId] ?? a.toAccountId
            let fp = allocationFingerprint(of: a)
            if isSequentialAllocationId(a.id), allocLegacyCounts[fp, default: 0] > 0 {
                allocLegacyCounts[fp, default: 0] -= 1
                continue
            }
            if let i = result.allocations.firstIndex(where: { $0.id == a.id }) {
                if isSequentialAllocationId(a.id) {
                    a.id = "al-" + UUID().uuidString.lowercased()
                    result.allocations.append(a)
                } else if newer(a.id) {
                    result.allocations[i] = a
                }
            } else {
                result.allocations.append(a)
            }
        }
        for var g in incoming.goals where !deleted(g.id) {
            if let id = g.accountId { g.accountId = idRemap[id] ?? id }
            if let i = result.goals.firstIndex(where: { $0.id == g.id }) {
                if newer(g.id) { result.goals[i] = g }
            } else { result.goals.append(g) }
        }
        for var t in incoming.templates where !deleted(t.id) {
            t.accountId = idRemap[t.accountId] ?? t.accountId
            if let id = t.toAccountId { t.toAccountId = idRemap[id] ?? id }
            if let i = result.templates.firstIndex(where: { $0.id == t.id }) {
                if newer(t.id) { result.templates[i] = t }
            } else { result.templates.append(t) }
        }
        for var r in incoming.recurringRules where !deleted(r.id) {
            r.accountId = idRemap[r.accountId] ?? r.accountId
            if let id = r.toAccountId { r.toAccountId = idRemap[id] ?? id }
            if let i = result.recurringRules.firstIndex(where: { $0.id == r.id }) {
                var baseRule = newer(r.id) ? r : result.recurringRules[i]
                // Merge per-period states keeping the freshest updatedAt per YYYY-MM
                let localStates = result.recurringRules[i].periodStates ?? [:]
                let incomingStates = r.periodStates ?? [:]
                if !localStates.isEmpty || !incomingStates.isEmpty {
                    var combined = localStates
                    for (ym, rec) in incomingStates {
                        if let existing = combined[ym] {
                            if rec.updatedAt >= existing.updatedAt { combined[ym] = rec }
                        } else {
                            combined[ym] = rec
                        }
                    }
                    baseRule.periodStates = combined
                    baseRule.recomputeLastHandledMonth()
                }
                if baseRule.createdMonth == nil {
                    baseRule.createdMonth = result.recurringRules[i].createdMonth ?? r.createdMonth
                }
                result.recurringRules[i] = baseRule
            } else {
                result.recurringRules.append(r)
            }
        }

        let activeIDs = Set(result.transactions.map(\.id))
        let expenseIDs = Set(result.transactions.filter { $0.type == .expense }.map(\.id))
        for i in result.transactions.indices {
            if let source = result.transactions[i].refundForTxId, !expenseIDs.contains(source) {
                result.transactions[i].refundForTxId = nil
            }
        }
        result.plan.trash.removeAll { activeIDs.contains($0.id) }
        result.reconcileOffsets(Set((current.transactions + result.transactions).compactMap(\.refundForTxId)))

        // Enforce 1-to-1 loan installment paymentKey invariant across merged transactions without dropping any transaction.
        var detachedDuplicateLoanLinks = 0
        var activeByPayKey: [String: [Int]] = [:]
        for idx in result.transactions.indices {
            let tx = result.transactions[idx]
            if tx.type == .expense && tx.include && tx.balanceOnly != true && !tx.isPing && tx.isPendingPlanned != true,
               let key = tx.paymentKey, !key.isEmpty {
                activeByPayKey[key, default: []].append(idx)
            }
        }
        for (_, indices) in activeByPayKey where indices.count > 1 {
            let sorted = indices.sorted { a, b in
                let ta = result.transactions[a], tb = result.transactions[b]
                let tsA = ta.updatedAt ?? ta.createdAt ?? 0
                let tsB = tb.updatedAt ?? tb.createdAt ?? 0
                if tsA != tsB { return tsA > tsB }
                return ta.id > tb.id
            }
            for loserIdx in sorted.dropFirst() {
                result.transactions[loserIdx].paymentKey = nil
                if let origCat = result.transactions[loserIdx].originalCategoryBeforeLoanLink, !origCat.isEmpty {
                    result.transactions[loserIdx].category = origCat
                    result.transactions[loserIdx].originalCategoryBeforeLoanLink = nil
                }
                detachedDuplicateLoanLinks += 1
            }
        }

        // Reconcile loan.payoff pointers against surviving active payoff transactions (prevents deadlocked payoff state after tombstones or dedup).
        for i in result.plan.loans.indices {
            guard var po = result.plan.loans[i].payoff else { continue }
            let payoffKey = "\(result.plan.loans[i].id)-payoff"
            if let winner = result.transactions.first(where: { tx in
                tx.type == .expense && tx.include && tx.balanceOnly != true && !tx.isPing && tx.isPendingPlanned != true && tx.paymentKey == payoffKey
            }) {
                if po.txId != winner.id || po.date != winner.date || po.account != winner.accountId {
                    po.txId = winner.id
                    po.date = winner.date
                    po.account = winner.accountId
                    result.plan.loans[i].payoff = po
                }
            } else {
                result.plan.loans[i].payoff = nil
            }
        }

        return (result, detachedDuplicateLoanLinks)
    }

    private static func fingerprint(of tx: Transaction) -> String {
        "\(tx.date)|\(tx.type.rawValue)|\(tx.category)|\(tx.accountId)|\(tx.toAccountId ?? "")|\(MoneyMath.toCents(tx.amount))|\(tx.note)|\(tx.include)|\(tx.reimburseStatus?.rawValue ?? "")|\(tx.refundForTxId ?? "")|\(tx.offsetExpenseCategory ?? "")"
    }

    private static func baseFingerprint(of tx: Transaction) -> String {
        "\(tx.date)|\(tx.type.rawValue)|\(tx.category)|\(tx.accountId)|\(tx.toAccountId ?? "")|\(MoneyMath.toCents(tx.amount))|\(tx.note)|\(tx.include)"
    }

    private static func allocationFingerprint(of al: Allocation) -> String {
        "\(al.date)|\(al.source)|\(al.fromAccountId)|\(al.toAccountId)|\(MoneyMath.toCents(al.amount))|\(al.note)"
    }

    private static func semanticallyEqual(_ a: Transaction, _ b: Transaction) -> Bool {
        fingerprint(of: a) == fingerprint(of: b)
    }

    private static func isSequentialLegacyId(_ id: String) -> Bool {
        guard id.hasPrefix("tx") else { return false }
        let rest = id.dropFirst(2)
        return !rest.isEmpty && rest.allSatisfy(\.isNumber)
    }

    private static func isSequentialAllocationId(_ id: String) -> Bool {
        guard id.hasPrefix("al") else { return false }
        let rest = id.dropFirst(2)
        return !rest.isEmpty && rest.allSatisfy(\.isNumber)
    }

    private func timestampSlug() -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        return fmt.string(from: Date()) + String(UUID().uuidString.prefix(8))
    }

    private func parseReason(from filename: String) -> String {
        let base = filename.replacingOccurrences(of: ".json", with: "")
        let parts = base.split(separator: "-", maxSplits: 3)
        if parts.count >= 4 {
            return String(parts[3])
        }
        if filename.hasPrefix("corrupted-") {
            return "损坏文件隔离"
        }
        return "自动备份"
    }
}
