import Foundation

public struct BackupInfo: Identifiable, Equatable, Sendable {
    public var id: String { url.lastPathComponent }
    public let url: URL
    public let filename: String
    public let reason: String
    public let createdAt: Date
    public let byteCount: Int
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

    public var errorDescription: String? {
        switch self {
        case .corruptedFile(let path):
            return "本地账本文件格式损坏，已自动备份原文件至 \(path)。"
        case .invalidDocument(let msg):
            return msg
        case .fileTooLarge:
            return "文件超过 25MB 限制，无法读取。"
        }
    }
}

/// Thread-safe, actor-isolated atomic file store for `ledger.json` and rotating backups.
public actor LedgerStore {
    public static let shared = LedgerStore()

    private let baseDirectory: URL
    private let stateURL: URL
    private let backupsDirectory: URL
    private let maxBackups = 20
    private let maxImportBytes = 25 * 1024 * 1024
    private var lastDailyBackupDay: String?

    public init(baseDirectory: URL? = nil) {
        let dir: URL
        if let custom = baseDirectory {
            dir = custom
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            dir = appSupport.appendingPathComponent("记账", isDirectory: true)
        }
        self.baseDirectory = dir
        self.stateURL = dir.appendingPathComponent("ledger.json")
        self.backupsDirectory = dir.appendingPathComponent("backups", isDirectory: true)
    }

    public func ledgerFileURL() -> URL {
        stateURL
    }

    public func ledgerModificationDate() -> Date? {
        let vals = try? stateURL.resourceValues(forKeys: [.contentModificationDateKey])
        return vals?.contentModificationDate
    }

    public func load() throws -> LedgerDocument {
        let fm = FileManager.default
        if !fm.fileExists(atPath: stateURL.path) {
            return LedgerDocument.empty()
        }
        let data = try Data(contentsOf: stateURL)
        do {
            return try decodeDocument(from: data)
        } catch {
            // Quarantine corrupted file so user data is never lost silently.
            let quarantineName = "corrupted-\(timestampSlug()).json"
            try? fm.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
            let dest = backupsDirectory.appendingPathComponent(quarantineName)
            try? data.write(to: dest, options: .atomic)
            throw LedgerStoreError.corruptedFile(backupPath: quarantineName)
        }
    }

    public func save(_ document: LedgerDocument, autoDailySnapshot: Bool = true) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: baseDirectory, withIntermediateDirectories: true)

        if autoDailySnapshot {
            let today = LedgerDate.todayISO()
            if lastDailyBackupDay != today, fm.fileExists(atPath: stateURL.path) {
                _ = try? createBackup(reason: "每日自动快照")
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
            .filter { $0.pathExtension.lowercased() == "json" }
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

    public func loadBackup(_ info: BackupInfo) throws -> LedgerDocument {
        let data = try Data(contentsOf: info.url)
        return try decodeDocument(from: data)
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

    // MARK: - Codec & Validation

    public func encodeDocument(_ document: LedgerDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(document)
    }

    public func decodeDocument(from data: Data) throws -> LedgerDocument {
        guard data.count <= maxImportBytes else {
            throw LedgerStoreError.fileTooLarge
        }
        guard let rawObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              rawObject["transactions"] is [Any] else {
            throw LedgerStoreError.invalidDocument("这不是有效的账本 JSON 文件（缺少 transactions 数组）。")
        }
        let decoder = JSONDecoder()
        var doc = try decoder.decode(LedgerDocument.self, from: data)
        // Ensure categories cover all existing transactions.
        sanitize(&doc)
        return doc
    }

    private func sanitize(_ doc: inout LedgerDocument) {
        var incSet = Set(doc.incomeCategories)
        var expSet = Set(doc.expenseCategories.map(\.name))
        for tx in doc.transactions {
            switch tx.type {
            case .income:
                if !tx.category.isEmpty && !incSet.contains(tx.category) {
                    doc.incomeCategories.append(tx.category)
                    incSet.insert(tx.category)
                }
            case .expense:
                if !tx.category.isEmpty && !expSet.contains(tx.category) {
                    doc.expenseCategories.append(ExpenseCategory(name: tx.category, budget: 0))
                    expSet.insert(tx.category)
                }
            case .transfer:
                break
            }
        }
    }

    // MARK: - Import Diff & Smart Merge

    public static func analyzeImport(incoming: LedgerDocument, current: LedgerDocument, sourceName: String) -> ImportDiff {
        let currentById = Dictionary(uniqueKeysWithValues: current.transactions.map { ($0.id, $0) })
        let currentFingerprints = Set(current.transactions.map(fingerprint(of:)))
        let currentAccountIds = Set(current.accounts.map(\.id))
        let currentAccountNames = Set(current.accounts.map(\.name))

        var newCount = 0
        var updatedCount = 0
        var unchangedCount = 0

        for tx in incoming.transactions {
            if let existing = currentById[tx.id] {
                if semanticallyEqual(existing, tx) {
                    unchangedCount += 1
                } else if isSequentialLegacyId(tx.id) && currentFingerprints.contains(fingerprint(of: tx)) {
                    unchangedCount += 1
                } else {
                    updatedCount += 1
                }
            } else if currentFingerprints.contains(fingerprint(of: tx)) {
                unchangedCount += 1
            } else {
                newCount += 1
            }
        }

        let newAccounts = incoming.accounts.filter { !currentAccountIds.contains($0.id) && !currentAccountNames.contains($0.name) }.count

        let dates = incoming.transactions.map(\.date).filter { !$0.isEmpty }.sorted()
        let rangeText: String
        if let first = dates.first, let last = dates.last {
            rangeText = first == last ? first : "\(first) ~ \(last)"
        } else {
            rangeText = "无流水日期"
        }

        return ImportDiff(
            sourceName: sourceName,
            incomingTransactionCount: incoming.transactions.count,
            newTransactionsCount: newCount,
            updatedTransactionsCount: updatedCount,
            unchangedTransactionsCount: unchangedCount,
            currentTransactionCount: current.transactions.count,
            newAccountsCount: newAccounts,
            incomingAllocationsCount: incoming.allocations.count,
            incomingGoalsCount: incoming.goals.count,
            dateRangeText: rangeText
        )
    }

    public static func merge(incoming: LedgerDocument, into current: LedgerDocument) -> LedgerDocument {
        var result = current

        // 1. Merge accounts (map incoming IDs to existing IDs if matched by name).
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
            } else if let existingByName = result.accounts.first(where: { $0.name == acc.name }) {
                idRemap[acc.id] = existingByName.id
            } else {
                result.accounts.append(acc)
            }
        }

        // 2. Merge categories, budgets & monthly total budget.
        if result.settings.monthlyTotalBudget == nil, let incomingTotal = incoming.settings.monthlyTotalBudget, incomingTotal > 0 {
            result.settings.monthlyTotalBudget = incomingTotal
        }
        for cat in incoming.incomeCategories where !result.incomeCategories.contains(cat) {
            result.incomeCategories.append(cat)
        }
        for exp in incoming.expenseCategories {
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
        result.allocations.removeAll { al in
            if let delTs = mergedDeleted[al.id] {
                return delTs >= (al.createdAt ?? 0)
            }
            return false
        }
        result.goals.removeAll { g in
            mergedDeleted[g.id] != nil
        }

        // Merge custom category styles.
        for (catName, style) in incoming.categoryStyles where result.categoryStyles[catName] == nil {
            result.categoryStyles[catName] = style
        }

        var fingerprints = Set(result.transactions.map(fingerprint(of:)))
        var existingIdIndex = Dictionary(uniqueKeysWithValues: result.transactions.enumerated().map { ($1.id, $0) })

        for rawTx in incoming.transactions {
            var tx = rawTx
            if let remapped = idRemap[tx.accountId] { tx.accountId = remapped }
            if let toId = tx.toAccountId, let remapped = idRemap[toId] { tx.toAccountId = remapped }

            // Respect deletion tombstone if record was deleted more recently.
            if let delTs = mergedDeleted[tx.id], delTs >= (tx.updatedAt ?? tx.createdAt ?? 0) {
                continue
            }

            let fp = fingerprint(of: tx)
            if fingerprints.contains(fp) {
                continue
            }
            if let idx = existingIdIndex[tx.id] {
                if isSequentialLegacyId(tx.id) {
                    // Sequential ID collision from Excel import: give it a fresh UUID instead of overwriting.
                    tx.id = "tx-" + UUID().uuidString.lowercased()
                    result.transactions.append(tx)
                    fingerprints.insert(fp)
                } else {
                    // Last-Write-Wins arbitration based on `updatedAt` (falls back to incoming if timestamps equal/absent).
                    let existingTs = result.transactions[idx].updatedAt ?? result.transactions[idx].createdAt ?? 0
                    let incomingTs = tx.updatedAt ?? tx.createdAt ?? 0
                    if incomingTs >= existingTs {
                        result.transactions[idx] = tx
                        fingerprints.insert(fp)
                    }
                }
            } else {
                result.transactions.append(tx)
                existingIdIndex[tx.id] = result.transactions.count - 1
                fingerprints.insert(fp)
            }
        }

        // 4. Merge allocations (respecting tombstones).
        var alFingerprints = Set(result.allocations.map(allocationFingerprint(of:)))
        var alIds = Set(result.allocations.map(\.id))
        for rawAl in incoming.allocations {
            var al = rawAl
            if let delTs = mergedDeleted[al.id], delTs >= (al.createdAt ?? 0) { continue }
            if let remapped = idRemap[al.fromAccountId] { al.fromAccountId = remapped }
            if let remapped = idRemap[al.toAccountId] { al.toAccountId = remapped }
            let fp = allocationFingerprint(of: al)
            if alFingerprints.contains(fp) { continue }
            if alIds.contains(al.id) {
                al.id = "al-" + UUID().uuidString.lowercased()
            }
            result.allocations.append(al)
            alFingerprints.insert(fp)
            alIds.insert(al.id)
        }

        // 5. Merge goals (respecting tombstones).
        let existingGoalIds = Set(result.goals.map(\.id))
        let existingGoalNames = Set(result.goals.map(\.name))
        for rawGoal in incoming.goals {
            if mergedDeleted[rawGoal.id] != nil { continue }
            var g = rawGoal
            if let accId = g.accountId, let remapped = idRemap[accId] { g.accountId = remapped }
            if !existingGoalIds.contains(g.id) && !existingGoalNames.contains(g.name) {
                result.goals.append(g)
            }
        }

        // 6. Merge templates & recurring rules.
        let existingTplIds = Set(result.templates.map(\.id))
        for tpl in incoming.templates where !existingTplIds.contains(tpl.id) {
            result.templates.append(tpl)
        }
        let existingRecIds = Set(result.recurringRules.map(\.id))
        for rec in incoming.recurringRules where !existingRecIds.contains(rec.id) {
            result.recurringRules.append(rec)
        }

        return result
    }

    private static func fingerprint(of tx: Transaction) -> String {
        "\(tx.date)|\(tx.type.rawValue)|\(tx.category)|\(tx.accountId)|\(tx.toAccountId ?? "")|\(MoneyMath.toCents(tx.amount))|\(tx.note)|\(tx.include)|\(tx.reimburseStatus?.rawValue ?? "")|\(tx.refundForTxId ?? "")|\(tx.offsetExpenseCategory ?? "")"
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

    private func timestampSlug() -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        return fmt.string(from: Date())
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
