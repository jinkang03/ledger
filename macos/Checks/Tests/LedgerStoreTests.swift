import XCTest
@testable import LedgerMac

final class LedgerStoreTests: XCTestCase {

    private func makeTempStore() -> (LedgerStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ledger-test-\(UUID().uuidString)", isDirectory: true)
        return (LedgerStore(baseDirectory: dir), dir)
    }

    func testLoadMissingReturnsCleanEmptyDocument() async throws {
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let loaded = try await store.load()
        XCTAssertEqual(loaded, LedgerDocument.empty())
    }

    func testAtomicSaveAndBackupRotation() async throws {
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        var doc = LedgerDocument.empty()
        doc.accounts.append(Account(id: "a1", name: "测试卡", bank: "招商银行", tail: "1234", tint: "#007aff", initialBalance: 888.5))
        doc.transactions.append(Transaction(id: "tx-1", date: "2026-10-01", type: .expense, category: "餐饮", accountId: "a1", amount: 42.5, note: "拉面"))

        try await store.save(doc, autoDailySnapshot: false)
        let loaded = try await store.load()
        XCTAssertEqual(loaded.accounts.first?.initialBalance, 888.5)
        XCTAssertEqual(loaded.transactions.first?.amount, 42.5)

        let backup = try await store.createBackup(reason: "测试备份", document: loaded)
        let backups = await store.listBackups()
        XCTAssertEqual(backups.count, 1)
        XCTAssertEqual(backups.first?.filename, backup.filename)

        let restored = try await store.loadBackup(backup)
        XCTAssertEqual(restored.transactions.count, 1)
    }

    func testSchema1LegacyJSONDecodingCompatibility() async throws {
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let legacyJSON = """
        {
          "meta": { "schema": 1, "app": "记账", "currency": "CNY", "platforms": ["windows", "ios"] },
          "settings": { "hidePing": false },
          "accounts": [
            { "id": "salary", "name": "工资卡", "bank": "建设银行", "tail": "0001", "tint": "#007aff" }
          ],
          "incomeCategories": ["工资"],
          "expenseCategories": [{ "name": "生活", "budget": 1400 }],
          "goals": [{ "id": "g1", "name": "年底", "target": 15000, "due": "2026-12-31" }],
          "transactions": [
            { "id": "tx1", "date": "2026-01-28", "type": "income", "category": "工资", "accountId": "salary", "amount": 5000, "note": "发薪", "include": true }
          ],
          "allocations": []
        }
        """
        let decoded = try await store.decodeDocument(from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.accounts.count, 1)
        XCTAssertEqual(decoded.transactions.count, 1)
        XCTAssertEqual(decoded.transactions[0].type, .income)
        XCTAssertEqual(decoded.goals.count, 1)
    }

    func testSmartMergeDeduplicatesSequentialIdsWithoutOverwriting() {
        var current = LedgerDocument.empty()
        current.accounts = [Account(id: "salary", name: "工资卡")]
        current.transactions = [
            Transaction(id: "tx1", date: "2026-01-28", type: .income, category: "工资", accountId: "salary", amount: 5000, note: "1月工资")
        ]

        var incoming = LedgerDocument.empty()
        incoming.accounts = [Account(id: "ac_other", name: "工资卡")]
        incoming.transactions = [
            Transaction(id: "tx1", date: "2026-01-28", type: .income, category: "工资", accountId: "ac_other", amount: 5000, note: "1月工资"),
            Transaction(id: "tx1", date: "2026-02-28", type: .income, category: "工资", accountId: "ac_other", amount: 5200, note: "2月工资")
        ]

        let merged = LedgerStore.merge(incoming: incoming, into: current)
        XCTAssertEqual(merged.accounts.count, 1)
        XCTAssertEqual(merged.transactions.count, 2)
        XCTAssertEqual(Set(merged.transactions.map(\.amount)), [5000, 5200])
        XCTAssertTrue(merged.transactions.allSatisfy { $0.accountId == "salary" })
    }

    func testMergeRespectsLastWriteWinsAndDeletionTombstones() {
        var local = LedgerDocument.empty()
        local.accounts = [Account(id: "a1", name: "卡")]
        local.transactions = [
            Transaction(id: "tx-edit", date: "2026-08-01", type: .expense, category: "餐饮", accountId: "a1", amount: 50, note: "新版金额", createdAt: 100, updatedAt: 200),
            Transaction(id: "tx-del", date: "2026-08-02", type: .expense, category: "交通", accountId: "a1", amount: 20, note: "旧记录", createdAt: 100, updatedAt: 100)
        ]

        var incoming = LedgerDocument.empty()
        incoming.accounts = [Account(id: "a1", name: "卡")]
        incoming.transactions = [
            // Older edit should NOT overwrite newer local edit
            Transaction(id: "tx-edit", date: "2026-08-01", type: .expense, category: "餐饮", accountId: "a1", amount: 40, note: "旧版金额", createdAt: 100, updatedAt: 150)
        ]
        // Incoming explicitly deleted tx-del at t=300
        incoming.deletedIds["tx-del"] = Date().timeIntervalSince1970

        let merged = LedgerStore.merge(incoming: incoming, into: local)
        XCTAssertEqual(merged.transactions.count, 1)
        XCTAssertEqual(merged.transactions.first?.id, "tx-edit")
        XCTAssertEqual(merged.transactions.first?.amount, 50)
        XCTAssertEqual(merged.transactions.first?.note, "新版金额")
    }
}
