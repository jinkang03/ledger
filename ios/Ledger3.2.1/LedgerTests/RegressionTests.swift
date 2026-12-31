import XCTest
import UIKit
@testable import Ledger

final class RegressionTests: XCTestCase {
    private func sample() -> LedgerDocument {
        var d = LedgerDocument.empty()
        d.accounts = [Account(id:"a",name:"日常卡",initialBalance:2450)]
        return d
    }
    private func row(_ id:String, amount:Double=3) -> Transaction {
        Transaction(id:id,date:"2026-12-15",type:.expense,category:"交通",accountId:"a",amount:amount)
    }

    func testKeypadDecimals() {
        for (s,expected) in [("12.34+5",17.34),("0.01+0.02",0.03),("12.30-2",10.3)] {
            let typed=s.reduce("") { KeypadExpressionEngine.append(String($1), to:$0) }
            XCTAssertEqual(KeypadExpressionEngine.evaluate(typed),expected)
        }
        XCTAssertNil(KeypadExpressionEngine.evaluate("20+"))
    }

    func testStableIDsAndMergePreview() {
        var remote=sample()
        remote.transactions=[row("tx-am"),row("tx-pm")]
        let initial=sample()
        let preview=LedgerStore.analyzeImport(incoming:remote,current:initial,sourceName:"test")
        let first=LedgerStore.merge(incoming:remote,into:initial)
        XCTAssertEqual(preview.newTransactionsCount,2)
        XCTAssertEqual(first.transactions.count,2)
        XCTAssertEqual(LedgerStore.merge(incoming:remote,into:first).transactions.count,2)
        XCTAssertEqual(preview.balanceChange,-6)
        var deleted=sample()
        deleted.deletedIds["tx-am"]=Date().timeIntervalSince1970+1
        XCTAssertEqual(LedgerStore.analyzeImport(incoming:deleted,current:first,sourceName:"test").deletions.count,1)
    }

    func testPartialAndDeletedSettlement() {
        var d=sample()
        var original=row("source",amount:300)
        original.reimburseStatus = .pending
        let refund=Transaction(id:"inflow",date:"2026-12-16",type:.income,category:"报销入账",accountId:"a",amount:100,refundForTxId:"source",offsetExpenseCategory:"交通")
        d.transactions=[original,refund]
        d.reconcileOffsets(["source"])
        XCTAssertEqual(LedgerCalculator.pendingReimbursements(in:d).total,200)
        var other=refund
        other.amount=200
        other.id="other"
        d.transactions.append(other)
        d.reconcileOffsets(["source"])
        XCTAssertEqual(LedgerCalculator.pendingReimbursements(in:d).count,0)
        d.transactions.removeLast()
        d.reconcileOffsets(["source"])
        XCTAssertEqual(LedgerCalculator.pendingReimbursements(in:d).total,200)
    }

    func testCrossMonthRefundDoesNotCreateIncome() {
        var d=sample()
        d.transactions=[row("x",amount:300),Transaction(date:"2027-01-01",type:.income,category:"退款",accountId:"a",amount:100,refundForTxId:"x",offsetExpenseCategory:"交通")]
        let s=LedgerCalculator.periodSummary(year:2027,month:1,in:d)
        XCTAssertEqual(s.income,0)
        XCTAssertEqual(s.expense,-100)
        XCTAssertEqual(s.balance,100)
        var f=LedgerFilter(year:2027,month:1,type:.expense,category:"交通")
        f.netCategory=true
        let filtered=LedgerCalculator.filteredLedger(doc:d,filter:f)
        XCTAssertEqual(filtered.net,100)
        XCTAssertEqual(filtered.totalExpense,-100)
        XCTAssertEqual(filtered.groups.first?.dayExpense,-100)
    }

    func testBudgetOverrideAndCarry() {
        var d=sample()
        d.transactions=[row("x",amount:300)]
        d.settings.monthlyTotalBudget=1000
        d.plan.monthly["2027-01"]=2000
        d.plan.rollover=true
        XCTAssertEqual(LedgerCalculator.budgetOverview(year:2027,month:1,in:d).totalBudget,2700)
        XCTAssertEqual(LedgerCalculator.budgetOverview(year:2027,month:0,in:d).totalBudget,13000)
    }

    func testStatementSeparatesNewSpending() throws {
        var d=sample()
        let card=Account(id:"cc",name:"信用账户",kind:.credit,statementDay:5,dueDay:25)
        d.accounts.append(card)
        d.transactions=[Transaction(date:"2026-12-03",type:.expense,category:"餐饮",accountId:"cc",amount:300),
                         Transaction(date:"2026-12-17",type:.expense,category:"餐饮",accountId:"cc",amount:100),
                         Transaction(date:"2026-12-10",type:.transfer,category:"还款",accountId:"a",toAccountId:"cc",amount:200)]
        XCTAssertEqual(d.statementDue(card,now:try XCTUnwrap(LedgerDate.date(from:"2026-12-20"))),100)
    }

    func testShortMonth() throws {
        var d=sample()
        d.recurringRules=[RecurringRule(title:"月供",dayOfMonth:31,type:.expense,category:"贷款",accountId:"a",amount:1800)]
        for day in ["2027-02-28","2028-02-29","2026-04-30"] {
            let now=try XCTUnwrap(LedgerDate.date(from:day))
            XCTAssertEqual(LedgerCalculator.pendingRecurringRules(in:d,now:now).count,1)
        }
        XCTAssertFalse(d.validAccounts("a","a",.transfer))
        XCTAssertFalse(d.validAccounts("a",nil,.transfer))
    }

    func testPlanBridgeInApplicationBundle() throws {
        var d=sample()
        d.recurringRules=[RecurringRule(title:"月供",dayOfMonth:20,type:.expense,category:"贷款",accountId:"a",amount:1800)]
        let p=try PlanEngine.run(d,today:"2026-12-15")
        XCTAssertEqual(p.days,13)
        XCTAssertEqual(p.daily,5000)
        XCTAssertEqual(p.available,65000)
        let q=try PlanEngine.propose(12345,rules:[Distribution(name:"储蓄",to:"a",percent:true,value:5000)])
        XCTAssertEqual(q.amounts,[6173])
        XCTAssertEqual(q.remaining,6172)
    }

    func testEncryptionRoundTrip() throws {
        let k=SecureArchive.newKey()
        let bytes=try JSONEncoder().encode(sample())
        let archive=try SecureArchive.seal(bytes,using:k)
        XCTAssertEqual(try SecureArchive.open(archive,using:k),bytes)
        XCTAssertThrowsError(try SecureArchive.open(archive,using:SecureArchive.newKey()))
    }

    func testAdvancedFieldsRoundTrip() async throws {
        var d=sample()
        var a=row("t")
        a.receipt="YWJj"
        a.foreignInfo="USD 3"
        a.balanceOnly=true
        d.transactions=[a]
        d.plan.reserve=10000
        d.plan.pockets=[Pocket(name:"储蓄",target:1000000,monthly:100000)]
        let store=LedgerStore(baseDirectory:FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let encoded=try await store.encodeDocument(d)
        let read=try await store.decodeDocument(from:encoded)
        XCTAssertEqual(read,d)
        XCTAssertEqual(LedgerCalculator.accountBalance(for:"a",in:read),2447)
        XCTAssertEqual(LedgerCalculator.periodSummary(year:2026,month:12,in:read).expense,0)
    }

    func testConcurrentShortcutRebase() async throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:url) }
        let store=LedgerStore(baseDirectory:url)
        let base=sample()
        try await store.save(base)
        var edit=base
        edit.transactions=[row("manual")]
        _=try await store.appendIntent(row("shortcut"),candidates:base.accounts)
        let result=try await store.commit(edit,baseline:base)
        XCTAssertEqual(Set(result.transactions.map(\.id)),["manual","shortcut"])
    }

    @MainActor func testCorruptLoadNeverWritesEmpty() async throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:url) }
        try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
        let file=url.appendingPathComponent("ledger.json")
        let raw=Data("{bad".utf8)
        try raw.write(to:file)
        let state=AppState(store:LedgerStore(baseDirectory:url))
        await state.loadInitialData()
        XCTAssertFalse(state.isLoaded)
        await state.flushPendingSave()
        XCTAssertEqual(try Data(contentsOf:file),raw)
    }

    @MainActor func testRestoreAtCapacity() async throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:url) }
        let store=LedgerStore(baseDirectory:url)
        let d=sample()
        try await store.save(d,autoDailySnapshot:false)
        for i in 1...20 {
            var tmp=d
            tmp.transactions=[row("t-\(i)")]
            _=try await store.createBackup(reason:"test-\(i)", document:tmp)
        }
        let all=await store.listBackups()
        let target=try XCTUnwrap(all.last)
        let expected=try await store.loadBackup(target)
        let state=AppState(store:store)
        await state.loadInitialData()
        await state.restoreBackup(target)
        let stored=try await store.load()
        XCTAssertEqual(stored,expected)
        let count=await store.listBackups().count
        XCTAssertEqual(count,20)
    }

    func testMergeSequentialAllocationsPreservesDistinctAndDeduplicatesIdentical() {
        var current = sample()
        current.accounts.append(Account(id: "b", name: "储蓄卡"))
        current.allocations = [
            Allocation(id: "al1", date: "2026-11-15", source: "工资", fromAccountId: "a", toAccountId: "b", amount: 1500, note: "11月储蓄")
        ]
        var sameIncoming = sample()
        sameIncoming.accounts.append(Account(id: "b", name: "储蓄卡"))
        sameIncoming.allocations = [
            Allocation(id: "al1", date: "2026-11-15", source: "工资", fromAccountId: "a", toAccountId: "b", amount: 1500, note: "11月储蓄")
        ]
        let mergedSame = LedgerStore.merge(incoming: sameIncoming, into: current)
        XCTAssertEqual(mergedSame.allocations.count, 1)

        var distinctIncoming = sample()
        distinctIncoming.accounts.append(Account(id: "b", name: "储蓄卡"))
        distinctIncoming.allocations = [
            Allocation(id: "al1", date: "2026-12-15", source: "工资", fromAccountId: "a", toAccountId: "b", amount: 2000, note: "12月储蓄")
        ]
        let mergedDistinct = LedgerStore.merge(incoming: distinctIncoming, into: current)
        XCTAssertEqual(mergedDistinct.allocations.count, 2)
        XCTAssertEqual(Set(mergedDistinct.allocations.map(\.amount)), [1500, 2000])
    }

    func testMergeClearsDanglingRefundLinkWhenSourceDeleted() {
        var local = sample()
        local.transactions = [
            Transaction(id: "exp-1", date: "2026-12-10", type: .expense, category: "购物", accountId: "a", amount: 300, createdAt: 100, updatedAt: 100),
            Transaction(id: "ref-1", date: "2026-12-12", type: .income, category: "退款", accountId: "a", amount: 100, createdAt: 120, updatedAt: 120, refundForTxId: "exp-1", offsetExpenseCategory: "购物")
        ]
        var remote = sample()
        remote.deletedIds["exp-1"] = Date().timeIntervalSince1970 + 10
        let merged = LedgerStore.merge(incoming: remote, into: local)
        XCTAssertEqual(merged.transactions.map(\.id), ["ref-1"])
        XCTAssertNil(merged.transactions.first?.refundForTxId)
        XCTAssertEqual(merged.transactions.first?.offsetExpenseCategory, "购物")
    }

    @MainActor func testCategoryRenameUpdatesTimestampForMergeWins() async {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 1000))
        state.upsertTransaction(Transaction(id: "tx-cat", date: "2026-12-15", type: .expense, category: "交通", accountId: "a", amount: 15, createdAt: 100, updatedAt: 100))
        let olderRemote = state.document
        state.renameExpenseCategory(oldName: "交通", newName: "通勤")
        let merged = LedgerStore.merge(incoming: olderRemote, into: state.document)
        XCTAssertEqual(merged.transactions.first(where: { $0.id == "tx-cat" })?.category, "通勤")
    }

    @MainActor func testArchivedOrDeletedPlanAccountFallsBackCleanly() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 2450))
        state.upsertAccount(Account(id: "b", name: "副卡", initialBalance: 500))
        state.changePlan { $0.accounts = ["b"] }
        state.archiveAccount(id: "b", archived: true)
        let planWhenArchived = try PlanEngine.run(state.document, today: "2026-12-15")
        XCTAssertEqual(planWhenArchived.balance, 245000)

        state.archiveAccount(id: "b", archived: false)
        state.deleteAccount(id: "b")
        XCTAssertFalse(state.document.plan.accounts.contains("b"))
    }

    @MainActor func testRefundIncludeGuardsAndNonFiniteBudgetSafety() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 1000))
        state.upsertTransaction(Transaction(id: "e1", date: "2026-12-10", type: .expense, category: "购物", accountId: "a", amount: 300, reimburseStatus: .pending))
        state.settleReimbursement(originalTxId: "e1", amount: 100, accountId: "a", dateISO: "2026-12-12", note: "部分报销")

        // Cannot toggle original expense off while active settlement exists
        state.toggleTransactionInclude(id: "e1")
        XCTAssertEqual(state.document.transactions.first(where: { $0.id == "e1" })?.include, true)
        XCTAssertEqual(state.toast?.isError, true)

        // Rejected delete must not destroy valid undo snapshot
        state.upsertTransaction(Transaction(id: "e2", date: "2026-12-11", type: .expense, category: "餐饮", accountId: "a", amount: 20))
        state.deleteTransaction(id: "e2")
        state.deleteTransaction(id: "e1") // Rejected because linked refund exists
        state.performUndo() // Should still restore e2
        XCTAssertTrue(state.document.transactions.contains(where: { $0.id == "e2" }))

        // Non-finite budget inputs must never poison JSON encoding
        state.editBudget(category: "餐饮", amount: .infinity, onlyMonth: true)
        state.editBudget(category: nil, amount: .nan, onlyMonth: false)
        let data = try await state.exportJSONData()
        XCTAssertGreaterThan(data.count, 50)
    }

    // MARK: - 3.0.1 / Phase 1 Regression Tests (Sec 02 & Sec 03)

    func testCrossYearUnhandledFixedBillStaysReserved() throws {
        var d = sample()
        d.recurringRules = [RecurringRule(id: "bill", title: "月供", dayOfMonth: 20, type: .expense, category: "贷款", accountId: "a", amount: 1800)]
        let dec31 = try PlanEngine.run(d, today: "2026-12-31")
        let jan01 = try PlanEngine.run(d, today: "2027-01-01")
        XCTAssertEqual(dec31.available, 65000)
        XCTAssertEqual(jan01.reserve, 180000)
        XCTAssertEqual(jan01.available, 65000)
        XCTAssertEqual(jan01.days, 14)
        XCTAssertEqual(jan01.daily, 4642)
    }

    func testInternalRecurringTransferKeptInScheduleWithZeroReserve() throws {
        var d = sample()
        d.accounts.append(Account(id: "other", name: "还款卡", initialBalance: 0))
        d.plan.accounts = ["a", "other"]
        d.recurringRules = [RecurringRule(id: "tr", title: "转还款卡", dayOfMonth: 20, type: .transfer, category: "转账", accountId: "a", toAccountId: "other", amount: 1800)]
        let p = try PlanEngine.run(d, today: "2026-12-15")
        XCTAssertEqual(p.reserve, 0)
        XCTAssertEqual(p.available, 245000)
        XCTAssertTrue(p.scheduled.contains(where: { $0.date == "2026-12-20" && $0.title == "转还款卡" }))
    }

    func testPriorPhaseRefundDoesNotExpandPhaseCapByDefault() throws {
        var d = sample()
        d.plan.firstLimit = 50000
        d.transactions = [
            Transaction(id: "e1", date: "2026-12-12", type: .expense, category: "购物", accountId: "a", amount: 100),
            Transaction(id: "r1", date: "2026-12-15", type: .income, category: "退款", accountId: "a", amount: 100, refundForTxId: "e1", offsetExpenseCategory: "购物")
        ]
        let p = try PlanEngine.run(d, today: "2026-12-15")
        XCTAssertEqual(p.available, 50000)
    }

    func testMonthStartFixedRentDoesNotExtrapolate() throws {
        var d = sample()
        d.settings.monthlyTotalBudget = 3000
        var rent = Transaction(id: "rent-1", date: "2027-01-01", type: .expense, category: "房租", accountId: "a", amount: 1800)
        rent.fixedRule = "rent"
        d.transactions = [rent]
        let p = try PlanEngine.run(d, today: "2027-01-01")
        XCTAssertEqual(p.projection, 180000)
        XCTAssertFalse(p.alerts.contains(where: { $0.contains("超出总预算") }))
    }

    func testBalanceOnlySalaryDoesNotClearPaydayAlert() throws {
        var d = sample()
        var sal = Transaction(id: "bal-sal", date: "2026-12-15", type: .income, category: "工资", accountId: "a", amount: 20)
        sal.balanceOnly = true
        d.transactions = [sal]
        let p = try PlanEngine.run(d, today: "2026-12-15")
        XCTAssertTrue(p.alerts.contains(where: { $0.contains("尚未匹配到工资收入") }))
    }

    func testSinglePriorMonthAverageDoesNotFalseAlert() throws {
        var d = sample()
        d.transactions = [
            Transaction(id: "nov", date: "2026-11-15", type: .expense, category: "餐饮", accountId: "a", amount: 900),
            Transaction(id: "dec", date: "2026-12-15", type: .expense, category: "餐饮", accountId: "a", amount: 250)
        ]
        let p = try PlanEngine.run(d, today: "2026-12-15")
        XCTAssertEqual(p.average, 90000)
        XCTAssertFalse(p.alerts.contains(where: { $0.contains("25%") }))
    }

    @MainActor func testConcurrentShortcutAppendDuringImportPreviewNeverDropsRow() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LedgerStore(baseDirectory: url)
        let base = sample()
        try await store.save(base, autoDailySnapshot: false)

        var incoming = base
        incoming.transactions = [row("incoming-1", amount: 50)]
        let incomingData = try await store.encodeDocument(incoming)

        let state = AppState(store: store)
        await state.loadInitialData()

        // Deterministic race: unsaved manual edit -> stage import preview -> shortcut appends to disk -> confirm merge
        state.upsertTransaction(row("manual-unsaved", amount: 20))
        try await state.stageImport(data: incomingData, filename: "sync.json")
        _ = try await store.appendIntent(row("shortcut-live", amount: 30), candidates: base.accounts)

        await state.applyPendingImport(mode: .merge)
        // Either confirmation succeeded preserving shortcut-live, OR preview aborted & refreshed containing shortcut-live
        if state.pendingImport != nil {
            // Confirming the refreshed preview must preserve all three rows
            await state.applyPendingImport(mode: .merge)
        }
        let disk = try await store.load()
        let ids = Set(disk.transactions.map(\.id))
        XCTAssertEqual(ids, ["manual-unsaved", "shortcut-live", "incoming-1"])
    }

    @MainActor func testRefundValidatorBlocksReIncludingRefundWhileOriginalExcluded() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 1000))
        state.upsertTransaction(Transaction(id: "e1", date: "2026-12-10", type: .expense, category: "购物", accountId: "a", amount: 300))
        state.recordRefund(originalTxId: "e1", amount: 100, accountId: "a", dateISO: "2026-12-12", note: "退款")
        let refundId = try XCTUnwrap(state.document.transactions.first(where: { $0.refundForTxId == "e1" })?.id)

        // Exclude both expense and refund together
        state.batchUpdateInclude(ids: ["e1", refundId], include: false)
        XCTAssertEqual(state.document.transactions.first(where: { $0.id == "e1" })?.include, false)
        XCTAssertEqual(state.document.transactions.first(where: { $0.id == refundId })?.include, false)

        // Single toggle back ON for refund while original is still excluded MUST be rejected
        state.toggleTransactionInclude(id: refundId)
        XCTAssertEqual(state.document.transactions.first(where: { $0.id == refundId })?.include, false)

        // Batch toggle back ON for refund while original is still excluded MUST ALSO be rejected
        state.batchUpdateInclude(ids: [refundId], include: true)
        XCTAssertEqual(state.document.transactions.first(where: { $0.id == refundId })?.include, false)
    }

    @MainActor func testDeletingConfirmedFixedBillTxReopensReservation() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.today = "2026-12-18"
        state.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 2450))
        let rule = RecurringRule(id: "bill", title: "月供", dayOfMonth: 20, type: .expense, category: "贷款", accountId: "a", amount: 1800)
        state.upsertRecurringRule(rule)

        let dec18 = try XCTUnwrap(LedgerDate.date(from: "2026-12-18"))
        state.confirmRecurringRule(rule, now: dec18)
        let confirmedTxId = try XCTUnwrap(state.document.transactions.first(where: { $0.fixedRule == "bill" })?.id)
        let afterConfirm = try PlanEngine.run(state.document, today: "2026-12-18")
        XCTAssertEqual(afterConfirm.reserve, 0)
        XCTAssertEqual(afterConfirm.available, 65000)

        // Deleting the confirmed fixed-bill transaction MUST reopen reservation so available stays 650 (not 2450)
        state.deleteTransaction(id: confirmedTxId)
        let afterDelete = try PlanEngine.run(state.document, today: "2026-12-18")
        XCTAssertEqual(afterDelete.reserve, 180000)
        XCTAssertEqual(afterDelete.available, 65000)
    }

    func testGranularPlanMergePreservesLoansPocketsAndArchivedCategories() {
        var deviceA = sample()
        let loan = Loan(id: "loan-1", name: "车贷", principal: 100000, installment: 5000, apr: 400, term: 24, start: "2026-12-01", day: 20, account: "a")
        let pocket = Pocket(id: "pk-1", name: "应急金", target: 500000, monthly: 50000, entries: [GoalPayment(id: "gp-1", date: "2026-12-15", cents: 50000)])
        deviceA.plan.loans = [loan]
        deviceA.plan.pockets = [pocket]
        deviceA.plan.archivedExpenses.insert("外卖")
        deviceA.expenseCategories.removeAll { $0.name == "外卖" }
        deviceA.plan.revisions["plan"] = 100

        // Device B had an older snapshot without loan/pocket, still had "外卖", then toggled remind later at t=200
        var deviceB = sample()
        deviceB.expenseCategories.append(ExpenseCategory(name: "外卖", budget: 300))
        deviceB.plan.remind = true
        deviceB.plan.revisions["plan"] = 200

        let merged1 = LedgerStore.merge(incoming: deviceB, into: deviceA)
        XCTAssertEqual(merged1.plan.loans.map(\.id), ["loan-1"], "Device B toggling remind must not wipe Device A's loan")
        XCTAssertEqual(merged1.plan.pockets.map(\.id), ["pk-1"], "Device B toggling remind must not wipe Device A's pocket")
        XCTAssertEqual(merged1.plan.pockets.first?.entries.map(\.id), ["gp-1"])
        XCTAssertFalse(merged1.expenseCategories.contains(where: { $0.name == "外卖" }), "Archived category must not come back from older device")

        // Bidirectional second merge must remain idempotent without duplicates
        let merged2 = LedgerStore.merge(incoming: merged1, into: deviceB)
        XCTAssertEqual(merged2.plan.loans.count, 1)
        XCTAssertEqual(merged2.plan.pockets.first?.entries.count, 1)
    }

    func testQuarantineIsolationNeverEvictsTwentyHealthyBackups() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LedgerStore(baseDirectory: url)
        let d = sample()
        try await store.save(d, autoDailySnapshot: false)
        for i in 1...20 {
            var snap = d
            snap.transactions = [row("snap-\(i)")]
            _ = try await store.createBackup(reason: "healthy-\(i)", document: snap)
        }
        let initialCount = await store.listBackups().count
        XCTAssertEqual(initialCount, 20)

        // Corrupt main ledger and simulate 25 relaunch load failures
        try Data("{corrupted".utf8).write(to: url.appendingPathComponent("ledger.json"))
        for _ in 1...25 {
            do {
                _ = try await store.load()
                XCTFail("Corrupt load must throw")
            } catch {}
        }
        // Trigger backup rotation check (e.g. backup before restore)
        _ = try await store.createBackup(reason: "healthy-21", document: d)
        let healthy = await store.listBackups().filter { !$0.filename.hasPrefix("corrupted-") }
        XCTAssertEqual(healthy.count, 20, "Corrupt quarantine files must never pollute or evict the 20 healthy snapshots")
    }

    func testVehicleCategoryExcludesPhoneRepair() throws {
        var d = sample()
        d.transactions = [
            Transaction(id: "ph", date: "2026-12-15", type: .expense, category: "手机维修", accountId: "a", amount: 200),
            Transaction(id: "gas", date: "2026-12-15", type: .expense, category: "汽车油费", accountId: "a", amount: 300)
        ]
        let p = try PlanEngine.run(d, today: "2026-12-15")
        XCTAssertNil(p.vehicle["手机维修"])
        XCTAssertEqual(p.vehicle["汽车油费"], 30000)
    }

    func testConfigurablePaydayOptionsAndCustomAccountReselect() throws {
        // Sec 02 D: toggle refundRestoresPhaseCap
        var d = sample()
        d.plan.firstLimit = 50000
        d.plan.refundRestoresPhaseCap = true
        d.transactions = [
            Transaction(id: "e1", date: "2026-12-12", type: .expense, category: "购物", accountId: "a", amount: 100),
            Transaction(id: "r1", date: "2026-12-15", type: .income, category: "退款", accountId: "a", amount: 100, refundForTxId: "e1", offsetExpenseCategory: "购物")
        ]
        let restored = try PlanEngine.run(d, today: "2026-12-15")
        XCTAssertEqual(restored.available, 60000)
        XCTAssertEqual(restored.priorPhaseRefundCredit, 10000)

        // Sec 02 I: same-day payday bill default vs strict reserve
        var dI = sample()
        dI.recurringRules = [RecurringRule(id: "bill28", title: "月供", dayOfMonth: 28, type: .expense, category: "贷款", accountId: "a", amount: 1800)]
        let defI = try PlanEngine.run(dI, today: "2026-12-15")
        XCTAssertEqual(defI.reserve, 0)
        XCTAssertEqual(defI.sameDayReserve, 180000)
        dI.plan.reserveSameDayPaydayBills = true
        let strictI = try PlanEngine.run(dI, today: "2026-12-15")
        XCTAssertEqual(strictI.reserve, 180000)
        XCTAssertEqual(strictI.available, 65000)

        // Sec 02 J: useCustomAccounts=true with archived custom card alerts instead of silently pulling in savings card
        var dJ = sample()
        dJ.accounts.append(Account(id: "savings", name: "大额储蓄卡", initialBalance: 10000))
        dJ.accounts[0].archived = true
        dJ.plan.useCustomAccounts = true
        dJ.plan.accounts = ["a"]
        let resJ = try PlanEngine.run(dJ, today: "2026-12-15")
        XCTAssertEqual(resJ.needsAccountReselect, true)
        XCTAssertEqual(resJ.balance, 0)
        XCTAssertTrue(resJ.alerts.contains(where: { $0.contains("参与计算的账户") }))

        // Sec 02 F: strict salary binding by txId
        var dF = sample()
        dF.plan.matchPaydayByCategory = false
        dF.transactions = [Transaction(id: "sal-real", date: "2026-12-15", type: .income, category: "发薪", accountId: "a", amount: 8000)]
        let unboundF = try PlanEngine.run(dF, today: "2026-12-15")
        XCTAssertTrue(unboundF.alerts.contains(where: { $0.contains("尚未匹配到工资收入") }))
        dF.plan.salaryTxIds = ["sal-real"]
        let boundF = try PlanEngine.run(dF, today: "2026-12-15")
        XCTAssertFalse(boundF.alerts.contains(where: { $0.contains("尚未匹配到工资收入") }))
    }

    @MainActor func testMergedExcessRefundConflictDetectionAndResolution() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LedgerStore(baseDirectory: url)

        var local = sample()
        local.transactions = [
            Transaction(id: "exp-300", date: "2026-12-10", type: .expense, category: "购物", accountId: "a", amount: 300, createdAt: 100, updatedAt: 100, reimburseStatus: .pending),
            Transaction(id: "ref-a", date: "2026-12-12", type: .income, category: "退款", accountId: "a", amount: 200, createdAt: 110, updatedAt: 110, refundForTxId: "exp-300", offsetExpenseCategory: "购物")
        ]
        try await store.save(local, autoDailySnapshot: false)

        // Case 1: 300 vs 200 + 200 -> conflict surfaced, merge blocked until resolved, NEVER auto-truncated
        var incomingExcess = sample()
        incomingExcess.transactions = [
            Transaction(id: "exp-300", date: "2026-12-10", type: .expense, category: "购物", accountId: "a", amount: 300, createdAt: 100, updatedAt: 100, reimburseStatus: .pending),
            Transaction(id: "ref-b", date: "2026-12-13", type: .income, category: "报销入账", accountId: "a", amount: 200, createdAt: 120, updatedAt: 120, refundForTxId: "exp-300", offsetExpenseCategory: "购物")
        ]
        let excessData = try await store.encodeDocument(incomingExcess)

        let state = AppState(store: store)
        await state.loadInitialData()
        try await state.stageImport(data: excessData, filename: "peer.json")
        let conflict = try XCTUnwrap(state.pendingImport?.diff.refundConflicts.first)
        XCTAssertEqual(conflict.expenseAmountCents, 30000)
        XCTAssertEqual(conflict.totalRefundCents, 40000)
        XCTAssertEqual(conflict.excessCents, 10000)

        // Confirming while conflict unresolved MUST be blocked
        await state.applyPendingImport(mode: .merge)
        XCTAssertNotNil(state.pendingImport)
        XCTAssertNotNil(state.importFailure)

        // Resolve by converting ref-b to ordinary income (preserving exact 200.00 amount without truncation)
        state.resolvePendingImportRefundConflict(expenseId: "exp-300", resolution: .convertRefundToOrdinaryIncome("ref-b"))
        XCTAssertEqual(state.pendingImport?.diff.refundConflicts.isEmpty, true)
        await state.applyPendingImport(mode: .merge)
        XCTAssertNil(state.pendingImport)
        let savedRefB = try XCTUnwrap(state.document.transactions.first(where: { $0.id == "ref-b" }))
        XCTAssertEqual(savedRefB.amount, 200)
        XCTAssertNil(savedRefB.refundForTxId)
        XCTAssertNil(savedRefB.offsetExpenseCategory)

        // Case 2: 300 vs 100 + 200 -> merges cleanly with 0 conflicts and marks reimbursed
        var localValid = sample()
        localValid.transactions = [
            Transaction(id: "exp-ok", date: "2026-12-10", type: .expense, category: "购物", accountId: "a", amount: 300, reimburseStatus: .pending),
            Transaction(id: "ref-100", date: "2026-12-11", type: .income, category: "退款", accountId: "a", amount: 100, refundForTxId: "exp-ok", offsetExpenseCategory: "购物")
        ]
        var peerValid = sample()
        peerValid.transactions = [
            Transaction(id: "exp-ok", date: "2026-12-10", type: .expense, category: "购物", accountId: "a", amount: 300, reimburseStatus: .pending),
            Transaction(id: "ref-200", date: "2026-12-12", type: .income, category: "报销入账", accountId: "a", amount: 200, refundForTxId: "exp-ok", offsetExpenseCategory: "购物")
        ]
        let diffValid = LedgerStore.analyzeImport(incoming: peerValid, current: localValid, sourceName: "valid.json")
        XCTAssertTrue(diffValid.refundConflicts.isEmpty)
        let mergedValid = LedgerStore.merge(incoming: peerValid, into: localValid)
        XCTAssertEqual(mergedValid.transactions.first(where: { $0.id == "exp-ok" })?.reimburseStatus, .reimbursed)
    }

    @MainActor func testConcurrentShortcutDuringOverwriteRefreshesPreviewBeforeReplacing() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LedgerStore(baseDirectory: url)
        let base = sample()
        try await store.save(base, autoDailySnapshot: false)

        var incoming = base
        incoming.transactions = [row("incoming-only", amount: 88)]
        let incomingData = try await store.encodeDocument(incoming)

        let state = AppState(store: store)
        await state.loadInitialData()
        try await state.stageImport(data: incomingData, filename: "full.json")
        _ = try await store.appendIntent(row("shortcut-during-overwrite", amount: 15), candidates: base.accounts)

        // First overwrite attempt MUST abort and refresh preview so user sees the newly arrived shortcut tx
        await state.applyPendingImport(mode: .overwrite)
        XCTAssertNotNil(state.pendingImport)
        XCTAssertNotNil(state.pendingImport?.refreshedNotice)
        XCTAssertTrue(state.document.transactions.contains(where: { $0.id == "shortcut-during-overwrite" }))
    }

    @MainActor func testRecurringRuleTrashRestorePreventsDuplicateAndLegacyNoBackfill() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 2450))
        let rule = RecurringRule(id: "r-rent", title: "月供", dayOfMonth: 20, type: .expense, category: "贷款", accountId: "a", amount: 1800, createdMonth: "2026-12")
        state.upsertRecurringRule(rule)

        let dec20 = try XCTUnwrap(LedgerDate.date(from: "2026-12-20"))
        state.confirmRecurringRule(rule, now: dec20)
        let txId = try XCTUnwrap(state.document.transactions.first(where: { $0.fixedRule == "r-rent" })?.id)
        state.deleteTransaction(id: txId)
        let trashItem = try XCTUnwrap(state.document.plan.trash.first(where: { $0.id == txId }))

        // Restore from Trash re-marks period confirmed (reserve back to 0, available stays 650)
        state.restoreItem(trashItem)
        let afterRestore = try PlanEngine.run(state.document, today: "2026-12-20")
        XCTAssertEqual(afterRestore.reserve, 0)
        XCTAssertEqual(afterRestore.available, 65000)

        // Attempting to confirm the same period again MUST be blocked (max 1 deduction per period)
        let beforeCount = state.document.transactions.count
        state.confirmRecurringRule(rule, now: dec20)
        XCTAssertEqual(state.document.transactions.count, beforeCount)

        // Legacy rule without createdMonth on 2027-01-16 MUST NOT backfill 2026-11 or earlier as overdue
        var legacy = sample()
        legacy.recurringRules = [RecurringRule(id: "old", title: "旧房租", dayOfMonth: 20, type: .expense, category: "住房", accountId: "a", amount: 1000, lastHandledMonth: nil, createdMonth: nil, periodStates: nil)]
        let pLegacy = try PlanEngine.run(legacy, today: "2027-01-16")
        XCTAssertFalse(pLegacy.scheduled.contains(where: { $0.date.hasPrefix("2026-") }))
    }

    func testUnifiedFutureAndPlannedCutoffAcrossEngineAndCalculator() throws {
        var d = sample()
        let futureSal = Transaction(id: "fut", date: "2026-12-16", type: .income, category: "工资", accountId: "a", amount: 5000, isPendingPlanned: true)
        d.transactions = [futureSal]
        // Actual balance & stats as of 2026-12-15 exclude future/planned
        XCTAssertEqual(LedgerCalculator.accountBalance(for: "a", in: d, asOf: "2026-12-15"), 2450)
        XCTAssertEqual(LedgerCalculator.netWorth(in: d, asOf: "2026-12-15"), 2450)
        XCTAssertEqual(LedgerCalculator.periodSummary(year: 2026, month: 12, in: d, asOf: "2026-12-15").income, 0)
        XCTAssertEqual(try PlanEngine.run(d, today: "2026-12-15").balance, 245000)
        // Planned mode includes it transparently
        XCTAssertEqual(LedgerCalculator.accountBalance(for: "a", in: d, asOf: "2026-12-15", includePlanned: true), 7450)
        XCTAssertEqual(LedgerCalculator.periodSummary(year: 2026, month: 12, in: d, asOf: "2026-12-15", includePlanned: true).income, 5000)
    }

    func testAllocationLinkValidationAndCycleCandidateFilter() {
        var d = sample()
        d.accounts.append(Account(id: "save", name: "储蓄卡", initialBalance: 0))
        let alloc = Allocation(id: "al-dec", date: "2026-12-15", source: "工资", fromAccountId: "a", toAccountId: "save", amount: 1800, note: "月供储备")
        d.allocations = [alloc]

        // Old transfer from 2 months ago excluded by default candidate window, included when includeHistory=true
        let oldTrf = Transaction(id: "trf-old", date: "2026-10-15", type: .transfer, category: "资金划转", accountId: "a", toAccountId: "save", amount: 1800)
        let curTrf = Transaction(id: "trf-cur", date: "2026-12-16", type: .transfer, category: "资金划转", accountId: "a", toAccountId: "save", amount: 1800)
        d.transactions = [oldTrf, curTrf]
        XCTAssertEqual(d.candidateTransfers(for: alloc, cycleStart: "2026-12-15", cycleEnd: "2026-12-27", includeHistory: false).map(\.id), ["trf-cur"])
        XCTAssertEqual(d.candidateTransfers(for: alloc, cycleStart: "2026-12-15", cycleEnd: "2026-12-27", includeHistory: true).map(\.id), ["trf-cur", "trf-old"])

        // Link curTrf -> matched; edit amount to 100 -> partial(100, remaining 1700); turn include=false -> mismatched
        d.transactions[1].sourceAllocation = alloc.id
        if case .matched = d.allocationLinkStatus(for: alloc) {} else { XCTFail("Expected matched") }
        d.transactions[1].amount = 100
        if case .partial(_, let paid, let rem) = d.allocationLinkStatus(for: alloc) {
            XCTAssertEqual(paid, 10000)
            XCTAssertEqual(rem, 170000)
        } else { XCTFail("Expected partial") }
        d.transactions[1].include = false
        if case .mismatched = d.allocationLinkStatus(for: alloc) {} else { XCTFail("Expected mismatched") }
    }

    func testRefundMonthNetBreakdownAndLegacySchema1Decode() async throws {
        // Negative refund-month transparency
        var d = sample()
        d.transactions = [
            Transaction(id: "gas-prev", date: "2026-11-28", type: .expense, category: "汽车油费", accountId: "a", amount: 200),
            Transaction(id: "gas-ref", date: "2026-12-02", type: .income, category: "退款", accountId: "a", amount: 100, refundForTxId: "gas-prev", offsetExpenseCategory: "汽车油费"),
            Transaction(id: "food", date: "2026-12-03", type: .expense, category: "餐饮", accountId: "a", amount: 80)
        ]
        let dec = LedgerCalculator.periodSummary(year: 2026, month: 12, in: d)
        XCTAssertEqual(dec.expense, -20)
        let netRows = LedgerCalculator.categoryNetBreakdown(rows: dec.countedTransactions)
        let gasRow = try XCTUnwrap(netRows.first(where: { $0.name == "汽车油费" }))
        XCTAssertEqual(gasRow.netExpense, -100)
        XCTAssertEqual(gasRow.refundOffset, 100)

        // Legacy 3.0 schema-1 JSON without any 3.0.1/3.1 fields must decode cleanly
        let legacyJSON = """
        {
          "meta": {"schema": 1, "app": "记账", "currency": "CNY", "platforms": ["ios"]},
          "settings": {"hidePing": false},
          "accounts": [{"id": "a", "name": "工资卡", "bank": "", "tail": "", "tint": "#007aff", "initialBalance": 2450}],
          "incomeCategories": ["工资"],
          "expenseCategories": [{"name": "餐饮", "budget": 500}],
          "goals": [],
          "transactions": [{"id": "tx-1", "date": "2026-12-15", "type": "expense", "category": "餐饮", "accountId": "a", "amount": 18.2, "note": "咖啡", "include": true}],
          "allocations": [],
          "recurringRules": [{"id": "r1", "title": "月供", "dayOfMonth": 20, "type": "expense", "category": "贷款", "accountId": "a", "amount": 1800, "note": "", "enabled": true, "lastHandledMonth": ""}],
          "plan": {"salary": 15, "bonus": 28, "accounts": ["a"], "firstLimit": 0, "secondLimit": 0, "reserve": 0}
        }
        """
        let store = LedgerStore(baseDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let decoded = try await store.decodeDocument(from: Data(legacyJSON.utf8), external: true)
        XCTAssertEqual(LedgerCalculator.accountBalance(for: "a", in: decoded), 2431.8)
        XCTAssertEqual(decoded.plan.refundRestoresPhaseCap, false)
        XCTAssertEqual(decoded.plan.useCustomAccounts, false)
    }

    func testSyntheticBackupCapacity24_26_50MiBAndEncryptedRestore() async throws {
        // Synthetic base64 receipt stress test across 24 MiB, 26 MiB, and 50 MiB boundaries (zero real user data)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LedgerStore(baseDirectory: url)
        let chunk = String(repeating: "A", count: 1_500_000) // ~1.43 MiB ASCII per synthetic receipt

        func buildSyntheticLedger(receiptCount: Int) -> LedgerDocument {
            var doc = sample()
            doc.transactions.append(Transaction(id: "exp-base", date: "2026-12-10", type: .expense, category: "购物", accountId: "a", amount: 300))
            doc.transactions.append(Transaction(id: "ref-base", date: "2026-12-11", type: .income, category: "退款", accountId: "a", amount: 100, refundForTxId: "exp-base", offsetExpenseCategory: "购物"))
            for i in 0..<receiptCount {
                var t = row("syn-\(i)", amount: 10)
                t.receipt = chunk
                doc.transactions.append(t)
            }
            return doc
        }

        // 1) ~24 MiB (16 synthetic receipts) -> plain external JSON import MUST succeed
        let doc24 = buildSyntheticLedger(receiptCount: 16)
        let data24 = try await store.encodeDocument(doc24)
        XCTAssertLessThan(data24.count, LedgerStore.plainImportLimitBytes)
        XCTAssertGreaterThan(data24.count, 22 * 1024 * 1024)
        let read24 = try await store.decodeDocument(from: data24, external: true)
        XCTAssertEqual(read24.transactions.count, doc24.transactions.count)
        XCTAssertEqual(LedgerCalculator.accountBalance(for: "a", in: read24), LedgerCalculator.accountBalance(for: "a", in: doc24))

        // 2) ~26 MiB (18 synthetic receipts) -> plain external JSON import MUST reject with fileTooLarge,
        //    while SecureArchive (.ledger3) encrypted restore MUST succeed losslessly
        let doc26 = buildSyntheticLedger(receiptCount: 18)
        let data26 = try await store.encodeDocument(doc26)
        XCTAssertGreaterThan(data26.count, LedgerStore.plainImportLimitBytes)
        do {
            _ = try await store.decodeDocument(from: data26, external: true)
            XCTFail("Expected fileTooLarge for >25 MiB external plain JSON")
        } catch LedgerStoreError.fileTooLarge {
            // Expected guard preserved
        }
        let key = SecureArchive.newKey()
        let sealed26 = try SecureArchive.seal(data26, using: key)
        let opened26 = try SecureArchive.open(sealed26, using: key)
        let restored26 = try await store.decodeDocument(from: opened26, external: false)
        XCTAssertEqual(restored26.transactions.count, doc26.transactions.count)
        XCTAssertEqual(restored26.transactions.filter { $0.receipt != nil }.count, 18)
        XCTAssertEqual(LedgerCalculator.accountBalance(for: "a", in: restored26), LedgerCalculator.accountBalance(for: "a", in: doc26))
        XCTAssertEqual(restored26.settled("exp-base"), 100)

        // 3) ~50 MiB (35 synthetic receipts) -> SecureArchive (.ledger3) round-trip + decode succeeds losslessly
        let doc50 = buildSyntheticLedger(receiptCount: 35)
        let data50 = try await store.encodeDocument(doc50)
        XCTAssertGreaterThan(data50.count, 49 * 1024 * 1024)
        let sealed50 = try SecureArchive.seal(data50, using: key)
        let opened50 = try SecureArchive.open(sealed50, using: key)
        let restored50 = try await store.decodeDocument(from: opened50, external: false)
        XCTAssertEqual(restored50.transactions.count, doc50.transactions.count)
        XCTAssertEqual(restored50.transactions.filter { $0.receipt != nil }.count, 35)
        XCTAssertEqual(LedgerCalculator.accountBalance(for: "a", in: restored50), LedgerCalculator.accountBalance(for: "a", in: doc50))
    }

    // MARK: - 3.1 / Phase 2 Scenario & UI Contract Tests

    @MainActor func testScenario1PaydayCoffeeAddAndDeleteRestoresExactCents() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.today = "2026-12-15"
        state.upsertAccount(Account(id: "salary", name: "工资卡", initialBalance: 590))
        state.upsertAccount(Account(id: "saving", name: "储蓄卡", initialBalance: 0))
        state.changePlan { p in
            p.accounts = ["salary"]
            p.useCustomAccounts = true
            p.livingBudget = 150000
        }
        state.upsertRecurringRule(RecurringRule(id: "loan-bill", title: "月供", dayOfMonth: 20, type: .expense, category: "住房", accountId: "salary", amount: 1800, createdMonth: "2026-12"))

        // Fictional Scenario 1 records (matching HTML design spec):
        // Salary +4500, Transfer to savings -2000, Living expenses: 18+32+270+320 = 640 => salary card balance = 590 + 4500 - 2000 - 640 = 2450
        state.upsertTransaction(Transaction(id: "s1-sal", date: "2026-12-15", type: .income, category: "工资", accountId: "salary", amount: 4500, note: "工资到账"))
        state.upsertTransaction(Transaction(id: "s1-trf", date: "2026-12-15", type: .transfer, category: "储蓄划转", accountId: "salary", toAccountId: "saving", amount: 2000, note: "转入储蓄卡"))
        state.upsertTransaction(Transaction(id: "s1-lunch", date: "2026-12-15", type: .expense, category: "餐饮", accountId: "salary", amount: 18, note: "午餐"))
        state.upsertTransaction(Transaction(id: "s1-metro", date: "2026-12-15", type: .expense, category: "交通", accountId: "salary", amount: 32, note: "地铁充值"))
        state.upsertTransaction(Transaction(id: "s1-daily", date: "2026-12-12", type: .expense, category: "购物", accountId: "salary", amount: 270, note: "日用品"))
        state.upsertTransaction(Transaction(id: "s1-gas", date: "2026-12-08", type: .expense, category: "交通", accountId: "salary", amount: 320, note: "加油"))

        let before = try PlanEngine.run(state.document, today: "2026-12-15")
        XCTAssertEqual(before.balance, 245000)
        XCTAssertEqual(before.reserve, 180000)
        XCTAssertEqual(before.available, 65000)
        XCTAssertEqual(before.days, 13)
        XCTAssertEqual(before.daily, 5000)
        XCTAssertEqual(LedgerCalculator.livingExpense(year: 2026, month: 12, in: state.document, asOf: "2026-12-15"), 640)

        // Record coffee ¥18.20 -> available 631.80, daily 48.60, living 658.20
        state.upsertTransaction(Transaction(id: "s1-coffee", date: "2026-12-15", type: .expense, category: "餐饮", accountId: "salary", amount: 18.20, note: "咖啡"))
        let afterCoffee = try PlanEngine.run(state.document, today: "2026-12-15")
        XCTAssertEqual(afterCoffee.available, 63180)
        XCTAssertEqual(afterCoffee.daily, 4860)
        XCTAssertEqual(LedgerCalculator.livingExpense(year: 2026, month: 12, in: state.document, asOf: "2026-12-15"), 658.2)

        // Delete coffee -> restores 650.00 / 50.00 / 640.00 exactly
        state.deleteTransaction(id: "s1-coffee")
        let restored = try PlanEngine.run(state.document, today: "2026-12-15")
        XCTAssertEqual(restored.available, 65000)
        XCTAssertEqual(restored.daily, 5000)
        XCTAssertEqual(LedgerCalculator.livingExpense(year: 2026, month: 12, in: state.document, asOf: "2026-12-15"), 640)
    }

    @MainActor func testScenario2CrossYearOverdueBillConfirmationKeepsAvailableStable() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.today = "2027-01-01"
        state.upsertAccount(Account(id: "salary", name: "工资卡", initialBalance: 2450))
        state.upsertAccount(Account(id: "saving", name: "储蓄卡", initialBalance: 2000))
        state.changePlan { p in
            p.accounts = ["salary"]
            p.useCustomAccounts = true
            p.livingBudget = 150000
        }
        let rule = RecurringRule(id: "loan-bill", title: "月供", dayOfMonth: 20, type: .expense, category: "住房", accountId: "salary", amount: 1800, createdMonth: "2026-12")
        state.upsertRecurringRule(rule)

        let before = try PlanEngine.run(state.document, today: "2027-01-01")
        XCTAssertEqual(before.balance, 245000)
        XCTAssertEqual(before.reserve, 180000)
        XCTAssertEqual(before.available, 65000)
        XCTAssertEqual(before.days, 14)
        XCTAssertEqual(before.daily, 4642)
        XCTAssertEqual(before.scheduled.first?.isOverdue, true)
        XCTAssertEqual(before.scheduled.first?.effectiveMonth, "2026-12")

        // Confirm overdue 2026-12 bill on 2027-01-01 -> balance 650, reserve 0, available stays 650, Jan living expense stays 0
        let jan1 = try XCTUnwrap(LedgerDate.date(from: "2027-01-01"))
        state.confirmRecurringRule(rule, forMonth: "2026-12", now: jan1)
        let afterConfirm = try PlanEngine.run(state.document, today: "2027-01-01")
        XCTAssertEqual(afterConfirm.balance, 65000)
        XCTAssertEqual(afterConfirm.reserve, 0)
        XCTAssertEqual(afterConfirm.available, 65000)
        XCTAssertEqual(afterConfirm.daily, 4642)
        XCTAssertEqual(LedgerCalculator.livingExpense(year: 2027, month: 1, in: state.document, asOf: "2027-01-01"), 0)

        // Delete confirmed bill tx -> restores balance 2450 and reserve 1800, available STILL 650
        let paidId = try XCTUnwrap(state.document.transactions.first(where: { $0.fixedRule == "loan-bill" })?.id)
        state.deleteTransaction(id: paidId)
        let afterUndo = try PlanEngine.run(state.document, today: "2027-01-01")
        XCTAssertEqual(afterUndo.balance, 245000)
        XCTAssertEqual(afterUndo.reserve, 180000)
        XCTAssertEqual(afterUndo.available, 65000)
    }

    func testDashboardAndPrivacyMaskingConsistency() {
        XCTAssertEqual(HomeModuleID.defaultOrder.count, 12)
        XCTAssertEqual(Set(HomeModuleID.defaultOrder), Set(HomeModuleID.allCases))
        XCTAssertEqual(HomeModuleID.defaultOrder.filter { !HomeModuleID.defaultHidden.contains($0) },
                       [.heroBalance, .allocationFlow, .budgetAlert, .loans, .agenda, .recentTx, .trendChart, .breakdown])
        XCTAssertEqual(HomeModuleID.hiddenForUpgrade(order: [], hidden: []), HomeModuleID.defaultHidden)
        // Privacy mask guarantees zero leakage across signs
        XCTAssertEqual(MoneyMath.format(650.0, hidden: true), "¥••••")
        XCTAssertEqual(MoneyMath.format(-1800.0, signed: true, hidden: true), "¥••••")
        XCTAssertEqual(MoneyMath.format(0, hidden: true), "¥••••")
    }

    func testDashboardUpgradePreservesSelection() {
        let old: [HomeModuleID] = [.recentTx, .budgetAlert, .netWorth, .breakdown, .trendChart, .heroBalance]
        let order = HomeModuleID.sanitize(old + [.recentTx])
        let hidden = HomeModuleID.hiddenForUpgrade(order: old, hidden: [.trendChart])
        XCTAssertEqual(order.filter { !hidden.contains($0) }, [.recentTx, .budgetAlert, .loans, .netWorth, .breakdown, .heroBalance, .allocationFlow])
        XCTAssertEqual(order.count, 12)
        XCTAssertEqual(HomeModuleID.hiddenForUpgrade(order: order, hidden: []), Set<HomeModuleID>())
        XCTAssertEqual(HomeModuleID.hiddenForUpgrade(order: old, hidden: Set(old)), HomeModuleID.defaultHidden)
    }

    func testDashboardCutoffAndNetRanking() {
        var d = sample()
        var future = row("later", amount: 1000)
        future.date = "2026-12-16"
        var memo = row("memo", amount: 800)
        memo.include = false
        var planned = row("plan", amount: 300)
        planned.isPendingPlanned = true
        let credit = Transaction(id: "refund", date: "2026-12-15", type: .income, category: "退款",
                                 accountId: "a", amount: 90, refundForTxId: "a1", offsetExpenseCategory: "交通")
        d.transactions = [future, memo, planned, row("a1", amount: 100), row("a2", amount: 20), credit]
        let today = "2026-12-15"
        let cur = LedgerCalculator.periodSummary(year: 2026, month: 12, in: d, asOf: today)
        let values = DashboardMetrics(summary: cur, today: today, ledger: d)
        XCTAssertEqual(values.biggest.map(\.id), ["a2","a1"])
        XCTAssertEqual(values.biggest.map(\.cents), [2000,1000])
        XCTAssertEqual(values.peak?.cents, 3000)
        XCTAssertEqual(values.dailyNet, 2)
        XCTAssertEqual(values.expenseDays, 1)
        let recent = LedgerCalculator.dashboardRecent(in: d, year: 2026, month: 12, today: today)
        XCTAssertEqual(Set(recent.map(\.id)), Set(["memo","a1","a2","refund"]))
    }

    func testDashboardPendingDoesNotUseFutureReceipts() {
        var d = sample()
        var original = row("cost", amount: 100)
        original.reimburseStatus = .reimbursed
        original.reimbursedAmount = 100
        let early = Transaction(id: "partial", date: "2027-01-01", type: .income, category: "报销入账", accountId: "a", amount: 60,
                                refundForTxId: "cost", offsetExpenseCategory: "交通")
        let later = Transaction(id: "rest", date: "2027-01-10", type: .income, category: "报销入账", accountId: "a", amount: 40,
                                refundForTxId: "cost", offsetExpenseCategory: "交通")
        d.transactions = [original, early, later]
        let cur = LedgerCalculator.periodSummary(year: 2026, month: 12, in: d, asOf: "2027-01-05")
        let stats = DashboardMetrics(summary: cur, today: "2027-01-05", ledger: d)
        XCTAssertEqual(stats.pendingTotal, 4000)
        XCTAssertEqual(LedgerCalculator.pendingReimbursements(in: d, asOf: "2027-01-05").total, 40)
        let filter = LedgerFilter(year: 2026, month: 12, type: .reimbursePending)
        let result = LedgerCalculator.filteredLedger(doc: d, filter: filter, asOf: "2027-01-05")
        XCTAssertEqual(result.transactions.map(\.id), ["cost"])
        XCTAssertEqual(LedgerCalculator.pendingReimbursements(in: d, asOf: "2027-01-10").total, 0)
        XCTAssertEqual(stats.biggest.first?.cents, 10000)
        XCTAssertEqual(DashboardMetrics(summary: cur, today: "2027-01-10", ledger: d).pendingTotal, 0)
    }

    func testDashboardElapsedLeapAndFuture() {
        let d = sample(), today = "2024-02-29"
        for (m, expected) in [(0,60),(2,29),(3,0)] {
            let cur = LedgerCalculator.periodSummary(year: 2024, month: m, in: d, asOf: today)
            let v = DashboardMetrics(summary: cur, today: today, ledger: d)
            XCTAssertEqual(v.elapsed, expected)
            XCTAssertEqual(v.dailyNet == nil, m == 3)
        }
        XCTAssertEqual(LedgerCalculator.chartEnd(year: 2024, month: 0, today: today), 2)
        XCTAssertEqual(LedgerCalculator.chartEnd(year: 2024, month: 3, today: today), 0)
        XCTAssertEqual(LedgerCalculator.chartEnd(year: 2023, month: 0, today: today), 12)
    }

    func testFixedBillCandidateExcludesWrongMonthAndAccount() {
        let r = RecurringRule(title: "转入", dayOfMonth: 20, type: .transfer, category: "转账",
                              accountId: "a", toAccountId: "b", amount: 100)
        var t = Transaction(date: "2026-12-10", type: .transfer, category: "转账", accountId: "a", toAccountId: "b", amount: 100)
        func link(_ x: Transaction) -> Bool { LedgerCalculator.canLinkBill(x, to: r, month: "2026-12", today: "2026-12-15") }
        XCTAssertTrue(link(t))
        t.date = "2026-12-16"
        XCTAssertFalse(link(t))
        t.date = "2026-11-30"
        XCTAssertFalse(link(t))
        t.date = "2026-12-10"
        t.toAccountId = "c"
        XCTAssertFalse(link(t))
        t.toAccountId = "b"
        t.balanceOnly = true
        XCTAssertFalse(link(t))
        t.balanceOnly = nil
        t.paymentKey = "paid"
        XCTAssertFalse(link(t))
    }

    @MainActor func testMissingCandidateCannotCreateAnotherBill() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.today = "2026-12-15"
        state.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 2450))
        let rule = RecurringRule(title: "通勤", dayOfMonth: 10, type: .expense, category: "交通", accountId: "a", amount: 3)
        state.upsertRecurringRule(rule)
        let now = try XCTUnwrap(LedgerDate.date(from: state.today))
        state.confirmRecurringRule(rule, existingTx: row("missing"), now: now)
        XCTAssertTrue(state.document.transactions.isEmpty)
        XCTAssertFalse(try XCTUnwrap(state.document.recurringRules.first).isHandled(in: "2026-12"))
    }

    func testCreditAndSavingsGoalIgnoreFutureRows() throws {
        var d = sample()
        let credit = Account(id: "credit", name: "信用卡", initialBalance: 0, kind: .credit, creditLimit: 500)
        d.accounts.append(credit)
        d.transactions = [Transaction(date: "2026-12-20", type: .expense, category: "交通", accountId: "credit", amount: 100),
                          Transaction(date: "2026-12-20", type: .income, category: "收入", accountId: "a", amount: 500)]
        let today = "2026-12-15"
        let now = try XCTUnwrap(LedgerDate.date(from: today))
        XCTAssertEqual(LedgerCalculator.creditCardInfo(for: credit, in: d, now: now)?.availableCredit, 500)
        let goal = SavingsGoal(id: "g", name: "储蓄", target: 3000, due: "2028-12-31", accountId: "a")
        XCTAssertEqual(LedgerCalculator.goalProgress(for: goal, in: d, asOf: today).remaining, 550)
    }

    @MainActor func testDisabledRuleDoesNotInventBillsDuringPause() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.today = "2026-12-15"
        state.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 2450))
        var r = RecurringRule(title: "会员", dayOfMonth: 20, type: .expense, category: "订阅", accountId: "a", amount: 10)
        state.upsertRecurringRule(r)
        r.enabled = false
        state.upsertRecurringRule(r)
        r = try XCTUnwrap(state.document.recurringRules.first)
        XCTAssertEqual(r.pausedFromMonth, "2026-12")
        state.today = "2027-03-18"
        r.enabled = true
        state.upsertRecurringRule(r)
        let plan = try PlanEngine.run(state.document, today: state.today)
        XCTAssertEqual(plan.reserve, 1000)
        XCTAssertFalse(plan.scheduled.contains { $0.isOverdue })
    }

    @MainActor func testEarlyPaymentRestoreKeepsOriginalBillMonth() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.today = "2026-12-28"
        state.upsertAccount(Account(id: "a", name: "测试", initialBalance: 2450))
        let rule = RecurringRule(id: "next-rent", title: "租金", dayOfMonth: 5, type: .expense,
                                 category: "住房", accountId: "a", amount: 550, createdMonth: "2027-01")
        state.upsertRecurringRule(rule)
        let date = try XCTUnwrap(LedgerDate.date(from: state.today))
        state.confirmRecurringRule(rule, forMonth: "2027-01", now: date)
        let payment = try XCTUnwrap(state.document.transactions.first)
        XCTAssertEqual(payment.date, state.today)
        XCTAssertEqual(payment.fixedPeriodMonth, "2027-01")
        state.deleteTransaction(id: payment.id)
        let deleted = try XCTUnwrap(state.document.plan.trash.first)
        state.restoreItem(deleted)
        let restored = try XCTUnwrap(state.document.recurringRules.first)
        XCTAssertTrue(restored.isHandled(in: "2027-01"))
        XCTAssertFalse(restored.isHandled(in: "2026-12"))
        let plan = try PlanEngine.run(state.document, today: state.today)
        XCTAssertEqual(plan.reserve, 0)
        XCTAssertEqual(plan.balance, 190000)
    }

    @MainActor func testAlreadyConfirmedCannotBeSkippedFromStaleView() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.today = "2026-12-20"
        state.upsertAccount(Account(id: "a", name: "测试", initialBalance: 2450))
        let rule = RecurringRule(title: "租金", dayOfMonth: 20, type: .expense, category: "住房", accountId: "a", amount: 500)
        state.upsertRecurringRule(rule)
        let date = try XCTUnwrap(LedgerDate.date(from: state.today))
        state.confirmRecurringRule(rule, now: date)
        state.skipRecurringRule(rule, now: date)
        let current = try XCTUnwrap(state.document.recurringRules.first)
        XCTAssertEqual(current.periodStatus(for: "2026-12"), .confirmed)
        XCTAssertEqual(state.document.transactions.count, 1)
    }

    func testThemeMigrationAllSixAndDefault() throws {
        let key = "LedgerThemeTests-" + UUID().uuidString
        let d = try XCTUnwrap(UserDefaults(suiteName: key))
        defer { d.removePersistentDomain(forName: key) }
        XCTAssertEqual(ThemePreferences.load(from: d, photoAvailable: false).style, .systemGlass)
        let oldKeys = ["defaultAura", "frostedWallpaper", "minimalPaper", "warmEditorial", "midnightFinance", "pineMist"]
        XCTAssertEqual(AppThemeStyle.customStyles.map(\.rawValue), oldKeys)
        for name in oldKeys {
            d.set(name, forKey: "ledger.theme.style")
            d.set("dark", forKey: "ledger.theme.appearance")
            let config = ThemePreferences.load(from: d, photoAvailable: true)
            XCTAssertEqual(config.style.rawValue, name)
            XCTAssertEqual(config.appearance, .dark)
            XCTAssertTrue(config.hasCustomWallpaper)
        }
    }

    func testThemePresetStaysSelectedEvenWithSavedPhoto() throws {
        let key = "LedgerThemeTests-" + UUID().uuidString
        let d = try XCTUnwrap(UserDefaults(suiteName: key))
        defer { d.removePersistentDomain(forName: key) }
        var config = ThemeConfiguration()
        config.usePhoto()
        XCTAssertEqual(config.style, .frostedWallpaper)
        XCTAssertTrue(config.hasCustomWallpaper)
        XCTAssertEqual(BuiltinWallpaperPreset.allCases.count, 4)
        for preset in BuiltinWallpaperPreset.allCases {
            config.selectPreset(preset)
            ThemePreferences.save(config, to: d)
            let restored = ThemePreferences.load(from: d, photoAvailable: true)
            XCTAssertEqual(restored.builtinWallpaper, preset)
            XCTAssertFalse(restored.hasCustomWallpaper)
            XCTAssertEqual(restored.wallpaperSummary, preset.title)
        }
        config.usePhoto()
        config.style = .minimalPaper
        ThemePreferences.save(config, to: d)
        let restored = ThemePreferences.load(from: d, photoAvailable: true)
        XCTAssertTrue(restored.hasCustomWallpaper)
        XCTAssertEqual(restored.style, .minimalPaper)
        XCTAssertFalse(ThemePreferences.load(from: d, photoAvailable: false).hasCustomWallpaper)
    }

    func testInvalidAppearancePreferencesFallBackAndClamp() throws {
        let key = "LedgerThemeTests-" + UUID().uuidString
        let d = try XCTUnwrap(UserDefaults(suiteName: key))
        defer { d.removePersistentDomain(forName: key) }
        d.set("unknown", forKey: "ledger.theme.style")
        d.set("unknown", forKey: "ledger.theme.appearance")
        d.set("unknown", forKey: "ledger.theme.builtinWallpaper")
        d.set(900.0, forKey: "ledger.theme.blur")
        d.set(-1.0, forKey: "ledger.theme.dim")
        d.set(1.0, forKey: "ledger.theme.cardOpacity")
        let config = ThemePreferences.load(from: d, photoAvailable: false)
        XCTAssertEqual(config.style, .systemGlass)
        XCTAssertEqual(config.appearance, .system)
        XCTAssertEqual(config.builtinWallpaper, .alpineMist)
        XCTAssertEqual(config.wallpaperBlur, 30)
        XCTAssertEqual(config.wallpaperDim, 0)
        XCTAssertEqual(config.cardOpacity, 0.92)
    }

    func testWallpaperResetLeavesPhotoAndAppearanceUntouched() {
        var c = ThemeConfiguration(style: .frostedWallpaper, appearance: .light,
                                   builtinWallpaper: .sunsetAmber, hasCustomWallpaper: true,
                                   wallpaperBlur: 30, wallpaperDim: 0.65, cardOpacity: 0.45)
        c.resetReadability()
        XCTAssertEqual(c, ThemeConfiguration(style: .frostedWallpaper, appearance: .light,
                                             builtinWallpaper: .sunsetAmber, hasCustomWallpaper: true))
    }

    func testSettingsEveryOptionHasOneGroup() {
        let items = SettingsGroup.allCases.flatMap(\.items)
        XCTAssertEqual(items.count, SettingsItem.allCases.count)
        XCTAssertEqual(Set(items), Set(SettingsItem.allCases))
        XCTAssertEqual(SettingsGroup.personalization.items, [.theme, .wallpaper, .layout])
        let noWatch = SettingsGroup.recording.visible(query: "", watchAvailable: false)
        XCTAssertFalse(noWatch.contains(.watch))
        XCTAssertTrue(SettingsGroup.recording.visible(query: "watch", watchAvailable: true).contains(.watch))
    }

    func testSettingsSearchAliasesAndEmptyState() {
        XCTAssertEqual(SettingsGroup.personalization.visible(query: " 相册 ", watchAvailable: false), [.wallpaper])
        XCTAssertEqual(SettingsGroup.personalization.visible(query: "松青", watchAvailable: false), [.theme])
        XCTAssertEqual(SettingsGroup.personalization.visible(query: "板块", watchAvailable: false), [.layout])
        XCTAssertEqual(SettingsGroup.storage.visible(query: "xlsx", watchAvailable: false), [.files])
        XCTAssertEqual(SettingsGroup.storage.visible(query: "清空", watchAvailable: false), [.health])
        XCTAssertTrue(SettingsGroup.privacy.visible(query: "not-a-setting", watchAvailable: false).isEmpty)
    }

    @MainActor func testWallpaperDownsamplingAndCorruptPhoto() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let box = CGRect(x: 0, y: 0, width: 2560, height: 1280)
        let original = UIGraphicsImageRenderer(size: box.size, format: format).image { context in
            UIColor.systemBlue.setFill()
            context.fill(box)
        }
        let data = try XCTUnwrap(original.pngData())
        let decoded = try XCTUnwrap(UIImage(data: WallpaperStore.prepareJPEG(data)))
        XCTAssertEqual(decoded.cgImage?.width, 2048)
        XCTAssertEqual(decoded.cgImage?.height, 1024)
        XCTAssertThrowsError(try WallpaperStore.prepareJPEG(Data([1, 2, 3])))
    }

    func testWallpaperStorageUsesLocalCopyAndReportsFailure() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("custom-wallpaper.jpg")
        let old = Data("first".utf8)
        try WallpaperStore.save(old, to: url)
        let invalid = url.appendingPathComponent("not-a-directory")
        XCTAssertThrowsError(try WallpaperStore.save(Data("second".utf8), to: invalid))
        XCTAssertEqual(try Data(contentsOf: url), old)
        try WallpaperStore.remove(at: url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: - 3.1.2 Full Audit Regression Tests (P0 / P1 / P2)

    func testCategoryBudgetItemUnbudgetedAndExactBoundaryAndDeletedOverride() {
        var d = sample()
        d.expenseCategories = [
            ExpenseCategory(name: "餐饮", budget: 500),
            ExpenseCategory(name: "交通", budget: 0)
        ]
        // Deleted category "旅游" has a per-month override in 2026-12
        d.plan.byCategory["2026-12"] = ["旅游": 1000]
        d.transactions = [
            Transaction(id: "t-food", date: "2026-12-10", type: .expense, category: "餐饮", accountId: "a", amount: 500),
            Transaction(id: "t-trans", date: "2026-12-11", type: .expense, category: "交通", accountId: "a", amount: 800),
            Transaction(id: "t-trip", date: "2026-12-12", type: .expense, category: "旅游", accountId: "a", amount: 400)
        ]

        let overview = LedgerCalculator.budgetOverview(year: 2026, month: 12, in: d, asOf: "2026-12-15")
        XCTAssertEqual(d.monthLimit("2026-12"), 1500)
        XCTAssertEqual(overview.totalBudget, 1500)

        let food = overview.items.first(where: { $0.name == "餐饮" })
        XCTAssertEqual(food?.isOver, false, "Exactly 100% spent must NOT report over budget")
        XCTAssertEqual(food?.isWarning, true)

        let trans = overview.items.first(where: { $0.name == "交通" })
        XCTAssertEqual(trans?.ratio, 0)
        XCTAssertEqual(trans?.isOver, false, "Unbudgeted category must NOT render as over budget")

        let trip = overview.items.first(where: { $0.name == "旅游" })
        XCTAssertEqual(trip?.budget, 1000)
        XCTAssertEqual(trip?.spent, 400)

        // Budgeted categories must sort ahead of unbudgeted categories
        XCTAssertEqual(overview.items.map(\.name), ["餐饮", "旅游", "交通"])

        // Strictly greater than budget IS over
        let overItem = CategoryBudgetItem(name: "测试", spent: 500.01, budget: 500)
        XCTAssertTrue(overItem.isOver)
    }

    func testFilteredLedgerRespectsAsOfCutoffAndSettlementIndexRefund() {
        var d = sample()
        d.transactions = [
            Transaction(id: "past", date: "2026-12-10", type: .expense, category: "购物", accountId: "a", amount: 200, reimburseStatus: .reimbursed, reimbursedAmount: 200),
            Transaction(id: "fut-exp", date: "2026-12-25", type: .expense, category: "购物", accountId: "a", amount: 900),
            Transaction(id: "fut-ref", date: "2026-12-26", type: .income, category: "报销入账", accountId: "a", amount: 200, refundForTxId: "past", offsetExpenseCategory: "购物")
        ]

        let all = LedgerCalculator.filteredLedger(doc: d, filter: LedgerFilter(year: 2026, month: 12), asOf: "2026-12-15")
        // Future rows stay visible in the list, but summary totals & day headers MUST respect asOf cutoff
        XCTAssertEqual(all.count, 3)
        XCTAssertEqual(all.totalExpense, 200)
        XCTAssertEqual(all.net, -200)
        let dec25 = all.groups.first(where: { $0.date == "2026-12-25" })
        XCTAssertEqual(dec25?.dayExpense, 0)

        // On 2026-12-15, "past" only has a future-dated reimbursement -> NOT treated as reimbursed under .refund
        let refundFiltered = LedgerCalculator.filteredLedger(doc: d, filter: LedgerFilter(year: 2026, month: 12, type: .refund), asOf: "2026-12-15")
        XCTAssertFalse(refundFiltered.transactions.contains(where: { $0.id == "past" }))
    }

    func testRepairQuarantinesCorruptedFileWithoutPollutingBackups() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LedgerStore(baseDirectory: url)
        let base = sample()
        try await store.save(base, autoDailySnapshot: false)
        for i in 1...20 {
            var snap = base
            snap.transactions = [row("h-\(i)")]
            _ = try await store.createBackup(reason: "healthy-\(i)", document: snap)
        }
        try Data("{broken-json".utf8).write(to: url.appendingPathComponent("ledger.json"))
        try await store.repair(base)

        let backups = await store.listBackups()
        XCTAssertEqual(backups.count, 20)
        XCTAssertFalse(backups.contains(where: { $0.reason.contains("恢复前原件") }))
        let quarantines = await store.listQuarantineFiles()
        XCTAssertEqual(quarantines.count, 1)
        let loaded = try await store.load()
        XCTAssertEqual(loaded, base)
    }

    @MainActor func testOverwriteImportBlocksRefundConflictAndResolvesCleanly() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LedgerStore(baseDirectory: url)
        let state = AppState(store: store)
        await state.loadInitialData()

        var incoming = sample()
        incoming.transactions = [
            Transaction(id: "e-300", date: "2026-12-10", type: .expense, category: "购物", accountId: "a", amount: 300),
            Transaction(id: "r-400", date: "2026-12-12", type: .income, category: "退款", accountId: "a", amount: 400, refundForTxId: "e-300", offsetExpenseCategory: "购物")
        ]
        let data = try await store.encodeDocument(incoming)
        try await state.stageImport(data: data, filename: "bad-overwrite.json")
        XCTAssertEqual(state.pendingImport?.diff.overwriteRefundConflicts.count, 1)

        // Overwrite MUST reject unresolved refund conflicts
        await state.applyPendingImport(mode: .overwrite)
        XCTAssertNotNil(state.pendingImport)
        XCTAssertNotNil(state.importFailure)

        // Resolve conflict in overwrite mode and confirm
        state.resolvePendingImportRefundConflict(expenseId: "e-300", resolution: .convertRefundToOrdinaryIncome("r-400"), mode: .overwrite)
        XCTAssertEqual(state.pendingImport?.diff.overwriteRefundConflicts.isEmpty, true)
        await state.applyPendingImport(mode: .overwrite)
        XCTAssertNil(state.pendingImport)
        XCTAssertEqual(state.document.transactions.count, 2)
        XCTAssertNil(state.document.transactions.first(where: { $0.id == "r-400" })?.refundForTxId)
    }

    @MainActor func testMergePreservesClearedBudgetOverridesAndRenamedArchivedCategories() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 1000))
        state.selectedYear = 2027
        state.selectedMonth = 1

        // Set then clear 2027-01 monthly & category overrides
        state.editBudget(category: nil, amount: 2500, onlyMonth: true)
        state.editBudget(category: "餐饮", amount: 600, onlyMonth: true)
        let olderBackup = state.document
        try await Task.sleep(for: .milliseconds(20))
        state.clearMonthBudgetOverride(category: nil)
        state.clearMonthBudgetOverride(category: "餐饮")

        let merged = LedgerStore.merge(incoming: olderBackup, into: state.document)
        XCTAssertNil(merged.plan.monthly["2027-01"], "Cleared monthly override must not resurrect from older backup")
        XCTAssertNil(merged.plan.byCategory["2027-01"]?["餐饮"], "Cleared category override must not resurrect from older backup")

        // Delete "餐饮", then rename "购物" -> "餐饮"; older backup with archived "餐饮" must not delete renamed category
        state.deleteExpenseCategory(name: "餐饮")
        let withArchivedFood = state.document
        try await Task.sleep(for: .milliseconds(20))
        state.renameExpenseCategory(oldName: "购物", newName: "餐饮")
        XCTAssertFalse(state.document.plan.archivedExpenses.contains("餐饮"))
        XCTAssertTrue(state.document.plan.archivedExpenses.contains("购物"))

        let mergedRename = LedgerStore.merge(incoming: withArchivedFood, into: state.document)
        XCTAssertTrue(mergedRename.expenseCategories.contains(where: { $0.name == "餐饮" }))
        XCTAssertFalse(mergedRename.expenseCategories.contains(where: { $0.name == "购物" }))
    }

    func testImportDiffSeparatesTombstoneBlockedFromUnchangedDuplicates() {
        var current = sample()
        let keep = row("tx-keep", amount: 50)
        current.transactions = [keep]
        current.deletedIds["tx-dead"] = Date().timeIntervalSince1970 + 10

        var incoming = sample()
        incoming.transactions = [
            keep,
            Transaction(id: "tx-dead", date: "2026-12-10", type: .expense, category: "餐饮", accountId: "a", amount: 30, createdAt: 100, updatedAt: 100)
        ]

        let diff = LedgerStore.analyzeImport(incoming: incoming, current: current, sourceName: "peer.json")
        XCTAssertEqual(diff.unchangedTransactionsCount, 1)
        XCTAssertEqual(diff.blockedByDeletionCount, 1)
        XCTAssertEqual(diff.newTransactionsCount, 0)
    }

    @MainActor func testBackupAndReloadResetsSaveBannerAndClearTrashPreservesPlanCore() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LedgerStore(baseDirectory: url)
        var initial = sample()
        initial.plan.salary = 15
        initial.plan.revisions["planCore"] = 100
        try await store.save(initial, autoDailySnapshot: false)

        let state = AppState(store: store)
        await state.loadInitialData()
        state.upsertTransaction(row("t1", amount: 10))
        state.deleteTransaction(id: "t1")
        XCTAssertFalse(state.document.plan.trash.isEmpty)

        // clearTrash must NOT touch planCore revision
        state.clearTrash()
        XCTAssertTrue(state.document.plan.trash.isEmpty)
        XCTAssertEqual(state.document.plan.revisions["planCore"], 100)

        // Simulate failed save conflict -> backupAndReload must reset saveBannerState to .idle
        var external = initial
        external.plan.salary = 10
        external.plan.revisions["planCore"] = 200
        try await store.save(external, autoDailySnapshot: false)
        state.upsertTransaction(row("dirty-row", amount: 25))
        await state.flushPendingSave()
        if case .failed = state.saveBannerState {} else { XCTFail("Expected save conflict failure banner") }

        await state.backupAndReload()
        XCTAssertEqual(state.saveBannerState, .idle)
        XCTAssertFalse(state.isDirty)
        XCTAssertEqual(state.document.plan.salary, 10)
    }

    @MainActor func testEditArchivedAccountTransactionAndDuplicateAndUnlinkRecurring() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.today = "2026-12-18"
        state.upsertAccount(Account(id: "a", name: "旧卡", initialBalance: 2450))
        state.upsertAccount(Account(id: "b", name: "新卡", initialBalance: 1000))
        state.upsertTransaction(Transaction(id: "hist", date: "2026-12-10", type: .expense, category: "餐饮", accountId: "a", amount: 50, note: "旧备注"))

        // Archive account "a": editing existing tx's note MUST succeed, but creating NEW tx on "a" MUST fail
        state.archiveAccount(id: "a", archived: true)
        var edited = try XCTUnwrap(state.document.transactions.first(where: { $0.id == "hist" }))
        edited.note = "新备注"
        state.upsertTransaction(edited)
        XCTAssertEqual(state.document.transactions.first(where: { $0.id == "hist" })?.note, "新备注")

        let countBefore = state.document.transactions.count
        state.upsertTransaction(Transaction(id: "new-on-archived", date: "2026-12-18", type: .expense, category: "餐饮", accountId: "a", amount: 20))
        XCTAssertEqual(state.document.transactions.count, countBefore)

        // duplicateTransaction MUST clear isPendingPlanned
        let planned = Transaction(id: "plan-1", date: "2026-12-25", type: .expense, category: "餐饮", accountId: "b", amount: 30, isPendingPlanned: true)
        state.upsertTransaction(planned)
        state.duplicateTransaction(planned)
        let dup = try XCTUnwrap(state.document.transactions.last)
        XCTAssertNotEqual(dup.id, "plan-1")
        XCTAssertNil(dup.isPendingPlanned)

        // unlinkRecurringRule MUST preserve user's linked transaction while reopening bill & reserve
        let rule = RecurringRule(id: "r-rent", title: "房租", dayOfMonth: 20, type: .expense, category: "住房", accountId: "b", amount: 500, createdMonth: "2026-12")
        state.upsertRecurringRule(rule)
        let userTx = Transaction(id: "user-rent", date: "2026-12-18", type: .expense, category: "住房", accountId: "b", amount: 500, note: "自己先记的")
        state.upsertTransaction(userTx)
        let dec18 = try XCTUnwrap(LedgerDate.date(from: "2026-12-18"))
        state.confirmRecurringRule(rule, forMonth: "2026-12", existingTx: state.document.transactions.first(where: { $0.id == "user-rent" }), now: dec18)
        XCTAssertEqual(state.document.recurringRules.first?.periodStatus(for: "2026-12"), .confirmed)

        state.unlinkRecurringRule(ruleId: "r-rent", forMonth: "2026-12", txId: "user-rent")
        XCTAssertEqual(state.document.recurringRules.first?.periodStatus(for: "2026-12"), .pending)
        let keptUserTx = try XCTUnwrap(state.document.transactions.first(where: { $0.id == "user-rent" }))
        XCTAssertNil(keptUserTx.fixedRule, "Unlinking must preserve user transaction while detaching rule link")
    }

    @MainActor func testSyncAllocationIgnoresPlannedTransferAndBatchReturnsFalse() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = AppState(store: LedgerStore(baseDirectory: url))
        await state.loadInitialData()
        state.upsertAccount(Account(id: "a", name: "工资卡", initialBalance: 2000))
        state.upsertAccount(Account(id: "b", name: "储蓄卡", initialBalance: 0))

        let al = Allocation(id: "al-1", date: "2026-12-15", source: "工资", fromAccountId: "a", toAccountId: "b", amount: 1000, note: "储蓄")
        state.upsertAllocation(al)
        var plannedTrf = Transaction(id: "trf-plan", date: "2026-12-20", type: .transfer, category: "资金划转", accountId: "a", toAccountId: "b", amount: 600, isPendingPlanned: true)
        plannedTrf.sourceAllocation = "al-1"
        state.upsertTransaction(plannedTrf)

        state.syncAllocationAmountWithLinkedTx("al-1")
        XCTAssertEqual(state.document.allocations.first?.amount, 1000, "Planned transfer must NOT overwrite allocation plan")
        XCTAssertEqual(state.toast?.isError, true)

        // Batch update account to same destination on transfer returns false & shows error toast
        let ok = state.batchUpdateAccount(ids: ["trf-plan"], accountId: "b")
        XCTAssertFalse(ok)
        XCTAssertEqual(state.toast?.isError, true)

        // Excluded expense cannot be toggled to pending reimburse
        let excludedExp = Transaction(id: "ex-1", date: "2026-12-15", type: .expense, category: "餐饮", accountId: "a", amount: 50, include: false)
        state.upsertTransaction(excludedExp)
        state.togglePendingReimburse(id: "ex-1")
        XCTAssertNil(state.document.transactions.first(where: { $0.id == "ex-1" })?.reimburseStatus)
    }

    @MainActor func testCategoryVisualsSeparatesExpenseAndIncomeAndPocketFutureCutoff() throws {
        let styles: [String: CategoryStyle] = [
            CategoryVisuals.styleKey(category: "其他", type: .expense): CategoryStyle(icon: "cart.fill", tint: "#ff3b30"),
            CategoryVisuals.styleKey(category: "其他", type: .income): CategoryStyle(icon: "banknote.fill", tint: "#34c759"),
            "历史分类": CategoryStyle(icon: "star.fill", tint: "#af52de")
        ]
        XCTAssertEqual(CategoryVisuals.resolve(category: "其他", type: .expense, customStyles: styles).icon, "cart.fill")
        XCTAssertEqual(CategoryVisuals.resolve(category: "其他", type: .income, customStyles: styles).icon, "banknote.fill")
        XCTAssertEqual(CategoryVisuals.resolve(category: "历史分类", type: .expense, customStyles: styles).icon, "star.fill")

        var d = sample()
        d.plan.pockets = [Pocket(id: "pk-1", name: "备用金", target: 100000, monthly: 20000, entries: [
            GoalPayment(id: "gp-1", date: "2026-12-10", cents: 30000),
            GoalPayment(id: "gp-2", date: "2026-12-20", cents: 50000)
        ])]
        let p = try PlanEngine.run(d, today: "2026-12-15")
        XCTAssertEqual(p.goals.first?.value, 30000)
        XCTAssertEqual(p.goals.first?.gap, 70000)
    }

    // MARK: - 3.1.2 Round-2 Continuous Audit Regressions (A1–A4, B3, C2)

    @MainActor func testA1EditFutureDateTypeUndoAndTrashReconcileRecurringReserve() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.today = "2026-12-20"
        st.isClockPinned = true
        st.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 2450))
        let r = RecurringRule(id: "rent", title: "房租", dayOfMonth: 20, type: .expense,
                              category: "住房", accountId: "a", amount: 1800, createdMonth: "2026-12")
        st.upsertRecurringRule(r)
        let day = try XCTUnwrap(LedgerDate.date(from: st.today))
        st.confirmRecurringRule(r, forMonth: "2026-12", now: day)
        var tx = try XCTUnwrap(st.document.transactions.first)
        XCTAssertEqual(try PlanEngine.run(st.document, today: st.today).available, 65000)

        // Move confirmed payment to a future date -> must reopen reserve, keeping available == 650.00
        tx.date = "2026-12-25"
        st.upsertTransaction(tx)
        XCTAssertEqual(st.document.recurringRules.first?.periodStatus(for: "2026-12"), .pending)
        XCTAssertEqual(try PlanEngine.run(st.document, today: st.today).available, 65000)

        // Move date back to today -> must re-confirm atomically so never double-deducted
        tx.date = "2026-12-20"
        st.upsertTransaction(tx)
        XCTAssertEqual(st.document.recurringRules.first?.periodStatus(for: "2026-12"), .confirmed)
        XCTAssertEqual(try PlanEngine.run(st.document, today: st.today).available, 65000)

        // Toggle include off then Undo -> both tx and recurring rule restore cleanly
        st.toggleTransactionInclude(id: tx.id)
        XCTAssertEqual(st.document.recurringRules.first?.periodStatus(for: "2026-12"), .pending)
        XCTAssertEqual(try PlanEngine.run(st.document, today: st.today).available, 65000)
        st.performUndo()
        XCTAssertEqual(st.document.recurringRules.first?.periodStatus(for: "2026-12"), .confirmed)
        XCTAssertEqual(try PlanEngine.run(st.document, today: st.today).available, 65000)
    }

    func testA2LoanRefundAndCrossCardFixedRefundPreserveLivingCap() throws {
        var d = LedgerDocument.empty()
        d.accounts = [
            Account(id: "a", name: "日常卡", initialBalance: 5000),
            Account(id: "b", name: "备用卡", initialBalance: 2000)
        ]
        d.plan.accounts = ["a"]
        d.plan.useCustomAccounts = true
        d.plan.firstLimit = 50000
        var loanPay = Transaction(id: "loan-p1", date: "2026-12-18", type: .expense, category: "贷款还款", accountId: "a", amount: 1200)
        loanPay.paymentKey = "loan1-0"
        d.transactions = [
            loanPay,
            Transaction(id: "food", date: "2026-12-19", type: .expense, category: "餐饮", accountId: "a", amount: 250),
            // Loan refund returns to non-participating card b
            Transaction(id: "loan-ref", date: "2026-12-20", type: .income, category: "退款", accountId: "b", amount: 200, refundForTxId: "loan-p1", offsetExpenseCategory: "贷款还款")
        ]
        let p = try PlanEngine.run(d, today: "2026-12-20")
        XCTAssertEqual(p.balance, 355000) // 5000 - 1200 - 250; refund went to card b
        XCTAssertEqual(p.spent, 25000)
        XCTAssertEqual(p.available, 25000) // cap 500 - living 250
        XCTAssertEqual(p.fixedSpent, 100000)
        XCTAssertEqual(p.variableSpent, 25000)
        XCTAssertEqual(LedgerCalculator.livingExpense(year: 2026, month: 12, in: d, asOf: "2026-12-20"), 250)
        XCTAssertEqual(LedgerCalculator.periodTotals(year: 2026, month: 12, in: d, asOf: "2026-12-20").expense, 1250)
    }

    func testA3QuickEntryPreviewMatchesOfficialPlanEngineAfterSave() throws {
        var d = LedgerDocument.empty()
        d.accounts = [
            Account(id: "a", name: "日常卡", initialBalance: 2450),
            Account(id: "b", name: "储蓄卡", initialBalance: 8000)
        ]
        d.plan.accounts = ["a"]
        d.plan.useCustomAccounts = true
        d.plan.firstLimit = 50000
        d.transactions = [
            Transaction(id: "food", date: "2026-12-20", type: .expense, category: "餐饮", accountId: "a", amount: 300)
        ]
        let before = try PlanEngine.run(d, today: "2026-12-20")
        XCTAssertEqual(before.available, 20000)

        // Draft on non-participating card B -> preview MUST still be 200.00 (no false drop to 0)
        let nonPartDraft = Transaction(id: "draft-b", date: "2026-12-20", type: .expense, category: "交通", accountId: "b", amount: 200)
        let previewB = try XCTUnwrap(PlanEngine.previewCandidate(draft: nonPartDraft, editing: nil, in: d, today: "2026-12-20"))
        var savedB = d
        savedB.transactions.append(nonPartDraft)
        XCTAssertEqual(previewB.available, try PlanEngine.run(savedB, today: "2026-12-20").available)
        XCTAssertEqual(previewB.available, 20000)

        // Draft on participating card A -> preview matches post-save exactly (50.00)
        let partDraft = Transaction(id: "draft-a", date: "2026-12-20", type: .expense, category: "交通", accountId: "a", amount: 150)
        let previewA = try XCTUnwrap(PlanEngine.previewCandidate(draft: partDraft, editing: nil, in: d, today: "2026-12-20"))
        var savedA = d
        savedA.transactions.append(partDraft)
        XCTAssertEqual(previewA.available, try PlanEngine.run(savedA, today: "2026-12-20").available)
        XCTAssertEqual(previewA.available, 5000)

        // Editing existing food tx from 300 -> 100 replaces original row instead of double-counting
        var editedFood = d.transactions[0]
        editedFood.amount = 100
        let previewEdit = try XCTUnwrap(PlanEngine.previewCandidate(draft: editedFood, editing: d.transactions[0], in: d, today: "2026-12-20"))
        XCTAssertEqual(previewEdit.available, 40000)
    }

    func testA4PlanSettingsPreservesArchivedReselectModeOnUnrelatedSave() throws {
        var d = LedgerDocument.empty()
        d.accounts = [
            Account(id: "a", name: "日常卡", initialBalance: 2450, archived: true),
            Account(id: "b", name: "储蓄卡", initialBalance: 8000, archived: false)
        ]
        d.plan.accounts = ["a"]
        d.plan.useCustomAccounts = true
        let before = try PlanEngine.run(d, today: "2026-12-20")
        XCTAssertEqual(before.needsAccountReselect, true)
        XCTAssertEqual(before.balance, 0)

        // Saving an unrelated setting (livingBudget) without disabling custom mode must NOT sweep card b in
        d.plan.livingBudget = 200000
        d.plan.updateParticipatingAccounts(useCustom: true, selectedActiveIds: [], touchedSelection: false)
        let afterUnrelated = try PlanEngine.run(d, today: "2026-12-20")
        XCTAssertEqual(afterUnrelated.needsAccountReselect, true)
        XCTAssertEqual(afterUnrelated.balance, 0)

        // Explicitly switching off custom mode enables automatic active debit accounts
        d.plan.updateParticipatingAccounts(useCustom: false, selectedActiveIds: [], touchedSelection: true)
        let afterAuto = try PlanEngine.run(d, today: "2026-12-20")
        XCTAssertEqual(afterAuto.needsAccountReselect, false)
        XCTAssertEqual(afterAuto.balance, 800000)
    }

    func testB3ExcelReimportPreservesGenuineSameDaySameAmountDuplicates() throws {
        var d = LedgerDocument.empty()
        d.accounts = [Account(id: "a", name: "日常卡", initialBalance: 1000)]
        d.transactions = [
            Transaction(id: "coffee-1", date: "2026-12-15", type: .expense, category: "餐饮", accountId: "a", amount: 30, note: "咖啡"),
            Transaction(id: "coffee-2", date: "2026-12-15", type: .expense, category: "餐饮", accountId: "a", amount: 30, note: "咖啡")
        ]
        let x = try XlsxCodec.build(document: d)
        let parsed = try XlsxCodec.parse(data: x)
        XCTAssertEqual(parsed.transactions.count, 2)
        let merged = LedgerStore.merge(incoming: parsed, into: d)
        XCTAssertEqual(merged.transactions.count, 2)
        XCTAssertEqual(LedgerCalculator.netWorth(in: merged, asOf: "2026-12-20"), 940)
    }

    @MainActor func testC2SystemDayChangeAdvancesTodayWhilePreservingHistoricalMonth() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.isClockPinned = false
        st.today = "2026-12-31"
        st.selectedYear = 2026
        st.selectedMonth = 10 // User intentionally looking at historical October

        let jan1 = try XCTUnwrap(LedgerDate.date(from: "2027-01-01"))
        st.handleSystemDayChange(now: jan1)
        XCTAssertEqual(st.today, "2027-01-01")
        XCTAssertEqual(st.selectedYear, 2026, "Must preserve intentionally selected historical month")
        XCTAssertEqual(st.selectedMonth, 10)

        // When user IS on current month (2027-01) and day crosses to 2027-02-01, advance selected month too
        st.selectedYear = 2027
        st.selectedMonth = 1
        let feb1 = try XCTUnwrap(LedgerDate.date(from: "2027-02-01"))
        st.handleSystemDayChange(now: feb1)
        XCTAssertEqual(st.today, "2027-02-01")
        XCTAssertEqual(st.selectedYear, 2027)
        XCTAssertEqual(st.selectedMonth, 2)

        // When QA clock is pinned, system day change must NOT override pinned clock
        st.isClockPinned = true
        let mar1 = try XCTUnwrap(LedgerDate.date(from: "2027-03-01"))
        st.handleSystemDayChange(now: mar1)
        XCTAssertEqual(st.today, "2027-02-01")
    }

    // MARK: - 3.1.2 Round-3 Verification Regressions (A1-1..A1-6, A2-1, A4-1, B2-1, B3-1..B3-3, C2-1)

    @MainActor func testA1_1FutureMovedRecurringBillDoesNotDoubleDeductOnArrival() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.today = "2026-12-15"
        st.isClockPinned = false
        st.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 2450))
        let r = RecurringRule(id: "rent", title: "住房", dayOfMonth: 20, type: .expense,
                              category: "住房", accountId: "a", amount: 1800, createdMonth: "2026-12")
        st.upsertRecurringRule(r)
        let dec15 = try XCTUnwrap(LedgerDate.date(from: "2026-12-15"))
        st.confirmRecurringRule(r, forMonth: "2026-12", now: dec15)
        var tx = try XCTUnwrap(st.document.transactions.first)
        tx.date = "2026-12-20"
        st.upsertTransaction(tx)
        XCTAssertEqual(st.document.recurringRules.first?.periodStatus(for: "2026-12"), .pending)
        XCTAssertEqual(try PlanEngine.run(st.document, today: "2026-12-15").available, 65000)

        // Advance day to 2026-12-20: tx becomes active -> must NOT double-deduct (-3600)
        let dec20 = try XCTUnwrap(LedgerDate.date(from: "2026-12-20"))
        st.handleSystemDayChange(now: dec20)
        XCTAssertEqual(st.document.recurringRules.first?.periodStatus(for: "2026-12"), .confirmed)
        let plan = try PlanEngine.run(st.document, today: "2026-12-20")
        XCTAssertEqual(plan.balance, 65000)
        XCTAssertEqual(plan.reserve, 0)
        XCTAssertEqual(plan.available, 65000)
    }

    @MainActor func testA1_2AndA1_3DeleteAndTrashRestoreNeverClobberSkippedOrOtherConfirmedBill() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.today = "2026-12-20"
        st.isClockPinned = true
        st.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 2450))
        let r = RecurringRule(id: "rent", title: "住房", dayOfMonth: 20, type: .expense,
                              category: "住房", accountId: "a", amount: 1800, createdMonth: "2026-12")
        st.upsertRecurringRule(r)
        let dec20 = try XCTUnwrap(LedgerDate.date(from: "2026-12-20"))
        st.confirmRecurringRule(r, forMonth: "2026-12", now: dec20)
        let tx1Id = try XCTUnwrap(st.document.transactions.first?.id)

        // Exclude tx1 -> period reopens to .pending -> skip period
        st.toggleTransactionInclude(id: tx1Id)
        XCTAssertEqual(st.document.recurringRules.first?.periodStatus(for: "2026-12"), .pending)
        st.skipRecurringRule(st.document.recurringRules[0], forMonth: "2026-12", now: dec20)
        XCTAssertEqual(st.document.recurringRules.first?.periodStatus(for: "2026-12"), .skipped)

        // Delete excluded tx1 -> MUST NOT clobber .skipped
        st.deleteTransaction(id: tx1Id)
        XCTAssertEqual(st.document.recurringRules.first?.periodStatus(for: "2026-12"), .skipped)

        // Restore excluded tx1 from Trash -> MUST NOT clobber .skipped
        let trashItem = try XCTUnwrap(st.document.plan.trash.first)
        st.restoreItem(trashItem)
        XCTAssertEqual(st.document.recurringRules.first?.periodStatus(for: "2026-12"), .skipped)
    }

    @MainActor func testA1_4AndA1_5LegacyPriorHandledPreservedAndBatchConflictBlocked() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.today = "2026-12-10"
        st.isClockPinned = true
        st.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 5000))
        // Legacy rule: periodStates == nil, lastHandledMonth == "2026-11"
        let legacyRule = RecurringRule(id: "legacy-r", title: "月租", dayOfMonth: 20, type: .expense,
                                       category: "住房", accountId: "a", amount: 1800, lastHandledMonth: "2026-11")
        st.upsertRecurringRule(legacyRule)
        let dec10 = try XCTUnwrap(LedgerDate.date(from: "2026-12-10"))
        st.confirmRecurringRule(legacyRule, forMonth: "2026-12", now: dec10)
        // Prior 2026-11 MUST remain handled (not resurrected as overdue!)
        let updatedRule = try XCTUnwrap(st.document.recurringRules.first)
        XCTAssertTrue(updatedRule.isHandled(in: "2026-11"))
        XCTAssertTrue(updatedRule.isHandled(in: "2026-12"))
        XCTAssertEqual(try PlanEngine.run(st.document, today: "2026-12-10").reserve, 0)

        // A1-5: Intra-batch re-include of two excluded txs for same rule period must be blocked
        var t1 = Transaction(id: "dup-1", date: "2026-12-10", type: .expense, category: "住房", accountId: "a", amount: 1800, include: false)
        var t2 = Transaction(id: "dup-2", date: "2026-12-10", type: .expense, category: "住房", accountId: "a", amount: 1800, include: false)
        t1.fixedRule = "legacy-r"; t2.fixedRule = "legacy-r"
        st.document.transactions.append(contentsOf: [t1, t2])
        st.reopenRecurringRule(ruleId: "legacy-r", forMonth: "2026-12")
        let ok = st.batchUpdateInclude(ids: ["dup-1", "dup-2"], include: true)
        XCTAssertFalse(ok, "Batch re-including two settlements for the same recurring period must be rejected")
    }

    func testA2_1UnlinkedRefundAndA4_1LegacyCustomAccountsStrictConsistency() throws {
        var d = LedgerDocument.empty()
        d.accounts = [
            Account(id: "a", name: "日常卡", initialBalance: 5000, archived: true),
            Account(id: "b", name: "储蓄卡", initialBalance: 8000, archived: false)
        ]
        // A4-2: Explicit custom accounts with archived card preserves accounts & needsAccountReselect when saving unrelated settings
        d.plan.accounts = ["a"]
        d.plan.useCustomAccounts = true
        d.plan.updateParticipatingAccounts(useCustom: true, selectedActiveIds: [], touchedSelection: false)
        XCTAssertEqual(d.plan.accounts, ["a"], "Untouched account section must preserve archived account ID for later unarchive")
        let planA4 = try PlanEngine.run(d, today: "2026-12-20")
        XCTAssertEqual(planA4.needsAccountReselect, true)
        XCTAssertEqual(planA4.balance, 0)

        // A2-1: Manual unlinked refund (refundForTxId == nil) agrees across Planner.js and LedgerCalculator.livingExpense
        d.accounts[0].archived = false
        d.plan.firstLimit = 50000
        var fixed = Transaction(id: "fix-1", date: "2026-12-18", type: .expense, category: "住房", accountId: "a", amount: 1000)
        fixed.fixedRule = "r"
        d.transactions = [
            fixed,
            Transaction(id: "food-1", date: "2026-12-19", type: .expense, category: "餐饮", accountId: "a", amount: 300),
            Transaction(id: "manual-ref", date: "2026-12-20", type: .income, category: "退款", accountId: "a", amount: 100, offsetExpenseCategory: "住房")
        ]
        let planA2 = try PlanEngine.run(d, today: "2026-12-20")
        let livingCalc = LedgerCalculator.livingExpense(year: 2026, month: 12, in: d, asOf: "2026-12-20")
        XCTAssertEqual(MoneyMath.toCents(livingCalc), planA2.variableSpent, "Planner.js variableSpent and LedgerCalculator.livingExpense must agree")
    }

    func testB2_1StrictAccountAndMetaDecodingAndB3SequentialRemapAndAllocations() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LedgerStore(baseDirectory: dir)

        // B2-1: String initialBalance must throw rather than silently zeroing out!
        let badAccountJSON = """
        {"meta":{"schema":1},"accounts":[{"id":"a","name":"卡","initialBalance":"10000"}],"transactions":[]}
        """
        do {
            _ = try await store.decodeDocument(from: Data(badAccountJSON.utf8))
            XCTFail("Corrupt Account.initialBalance must not silently decode as 0")
        } catch {}

        // B2-1: Non-Int meta.schema must throw rather than silently downgrading to 1
        let badMetaJSON = """
        {"meta":{"schema":"2"},"accounts":[],"transactions":[]}
        """
        do {
            _ = try await store.decodeDocument(from: Data(badMetaJSON.utf8))
            XCTFail("Corrupt meta.schema must throw")
        } catch {}

        // B3-1 & B3-3: Sequential legacy ID remap follows refundForTxId, and XLSX preserves sourceAllocation & same-name accounts
        var current = LedgerDocument.empty()
        current.accounts = [Account(id: "a", name: "卡A", initialBalance: 1000)]
        current.transactions = [
            Transaction(id: "tx1", date: "2026-12-01", type: .expense, category: "餐饮", accountId: "a", amount: 100)
        ]
        var incoming = LedgerDocument.empty()
        incoming.accounts = [Account(id: "a", name: "卡A", initialBalance: 1000)]
        incoming.transactions = [
            Transaction(id: "tx1", date: "2026-12-10", type: .expense, category: "购物", accountId: "a", amount: 500),
            Transaction(id: "tx2", date: "2026-12-11", type: .income, category: "退款", accountId: "a", amount: 200, refundForTxId: "tx1", offsetExpenseCategory: "购物")
        ]
        let merged = LedgerStore.merge(incoming: incoming, into: current)
        let importedShop = try XCTUnwrap(merged.transactions.first(where: { $0.category == "购物" }))
        let importedRefund = try XCTUnwrap(merged.transactions.first(where: { $0.category == "退款" }))
        XCTAssertNotEqual(importedShop.id, "tx1")
        XCTAssertEqual(importedRefund.refundForTxId, importedShop.id, "Remapped sequential ID must also remap refundForTxId")

        // B3-3: Allocation ID & same-name accounts survive XLSX round-trip
        var roundDoc = LedgerDocument.empty()
        roundDoc.accounts = [
            Account(id: "ac-1", name: "储蓄卡", bank: "招行", tail: "1111"),
            Account(id: "ac-2", name: "储蓄卡", bank: "工行", tail: "2222")
        ]
        let al = Allocation(id: "al-uuid-99", date: "2026-12-15", source: "工资", fromAccountId: "ac-1", toAccountId: "ac-2", amount: 2000)
        roundDoc.allocations = [al]
        var trf = Transaction(id: "tx-trf-99", date: "2026-12-15", type: .transfer, category: "资金划转", accountId: "ac-1", toAccountId: "ac-2", amount: 2000)
        trf.sourceAllocation = al.id
        roundDoc.transactions = [trf]
        let parsedXlsx = try XlsxCodec.parse(data: try XlsxCodec.build(document: roundDoc))
        XCTAssertEqual(parsedXlsx.accounts.count, 2)
        XCTAssertEqual(parsedXlsx.allocations.first?.id, "al-uuid-99")
        XCTAssertEqual(parsedXlsx.transactions.first?.sourceAllocation, "al-uuid-99")
        XCTAssertNotEqual(parsedXlsx.transactions.first?.accountId, parsedXlsx.transactions.first?.toAccountId)
    }

    @MainActor func testC2_1MidnightRolloverUpdatesOrClearsDrilldownThroughDate() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.isClockPinned = false
        st.today = "2026-12-30"
        st.selectedYear = 2026
        st.selectedMonth = 12
        st.jumpToLedger(category: "餐饮", type: .expense)
        st.ledgerFilter.throughDate = "2026-12-30"

        // Same-month midnight rollover -> advances throughDate to new today
        st.handleSystemDayChange(now: try XCTUnwrap(LedgerDate.date(from: "2026-12-31")))
        XCTAssertEqual(st.ledgerFilter.throughDate, "2026-12-31")

        // Month/year rollover -> clears stale throughDate so new month isn't emptied
        st.handleSystemDayChange(now: try XCTUnwrap(LedgerDate.date(from: "2027-01-01")))
        XCTAssertEqual(st.selectedYear, 2027)
        XCTAssertEqual(st.selectedMonth, 1)
        XCTAssertNil(st.ledgerFilter.throughDate)
    }

    @MainActor func testR3_1LoadInitialDataAutoSyncCommitsCleanlyWithoutFalseConflict() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LedgerStore(baseDirectory: dir)

        // Seed disk with a future-moved recurring tx whose due date has now arrived while rule period state is still pending.
        var seed = LedgerDocument.empty()
        seed.accounts = [Account(id: "a", name: "日常卡", initialBalance: 5000)]
        seed.recurringRules = [
            RecurringRule(
                id: "r1", title: "房租", dayOfMonth: 20, type: .expense,
                category: "住房", accountId: "a", amount: 1800,
                createdMonth: "2026-12",
                periodStates: ["2026-12": RecurringPeriodRecord(status: .pending, txId: nil, updatedAt: 100)]
            )
        ]
        var tx = Transaction(
            id: "recurring-r1-2026-12", date: "2026-12-20", type: .expense,
            category: "住房", accountId: "a", amount: 1800, include: true
        )
        tx.fixedRule = "r1"
        seed.transactions = [tx]
        _ = try await store.save(seed)

        let st = AppState(store: store)
        st.isClockPinned = true
        st.today = "2026-12-20"
        await st.loadInitialData()

        XCTAssertEqual(st.document.recurringRules.first?.periodStatus(for: "2026-12"), .confirmed)
        XCTAssertTrue(st.isDirty, "Auto-synced pending state should schedule persistence")

        await st.flushPendingSave()
        XCTAssertFalse(st.isDirty, "Commit must succeed without false external-modification conflict")
        XCTAssertEqual(st.saveBannerState, .saved)

        let reloaded = try await store.load()
        XCTAssertEqual(reloaded.recurringRules.first?.periodStatus(for: "2026-12"), .confirmed)
        XCTAssertEqual(reloaded.recurringRules.first?.periodStates?["2026-12"]?.txId, "recurring-r1-2026-12")
    }

    @MainActor func testR3_2SuffixedEarlyRecurringReconfirmAndLegacyPauseResume() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.isClockPinned = true
        st.today = "2026-12-28"

        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "a", name: "日常卡", initialBalance: 6000)]
        st.document = doc

        let r = RecurringRule(
            id: "r1", title: "房租", dayOfMonth: 25, type: .expense,
            category: "住房", accountId: "a", amount: 1800, createdMonth: "2026-12"
        )
        st.upsertRecurringRule(r)
        let dec28 = try XCTUnwrap(LedgerDate.date(from: "2026-12-28"))

        // Early-confirm 2027-01 on 2026-12-28, exclude tx1, then re-confirm 2027-01 (produces suffixed ID).
        st.confirmRecurringRule(r, forMonth: "2027-01", now: dec28)
        let tx1 = try XCTUnwrap(st.document.transactions.first(where: { $0.id == "recurring-r1-2027-01" }))
        st.toggleTransactionInclude(id: tx1.id)
        XCTAssertEqual(st.document.recurringRules.first?.periodStatus(for: "2027-01"), .pending)

        st.confirmRecurringRule(r, forMonth: "2027-01", now: dec28)
        let tx2 = try XCTUnwrap(st.document.transactions.first(where: { $0.id != tx1.id && $0.fixedRule == "r1" }))
        XCTAssertTrue(tx2.id.hasPrefix("recurring-r1-2027-01-"))
        XCTAssertEqual(tx2.fixedPeriodMonth, "2027-01", "Suffixed early-confirmed ID must still map to 2027-01")

        // 2026-12 must still be overdue & reserved, and confirming 2026-12 must NOT collide with tx2.
        let beforeDec = try PlanEngine.run(st.document, today: "2026-12-28")
        XCTAssertEqual(beforeDec.reserve, 180000)
        XCTAssertTrue(beforeDec.scheduled.contains(where: { $0.effectiveMonth == "2026-12" && $0.isOverdue }))

        st.confirmRecurringRule(r, forMonth: "2026-12", now: dec28)
        XCTAssertEqual(st.document.recurringRules.first?.periodStatus(for: "2026-12"), .confirmed)
        let afterDec = try PlanEngine.run(st.document, today: "2026-12-28")
        XCTAssertEqual(afterDec.reserve, 0)

        // Legacy rule (periodStates == nil, lastHandledMonth == "2026-11") paused & resumed in same month retains 2026-11.
        let legacy = RecurringRule(
            id: "legacy", title: "旧规则", dayOfMonth: 15, type: .expense,
            category: "住房", accountId: "a", amount: 500, enabled: true,
            lastHandledMonth: "2026-11", createdMonth: nil, periodStates: nil
        )
        st.upsertRecurringRule(legacy)
        var paused = legacy
        paused.enabled = false
        st.upsertRecurringRule(paused)
        var resumed = try XCTUnwrap(st.document.recurringRules.first(where: { $0.id == "legacy" }))
        resumed.enabled = true
        st.upsertRecurringRule(resumed)

        let finalLegacy = try XCTUnwrap(st.document.recurringRules.first(where: { $0.id == "legacy" }))
        XCTAssertEqual(finalLegacy.lastHandledMonth, "2026-11")
        XCTAssertEqual(finalLegacy.periodStatus(for: "2026-11"), .confirmed)
    }

    // MARK: - Phase 1 (A + C7 + C8) Acceptance Tests

    @MainActor func testP1_1LoanLinkExistingExpenseAndUnlinkPreservesBalanceAndOriginalCategory() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LedgerStore(baseDirectory: dir)
        let st = AppState(store: store)
        await st.loadInitialData()
        st.isClockPinned = true
        st.today = "2026-12-20"

        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "a", name: "日常卡", initialBalance: 2450)]
        doc.plan.salary = 15
        doc.plan.bonus = 28
        let loan = Loan(id: "car", name: "车贷月供", principal: 2160000, installment: 180000, apr: 0, term: 12, start: "2026-12-20", day: 20, account: "a")
        doc.plan.loans = [loan]
        var manual = Transaction(
            id: "tx-manual-car",
            date: "2026-12-19",
            type: .expense,
            category: "交通",
            accountId: "a",
            amount: 1800,
            note: "手记车贷扣款"
        )
        manual.receipt = "receipt-blob-abc"
        doc.transactions = [manual]
        st.document = doc

        // Before linking: balance 650, reserve 1800, available -1150, livingExpense 1800
        let before = try PlanEngine.run(st.document, today: "2026-12-20")
        XCTAssertEqual(before.balance, 65000)
        XCTAssertEqual(before.reserve, 180000)
        XCTAssertEqual(before.available, -115000)
        XCTAssertEqual(before.loans.first?.done, 0)
        XCTAssertEqual(LedgerCalculator.livingExpense(year: 2026, month: 12, in: st.document, asOf: "2026-12-20"), 1800)
        let inst0 = try XCTUnwrap(before.loans.first?.items.first)
        XCTAssertEqual(LedgerCalculator.probableDuplicateLoanExpenses(for: loan, installment: inst0, in: st.document, today: "2026-12-20").map(\.id), ["tx-manual-car"])
        XCTAssertEqual(LedgerCalculator.dateDifferenceLabel(actualDate: "2026-12-19", plannedDate: "2026-12-20"), "比计划日早 1 天")

        // Link existing expense: no second tx, balance still 650, reserve 0, available 650, original fields preserved
        XCTAssertTrue(st.linkLoanInstallment(loanId: "car", installmentId: "car-0", existingTx: manual))
        XCTAssertEqual(st.document.transactions.count, 1)
        let linkedTx = try XCTUnwrap(st.document.transactions.first)
        XCTAssertEqual(linkedTx.id, "tx-manual-car")
        XCTAssertEqual(linkedTx.date, "2026-12-19")
        XCTAssertEqual(linkedTx.note, "手记车贷扣款")
        XCTAssertEqual(linkedTx.receipt, "receipt-blob-abc")
        XCTAssertEqual(linkedTx.category, "贷款还款")
        XCTAssertEqual(linkedTx.originalCategoryBeforeLoanLink, "交通")
        XCTAssertEqual(linkedTx.paymentKey, "car-0")

        let afterLink = try PlanEngine.run(st.document, today: "2026-12-20")
        XCTAssertEqual(afterLink.balance, 65000)
        XCTAssertEqual(afterLink.reserve, 0)
        XCTAssertEqual(afterLink.available, 65000)
        XCTAssertEqual(afterLink.loans.first?.done, 1)
        XCTAssertEqual(LedgerCalculator.livingExpense(year: 2026, month: 12, in: st.document, asOf: "2026-12-20"), 0)

        // Second confirm / link attempt on same period must be blocked (double-tap safety)
        XCTAssertFalse(st.confirmLoanInstallment(loanId: "car", installmentId: "car-0"))
        XCTAssertEqual(st.document.transactions.count, 1)

        // Persist & reload from disk
        await st.flushPendingSave()
        let reloaded = try await store.load()
        XCTAssertEqual(reloaded.transactions.first?.paymentKey, "car-0")
        XCTAssertEqual(reloaded.transactions.first?.originalCategoryBeforeLoanLink, "交通")

        // Unlink: balance stays 650, tx & receipt preserved, original category & livingExpense & reserve restored!
        XCTAssertTrue(st.unlinkLoanInstallment(loanId: "car", installmentId: "car-0", txId: "tx-manual-car"))
        let unlinked = try XCTUnwrap(st.document.transactions.first)
        XCTAssertNil(unlinked.paymentKey)
        XCTAssertNil(unlinked.originalCategoryBeforeLoanLink)
        XCTAssertEqual(unlinked.category, "交通")
        XCTAssertEqual(unlinked.receipt, "receipt-blob-abc")
        let afterUnlink = try PlanEngine.run(st.document, today: "2026-12-20")
        XCTAssertEqual(afterUnlink.balance, 65000)
        XCTAssertEqual(afterUnlink.reserve, 180000)
        XCTAssertEqual(afterUnlink.available, -115000)
        XCTAssertEqual(afterUnlink.loans.first?.done, 0)
        XCTAssertEqual(LedgerCalculator.livingExpense(year: 2026, month: 12, in: st.document, asOf: "2026-12-20"), 1800)
    }

    @MainActor func testP1_2LoanLinkEligibilityTrashExcludeAndMergeConflictGuards() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.isClockPinned = true
        st.today = "2026-12-20"

        var doc = LedgerDocument.empty()
        doc.accounts = [
            Account(id: "a", name: "日常卡", initialBalance: 5000),
            Account(id: "b", name: "备用卡", initialBalance: 5000)
        ]
        let loan = Loan(id: "l1", name: "车贷", principal: 360000, installment: 180000, apr: 0, term: 2, start: "2026-12-20", day: 20, account: "a")
        doc.plan.loans = [loan]

        let wrongAcct = Transaction(id: "t-acct", date: "2026-12-20", type: .expense, category: "其他", accountId: "b", amount: 1800)
        let wrongAmt = Transaction(id: "t-amt", date: "2026-12-20", type: .expense, category: "其他", accountId: "a", amount: 1799.99)
        let planned = Transaction(id: "t-plan", date: "2026-12-25", type: .expense, category: "其他", accountId: "a", amount: 1800, isPendingPlanned: true)
        let memo = Transaction(id: "t-memo", date: "2026-12-20", type: .expense, category: "其他", accountId: "a", amount: 1800, include: false)
        var balOnly = Transaction(id: "t-bal", date: "2026-12-20", type: .expense, category: "其他", accountId: "a", amount: 1800)
        balOnly.balanceOnly = true
        let ping = Transaction(id: "t-ping", date: "2026-12-20", type: .expense, category: "平账", accountId: "a", amount: 1800)
        let transfer = Transaction(id: "t-trf", date: "2026-12-20", type: .transfer, category: "转账", accountId: "a", toAccountId: "b", amount: 1800)
        var boundRec = Transaction(id: "t-rec", date: "2026-12-20", type: .expense, category: "房租", accountId: "a", amount: 1800)
        boundRec.fixedRule = "r1"
        let reimb = Transaction(id: "t-reimb", date: "2026-12-20", type: .expense, category: "差旅", accountId: "a", amount: 1800, reimburseStatus: .pending)
        let withRefund = Transaction(id: "t-ref-src", date: "2026-12-18", type: .expense, category: "购物", accountId: "a", amount: 1800)
        let refundTx = Transaction(id: "t-ref", date: "2026-12-19", type: .income, category: "退款", accountId: "a", amount: 100, refundForTxId: "t-ref-src", offsetExpenseCategory: "购物")
        doc.transactions = [wrongAcct, wrongAmt, planned, memo, balOnly, ping, transfer, boundRec, reimb, withRefund, refundTx]
        st.document = doc

        XCTAssertEqual(LedgerCalculator.loanLinkRejection(for: wrongAcct, loan: loan, installmentCents: 180000, in: doc, today: "2026-12-20"), .wrongAccount)
        XCTAssertEqual(LedgerCalculator.loanLinkRejection(for: wrongAmt, loan: loan, installmentCents: 180000, in: doc, today: "2026-12-20"), .amountMismatch)
        XCTAssertEqual(LedgerCalculator.loanLinkRejection(for: planned, loan: loan, installmentCents: 180000, in: doc, today: "2026-12-20"), .futureOrPlanned)
        XCTAssertEqual(LedgerCalculator.loanLinkRejection(for: memo, loan: loan, installmentCents: 180000, in: doc, today: "2026-12-20"), .excludedOrBalanceOnlyOrPing)
        XCTAssertEqual(LedgerCalculator.loanLinkRejection(for: balOnly, loan: loan, installmentCents: 180000, in: doc, today: "2026-12-20"), .excludedOrBalanceOnlyOrPing)
        XCTAssertEqual(LedgerCalculator.loanLinkRejection(for: ping, loan: loan, installmentCents: 180000, in: doc, today: "2026-12-20"), .excludedOrBalanceOnlyOrPing)
        XCTAssertEqual(LedgerCalculator.loanLinkRejection(for: transfer, loan: loan, installmentCents: 180000, in: doc, today: "2026-12-20"), .notExpense)
        XCTAssertEqual(LedgerCalculator.loanLinkRejection(for: boundRec, loan: loan, installmentCents: 180000, in: doc, today: "2026-12-20"), .alreadyLinkedToRecurring)
        if case .hasReimburseOrRefund = LedgerCalculator.loanLinkRejection(for: reimb, loan: loan, installmentCents: 180000, in: doc, today: "2026-12-20") {} else { XCTFail("Expected reimburse rejection") }
        if case .hasReimburseOrRefund = LedgerCalculator.loanLinkRejection(for: withRefund, loan: loan, installmentCents: 180000, in: doc, today: "2026-12-20") {} else { XCTFail("Expected refund rejection") }

        // Confirm once, delete to Trash, confirm again -> Trash restore must be blocked by loanPaymentConflict
        XCTAssertTrue(st.confirmLoanInstallment(loanId: "l1", installmentId: "l1-0"))
        let firstPay = try XCTUnwrap(st.document.transactions.first(where: { $0.paymentKey == "l1-0" }))
        st.deleteTransaction(id: firstPay.id)
        let trashed = try XCTUnwrap(st.document.plan.trash.first(where: { $0.id == firstPay.id }))
        XCTAssertTrue(st.confirmLoanInstallment(loanId: "l1", installmentId: "l1-0"))
        let revBeforeRestore = st.revision
        st.restoreItem(trashed)
        XCTAssertEqual(st.revision, revBeforeRestore, "Restoring trashed payment for an already-settled period must be blocked")

        // Cross-device merge conflict: two distinct expenses claiming same paymentKey -> newer kept, older detached without losing tx
        var localDoc = LedgerDocument.empty()
        localDoc.accounts = [Account(id: "a", name: "日常卡", initialBalance: 5000)]
        localDoc.plan.loans = [loan]
        var pOld = Transaction(id: "tx-a", date: "2026-12-20", type: .expense, category: "贷款还款", accountId: "a", amount: 1800, updatedAt: 100)
        pOld.paymentKey = "l1-0"
        pOld.originalCategoryBeforeLoanLink = "交通"
        localDoc.transactions = [pOld]

        var remoteDoc = localDoc
        var pNew = Transaction(id: "tx-b", date: "2026-12-20", type: .expense, category: "贷款还款", accountId: "a", amount: 1800, updatedAt: 200)
        pNew.paymentKey = "l1-0"
        remoteDoc.transactions = [pNew]

        let diff = LedgerStore.analyzeImport(incoming: remoteDoc, current: localDoc, sourceName: "sync.json", asOf: "2026-12-20")
        XCTAssertTrue(diff.planChanges.contains(where: { $0.contains("同一贷款期次重复关联") }))
        let merged = LedgerStore.merge(incoming: remoteDoc, into: localDoc)
        XCTAssertEqual(merged.transactions.count, 2, "Both transactions must be kept")
        XCTAssertEqual(merged.transactions.filter { $0.paymentKey == "l1-0" }.count, 1)
        XCTAssertEqual(merged.transactions.first(where: { $0.id == "tx-b" })?.paymentKey, "l1-0")
        let detachedOld = try XCTUnwrap(merged.transactions.first(where: { $0.id == "tx-a" }))
        XCTAssertNil(detachedOld.paymentKey)
        XCTAssertEqual(detachedOld.category, "交通")
    }

    func testP1_3BidirectionalOverlapDetectorAndNonParticipatingOrSameDayReserve() throws {
        var doc = LedgerDocument.empty()
        doc.accounts = [
            Account(id: "a", name: "日常卡", initialBalance: 5000),
            Account(id: "b", name: "非参与卡", initialBalance: 5000)
        ]
        doc.plan.useCustomAccounts = true
        doc.plan.accounts = ["a"]
        doc.plan.salary = 15
        doc.plan.bonus = 28

        // Month-end clamping (day 31 loan vs day 29 rule in Feb 2026 -> both land on 2026-02-28)
        let febLoan = Loan(id: "l-feb", name: "月末分期", principal: 300000, installment: 100000, apr: 0, term: 3, start: "2026-01-31", day: 31, account: "a")
        doc.plan.loans = [febLoan]
        let febRule = RecurringRule(id: "r-feb", title: "房租", dayOfMonth: 29, type: .expense, category: "住房", accountId: "a", amount: 1000, enabled: true, createdMonth: "2026-02")
        let hits = ScheduleOverlapDetector.overlapsForRecurring(febRule, in: doc, asOf: "2026-01-10")
        XCTAssertEqual(hits.first?.overlapDate, "2026-02-28")

        // Paused rule produces 0 overlaps; re-enabling catches overlap
        var pausedRule = febRule
        pausedRule.enabled = false
        XCTAssertTrue(ScheduleOverlapDetector.overlapsForRecurring(pausedRule, in: doc, asOf: "2026-01-10").isEmpty)

        // Final installment odd cent amount matched by rule
        let oddLoan = Loan(id: "l-odd", name: "尾期差异贷", principal: 250050, installment: 100000, apr: 0, term: 3, start: "2026-01-15", day: 15, account: "a")
        doc.plan.loans = [oddLoan]
        let oddRule = RecurringRule(id: "r-odd", title: "尾期扣款", dayOfMonth: 15, type: .expense, category: "其他", accountId: "a", amount: 500.50, enabled: true, createdMonth: "2026-01")
        XCTAssertEqual(ScheduleOverlapDetector.overlapsForRecurring(oddRule, in: doc, asOf: "2026-01-10").first?.overlapDate, "2026-03-15")

        // Non-overlapping date ranges & settled loans produce 0 overlaps
        let laterRule = RecurringRule(id: "r-late", title: "后续支出", dayOfMonth: 15, type: .expense, category: "其他", accountId: "a", amount: 1000, enabled: true, createdMonth: "2026-06")
        XCTAssertTrue(ScheduleOverlapDetector.overlapsForRecurring(laterRule, in: doc, asOf: "2026-01-10").isEmpty)

        // Non-participating card loan appears in scheduled with deductsReserve == false
        let nonPartLoan = Loan(id: "l-np", name: "非参与卡贷款", principal: 180000, installment: 180000, apr: 0, term: 1, start: "2026-12-20", day: 20, account: "b")
        doc.plan.loans = [nonPartLoan]
        let planNP = try PlanEngine.run(doc, today: "2026-12-15")
        XCTAssertEqual(planNP.reserve, 0)
        XCTAssertEqual(planNP.scheduled.first(where: { $0.id == "l-np-0" })?.affectsReserve, false)

        // Same-day payday loan respects reserveSameDayPaydayBills toggle
        let sameDayLoan = Loan(id: "l-sd", name: "发薪同日贷", principal: 180000, installment: 180000, apr: 0, term: 1, start: "2026-12-28", day: 28, account: "a")
        doc.plan.loans = [sameDayLoan]
        doc.plan.reserveSameDayPaydayBills = false
        let pOff = try PlanEngine.run(doc, today: "2026-12-16")
        XCTAssertEqual(pOff.reserve, 0)
        XCTAssertEqual(pOff.sameDayReserve, 180000)
        doc.plan.reserveSameDayPaydayBills = true
        let pOn = try PlanEngine.run(doc, today: "2026-12-16")
        XCTAssertEqual(pOn.reserve, 180000)
    }

    @MainActor func testP1_4ReminderCenterInjectableClockAndClientCoversAllStates() async throws {
        actor MockNotifyClient: NotificationCenterClient {
            var auth: NotificationAuthState = .authorized
            var failOnAdd: Bool = false
            var pending: [ScheduledNotificationPayload] = []

            func setAuth(_ v: NotificationAuthState) { auth = v }
            func setFail(_ v: Bool) { failOnAdd = v }
            func allPending() -> [ScheduledNotificationPayload] { pending }

            func authorizationState() async -> NotificationAuthState { auth }
            func pendingIdentifiers(prefix: String) async -> [String] {
                pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
            }
            func removePending(identifiers: [String]) async {
                let set = Set(identifiers)
                pending.removeAll { set.contains($0.identifier) }
            }
            func add(_ payload: ScheduledNotificationPayload) async throws {
                if failOnAdd { throw LedgerStoreError.invalidDocument("模拟排程失败") }
                pending.append(payload)
            }
        }

        let client = MockNotifyClient()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        func makeDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
        }

        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "a", name: "日常卡", initialBalance: 5000)]
        doc.plan.remind = true
        doc.plan.loans = [Loan(id: "l1", name: "车贷", principal: 180000, installment: 180000, apr: 0, term: 1, start: "2026-12-20", day: 20, account: "a")]
        let plan15 = try PlanEngine.run(doc, today: "2026-12-15")

        // 1. Loan only (no recurring rules): due Dec 20 -> schedules 17, 19, 20 at 09:00
        let s1 = await ReminderCenter.refresh(doc, result: plan15, bookId: "", now: makeDate(2026, 12, 15, 8), calendar: cal, client: client, privacyMasked: false)
        guard case .scheduled(let c1, let trunc1, _, let entries1) = s1 else { XCTFail("Expected scheduled"); return }
        XCTAssertEqual(c1, 3)
        XCTAssertEqual(trunc1, 0)
        XCTAssertEqual(entries1.map { cal.component(.day, from: $0.fireDate) }, [17, 19, 20])
        let pending1 = await client.allPending()
        XCTAssertTrue(pending1.allSatisfy { $0.hour == 9 && $0.minute == 0 && $0.body.contains("车贷") })

        // 2. Past time skipped: on Dec 18 10:00, Dec 17 09:00 must NOT be scheduled
        let s2 = await ReminderCenter.refresh(doc, result: plan15, bookId: "", now: makeDate(2026, 12, 18, 10), calendar: cal, client: client, privacyMasked: false)
        guard case .scheduled(let c2, _, _, let entries2) = s2 else { XCTFail("Expected scheduled"); return }
        XCTAssertEqual(c2, 2)
        XCTAssertEqual(entries2.map { cal.component(.day, from: $0.fireDate) }, [19, 20])

        // 3. Privacy mode masks notification body
        _ = await ReminderCenter.refresh(doc, result: plan15, bookId: "", now: makeDate(2026, 12, 18, 10), calendar: cal, client: client, privacyMasked: true)
        let maskedBodies = await client.allPending().map(\.body)
        XCTAssertTrue(maskedBodies.allSatisfy { $0 == "有一项安排需要确认，打开记账查看。" })

        // 4. Confirming loan removes remaining notifications for that period
        var paidDoc = doc
        var payTx = Transaction(id: "payment-l1-0", date: "2026-12-20", type: .expense, category: "贷款还款", accountId: "a", amount: 1800)
        payTx.paymentKey = "l1-0"
        paidDoc.transactions = [payTx]
        let planPaid = try PlanEngine.run(paidDoc, today: "2026-12-20")
        let sPaid = await ReminderCenter.refresh(paidDoc, result: planPaid, bookId: "", now: makeDate(2026, 12, 18, 10), calendar: cal, client: client, privacyMasked: false)
        XCTAssertEqual(sPaid, .idleNoUpcoming)
        let pendingAfterPaid = await client.allPending()
        XCTAssertTrue(pendingAfterPaid.isEmpty)

        // 5. Disabled in app clears pending and returns .disabledInApp
        var disabledDoc = doc
        disabledDoc.plan.remind = false
        disabledDoc.plan.warnBudget = false
        let sOff = await ReminderCenter.refresh(disabledDoc, result: plan15, bookId: "", now: makeDate(2026, 12, 15, 8), calendar: cal, client: client, privacyMasked: false)
        XCTAssertEqual(sOff, .disabledInApp)

        // 6. Unauthorized returns .systemUnauthorized
        await client.setAuth(.denied)
        let sDenied = await ReminderCenter.refresh(doc, result: plan15, bookId: "", now: makeDate(2026, 12, 15, 8), calendar: cal, client: client, privacyMasked: false)
        XCTAssertEqual(sDenied, .systemUnauthorized)
        await client.setAuth(.authorized)

        // 7. Scheduling failure is surfaced as .failed (never silent success)
        await client.setFail(true)
        let sFail = await ReminderCenter.refresh(doc, result: plan15, bookId: "", now: makeDate(2026, 12, 15, 8), calendar: cal, client: client, privacyMasked: false)
        if case .failed = sFail {} else { XCTFail("Expected .failed on add error, got \(sFail)") }
        await client.setFail(false)

        // 8. Over 60 candidate notifications caps at 60 and reports truncatedCount
        var heavyDoc = doc
        heavyDoc.plan.loans = (1...25).map { idx in
            Loan(id: "L\(idx)", name: "分期\(idx)", principal: 10000, installment: 10000, apr: 0, term: 1, start: "2026-12-25", day: 25, account: "a")
        }
        let heavyPlan = try PlanEngine.run(heavyDoc, today: "2026-12-15")
        let sCap = await ReminderCenter.refresh(heavyDoc, result: heavyPlan, bookId: "", now: makeDate(2026, 12, 15, 8), calendar: cal, client: client, privacyMasked: false)
        guard case .scheduled(let cappedCount, let truncated, _, _) = sCap else { XCTFail("Expected capped scheduled"); return }
        XCTAssertEqual(cappedCount, 60)
        XCTAssertEqual(truncated, 15)

        // 9. ClearAll wipes pending notifications cleanly (used on book switch)
        await ReminderCenter.clearAll(client: client)
        let afterClear = await client.allPending()
        XCTAssertTrue(afterClear.isEmpty)
    }

    // MARK: - Phase 2 (B5) Safe Multi-Book Management Tests

    @MainActor func testP2_1MultiBookRenameDuplicateRestartSoftDeleteRestoreAndPermanentDelete() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("books-p2-\(UUID().uuidString)")
        let suiteName = "ledger.test.p2.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: root)
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let st = AppState(booksRootDirectory: root, userDefaults: defaults)
        await st.loadInitialData()
        st.isClockPinned = true
        st.today = "2026-12-20"

        // 1. Seed Main book with distinct account, tx, receipt, and snapshot
        st.upsertAccount(Account(id: "m-acc", name: "主账卡", initialBalance: 10000))
        var mainTx = Transaction(id: "m-tx-1", date: "2026-12-10", type: .expense, category: "餐饮", accountId: "m-acc", amount: 120, note: "主账本午餐")
        mainTx.receipt = "main-receipt-data"
        st.upsertTransaction(mainTx)
        await st.flushPendingSave()
        let mainDoc = st.document
        _ = try await LedgerStore(baseDirectory: root).createBackup(reason: "主账快照", document: mainDoc)

        // 2. Create Sub-book A ("旅行") with its own data, receipt, and backup
        let createdA = await st.createAndSwitchBook(name: "旅行")
        let idA = try XCTUnwrap(createdA)
        st.upsertAccount(Account(id: "a-acc", name: "旅行卡", initialBalance: 8000))
        var txA = Transaction(id: "a-tx-1", date: "2026-12-12", type: .expense, category: "交通", accountId: "a-acc", amount: 500, note: "机票")
        txA.receipt = "trip-receipt-xyz"
        st.upsertTransaction(txA)
        await st.flushPendingSave()
        let docA = st.document
        let dirA = root.appendingPathComponent("books/\(idA)")
        _ = try await LedgerStore(baseDirectory: dirA).createBackup(reason: "旅行快照", document: docA)

        // 3. Create Sub-book B ("家庭") with its own data and backup
        let createdB = await st.createAndSwitchBook(name: "家庭")
        let idB = try XCTUnwrap(createdB)
        st.upsertAccount(Account(id: "b-acc", name: "家庭卡", initialBalance: 20000))
        st.upsertTransaction(Transaction(id: "b-tx-1", date: "2026-12-14", type: .expense, category: "日常", accountId: "b-acc", amount: 300, note: "超市"))
        await st.flushPendingSave()
        let docB = st.document
        let dirB = root.appendingPathComponent("books/\(idB)")
        _ = try await LedgerStore(baseDirectory: dirB).createBackup(reason: "家庭快照", document: docB)

        // 4. Rename Main book and Sub-book A; duplicate name must be rejected
        XCTAssertTrue(st.renameBook(id: "", to: "日常主账"))
        XCTAssertTrue(st.renameBook(id: idA, to: "日本旅行"))
        XCTAssertFalse(st.renameBook(id: idB, to: "日本旅行"), "Duplicate sub-book name must be rejected")
        XCTAssertFalse(st.renameBook(id: idB, to: "日常主账"), "Duplicate of main book name must be rejected")
        let dupCreate = await st.createAndSwitchBook(name: "日本旅行")
        XCTAssertNil(dupCreate, "Creating duplicate-named book must be rejected")

        // Switch to Sub-book A; verify directory & data unchanged after rename
        let switchedToA = await st.switchBook(idA)
        XCTAssertTrue(switchedToA)
        XCTAssertEqual(st.currentName, "日本旅行")
        XCTAssertEqual(st.document.transactions.first?.id, "a-tx-1")
        XCTAssertEqual(st.document.transactions.first?.receipt, "trip-receipt-xyz")

        // 5. Soft-delete NON-CURRENT Sub-book B -> current selection MUST stay Sub-book A
        let softDelB = await st.softDeleteBook(id: idB)
        XCTAssertTrue(softDelB)
        XCTAssertEqual(st.bookID, idA)
        XCTAssertEqual(st.currentName, "日本旅行")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dirB.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("deleted_books/\(idB)/ledger.json").path))
        let recB = try XCTUnwrap(st.deletedBooks.first(where: { $0.id == idB }))
        XCTAssertEqual(recB.transactionCount, 1)
        XCTAssertGreaterThanOrEqual(recB.backupCount, 1)

        // 6. Add an unsaved edit on CURRENT Sub-book A, then soft-delete Sub-book A -> flushes edit, switches cleanly to Main book
        st.upsertTransaction(Transaction(id: "a-tx-2", date: "2026-12-15", type: .expense, category: "餐饮", accountId: "a-acc", amount: 88, note: "拉面"))
        XCTAssertTrue(st.isDirty)
        let softDelA = await st.softDeleteBook(id: idA)
        XCTAssertTrue(softDelA)
        XCTAssertEqual(st.bookID, "")
        XCTAssertEqual(st.currentName, "日常主账")
        XCTAssertEqual(st.document.transactions.map(\.id), ["m-tx-1"])
        XCTAssertEqual(st.document.transactions.first?.receipt, "main-receipt-data")
        XCTAssertEqual(st.deletedBooks.count, 2)

        // 7. Simulate restart -> Main book active, both soft-deleted books still in Recently Deleted
        let restarted = AppState(booksRootDirectory: root, userDefaults: defaults)
        await restarted.loadInitialData()
        XCTAssertEqual(restarted.bookID, "")
        XCTAssertEqual(restarted.currentName, "日常主账")
        XCTAssertEqual(restarted.deletedBooks.count, 2)
        XCTAssertEqual(restarted.document.transactions.map(\.id), ["m-tx-1"])

        // 8. Export independent JSON backup of deleted Sub-book A before restore/permanent delete
        let exportedData = try restarted.exportDeletedBookJSONData(id: idA)
        let exportedDoc = try JSONDecoder().decode(LedgerDocument.self, from: exportedData)
        XCTAssertEqual(Set(exportedDoc.transactions.map(\.id)), Set(["a-tx-1", "a-tx-2"]))
        XCTAssertEqual(exportedDoc.transactions.first(where: { $0.id == "a-tx-1" })?.receipt, "trip-receipt-xyz")

        // 9. Restore Sub-book A -> directory returns, all data + receipt + backups intact
        XCTAssertTrue(restarted.restoreDeletedBook(id: idA))
        let switchedRestoredA = await restarted.switchBook(idA)
        XCTAssertTrue(switchedRestoredA)
        XCTAssertEqual(Set(restarted.document.transactions.map(\.id)), Set(["a-tx-1", "a-tx-2"]))
        XCTAssertEqual(restarted.document.transactions.first(where: { $0.id == "a-tx-1" })?.receipt, "trip-receipt-xyz")
        XCTAssertGreaterThanOrEqual(restarted.bookSummary(for: idA).backupCount, 1)

        // 10. Permanently delete Sub-book B from Recently Deleted -> disk dir removed; Main & Sub-book A untouched
        XCTAssertTrue(restarted.permanentlyDeleteBook(id: idB))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("deleted_books/\(idB)").path))
        XCTAssertTrue(restarted.deletedBooks.isEmpty)
        let switchedBackMain = await restarted.switchBook("")
        XCTAssertTrue(switchedBackMain)
        XCTAssertEqual(restarted.document.transactions.map(\.id), ["m-tx-1"])
        XCTAssertEqual(LedgerCalculator.netWorth(in: restarted.document, asOf: "2026-12-20"), 9880)
        XCTAssertGreaterThanOrEqual(restarted.bookSummary(for: "").backupCount, 1)
    }

    @MainActor func testP2_2SoftDeleteSafetyGuardsOnInvalidPathsSaveFailureAndMainLoadFailure() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("books-p2-guard-\(UUID().uuidString)")
        let suiteName = "ledger.test.p2guard.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: root)
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let st = AppState(booksRootDirectory: root, userDefaults: defaults)
        await st.loadInitialData()
        st.isClockPinned = true
        st.today = "2026-12-20"

        let createdSub = await st.createAndSwitchBook(name: "副账本")
        let subId = try XCTUnwrap(createdSub)
        st.upsertAccount(Account(id: "s1", name: "副卡", initialBalance: 1000))
        await st.flushPendingSave()
        let doc = st.document

        // 1. Forbidden targets: main book (""), traversal paths, unregistered UUID, active permanent delete
        let delMain = await st.softDeleteBook(id: "")
        let delParent = await st.softDeleteBook(id: "../")
        let delBad = await st.softDeleteBook(id: "not-a-uuid")
        let delUnknown = await st.softDeleteBook(id: UUID().uuidString)
        XCTAssertFalse(delMain, "Main book must NEVER be soft-deleted")
        XCTAssertFalse(delParent, "Parent directory traversal must be blocked")
        XCTAssertFalse(delBad, "Invalid ID must be blocked")
        XCTAssertFalse(delUnknown, "Unregistered UUID must be blocked")
        XCTAssertFalse(st.permanentlyDeleteBook(id: subId), "Active book cannot be permanently deleted without moving to Recently Deleted first")
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("books/\(subId)/ledger.json").path))

        // 2. Save failure must abort deleting the active sub-book and preserve it
        let subStore = LedgerStore(baseDirectory: root.appendingPathComponent("books/\(subId)"))
        var externalDoc = doc
        externalDoc.accounts[0].name = "外部并发修改"
        _ = try await subStore.save(externalDoc, autoDailySnapshot: false)
        st.upsertAccount(Account(id: "s1", name: "本地冲突修改", initialBalance: 1000))
        XCTAssertTrue(st.isDirty)
        let deletedOnSaveFail = await st.softDeleteBook(id: subId)
        XCTAssertFalse(deletedOnSaveFail, "Soft-delete must abort when pending save fails")
        XCTAssertEqual(st.bookID, subId)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("books/\(subId)/ledger.json").path))

        // 3. Reload clean state, then corrupt Main book's ledger.json -> soft-delete must abort because switch back to Main fails!
        await st.backupAndReload()
        XCTAssertFalse(st.isDirty)
        try Data("{corrupted json!!!".utf8).write(to: root.appendingPathComponent("ledger.json"), options: .atomic)
        let deletedOnMainFail = await st.softDeleteBook(id: subId)
        XCTAssertFalse(deletedOnMainFail, "Soft-delete must abort if loading Main book fails")
        XCTAssertEqual(st.bookID, subId)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("books/\(subId)/ledger.json").path))
        XCTAssertTrue(st.deletedBooks.isEmpty)
    }

    // MARK: - Phase 3 (B6) History-Locked Loan Editing & Full Early Payoff Tests

    @MainActor func testP3_1LoanEditLocksHistory12To6PercentPreservesAccountAndGuardsBlockers() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("p3-edit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.isClockPinned = true
        st.today = "2026-12-25"

        st.upsertAccount(Account(id: "a", name: "旧扣款卡", initialBalance: 15000))
        st.upsertAccount(Account(id: "b", name: "新扣款卡", initialBalance: 10000))
        let loan = Loan(
            id: "loan10k", name: "消费分期", principal: 1_000_000, installment: 180_000,
            apr: 1200, term: 6, start: "2026-12-20", day: 20, account: "a"
        )
        st.upsertLoan(loan)
        await st.flushPendingSave()

        // Confirm Period 0 (2026-12-20): 1,800 = 100 interest + 1,700 principal, remaining = 8,300
        XCTAssertTrue(st.confirmLoanInstallment(loanId: "loan10k", installmentId: "loan10k-0"))
        await st.flushPendingSave()
        let beforePlan = try PlanEngine.run(st.document, today: "2026-12-25")
        let beforeDebt = try XCTUnwrap(beforePlan.loans.first)
        XCTAssertEqual(beforeDebt.done, 1)
        XCTAssertEqual(beforeDebt.items[0].interest, 10_000)
        XCTAssertEqual(beforeDebt.items[0].principal, 170_000)
        XCTAssertEqual(beforeDebt.remaining, 830_000)

        // Adjusting remaining principal without reason must be rejected
        let missingReason = await st.updateLoanPlan(
            loanId: "loan10k", newName: "消费分期", newAccount: "a",
            newApr: 600, newInstallment: 180_000, newTerm: 6, newDay: 20,
            effectiveIndex: 1, adjustedRemainingPrincipal: 820_000, principalAdjustReason: "   "
        )
        XCTAssertFalse(missingReason, "Principal adjustment without reason must be rejected")

        // Edit name + future account "b" + APR 12% -> 6% effective from Period 1 (index 1)
        let editedOK = await st.updateLoanPlan(
            loanId: "loan10k", newName: "降息后分期", newAccount: "b",
            newApr: 600, newInstallment: 180_000, newTerm: 6, newDay: 20,
            effectiveIndex: 1
        )
        XCTAssertTrue(editedOK)
        let savedLoan = try XCTUnwrap(st.document.plan.loans.first(where: { $0.id == "loan10k" }))
        XCTAssertEqual(savedLoan.id, "loan10k", "Loan ID must be preserved")
        XCTAssertEqual(savedLoan.name, "降息后分期")
        XCTAssertEqual(savedLoan.account, "b")
        // Historical Period 0 transaction MUST still be on account "a"
        let p0Tx = try XCTUnwrap(st.document.transactions.first(where: { $0.paymentKey == "loan10k-0" }))
        XCTAssertEqual(p0Tx.accountId, "a", "Changing future card must NOT alter historical payment account")

        let afterPlan = try PlanEngine.run(st.document, today: "2026-12-25")
        let afterDebt = try XCTUnwrap(afterPlan.loans.first)
        XCTAssertEqual(afterDebt.items[0].interest, 10_000, "Period 0 interest must remain locked at 100.00")
        XCTAssertEqual(afterDebt.items[0].principal, 170_000, "Period 0 principal must remain locked at 1700.00")
        XCTAssertEqual(afterDebt.items[0].isLocked, true)
        XCTAssertEqual(afterDebt.remaining, 830_000)
        XCTAssertEqual(afterDebt.paidInterest, 10_000)
        XCTAssertEqual(afterDebt.items[1].interest, 4_150, "Period 1 interest at 6% on 8,300 remaining must be 41.50")
        XCTAssertEqual(afterDebt.items[1].principal, 175_850)

        // Blocker checks:
        // 1) Overdue unpaid installment blocks financial edit (advance today past Period 1 due date 2027-01-20)
        st.today = "2027-01-25"
        XCTAssertFalse(st.loanEditBlockers(for: "loan10k", effectiveIndex: 1).isEmpty)
        let blockedOverdue = await st.updateLoanPlan(
            loanId: "loan10k", newName: "降息后分期", newAccount: "b",
            newApr: 500, newInstallment: 180_000, newTerm: 6, newDay: 20,
            effectiveIndex: 1
        )
        XCTAssertFalse(blockedOverdue, "Financial edit must be blocked while overdue period is unreconciled")
        // Name-only edit still works safely!
        let nameOnlyOK = await st.updateLoanPlan(
            loanId: "loan10k", newName: "仅改名称", newAccount: "b",
            newApr: 600, newInstallment: 180_000, newTerm: 6, newDay: 20,
            effectiveIndex: 1
        )
        XCTAssertTrue(nameOnlyOK)

        // 2) Refund dispute on paid installment blocks financial edit
        st.today = "2026-12-25"
        st.upsertTransaction(Transaction(
            id: "refund-loan0", date: "2026-12-22", type: .income, category: "退款",
            accountId: "a", amount: 50, refundForTxId: p0Tx.id, offsetExpenseCategory: "贷款还款"
        ))
        await st.flushPendingSave()
        XCTAssertTrue(st.loanEditBlockers(for: "loan10k", effectiveIndex: 1).contains(where: { $0.contains("退款争议") }))
    }

    @MainActor func testP3_2FullEarlyPayoffDirectAndLinkedPathsUndoDeleteAndFutureRejection() async throws {
        // --- Path A: Direct new payoff transaction ---
        let dirA = FileManager.default.temporaryDirectory.appendingPathComponent("p3-payoff-a-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dirA) }
        let storeA = LedgerStore(baseDirectory: dirA)
        let stA = AppState(store: storeA)
        await stA.loadInitialData()
        stA.isClockPinned = true
        stA.today = "2026-12-25"

        stA.upsertAccount(Account(id: "a", name: "工资卡", initialBalance: 15000))
        let loan = Loan(
            id: "loan10k", name: "车贷", principal: 1_000_000, installment: 180_000,
            apr: 1200, term: 6, start: "2026-12-20", day: 20, account: "a"
        )
        stA.upsertLoan(loan)
        stA.changeNotificationPrefs { $0.remind = true }
        await stA.flushPendingSave()
        XCTAssertTrue(stA.confirmLoanInstallment(loanId: "loan10k", installmentId: "loan10k-0"))
        await stA.flushPendingSave()
        XCTAssertEqual(LedgerCalculator.accountBalance(for: "a", in: stA.document, asOf: "2026-12-25"), 13200)

        // Future payoff date must be rejected
        let futureRejected = await stA.settleLoanEarly(
            loanId: "loan10k", date: "2026-12-28", accountId: "a",
            principalCents: 830_000, interestCents: 3_000, feeCents: 1_000, totalCents: 834_000
        )
        XCTAssertFalse(futureRejected, "Future date cannot mark loan as settled")

        // Valid full payoff: 8,340 = 8,300 principal + 30 interest + 10 fee
        let settledA = await stA.settleLoanEarly(
            loanId: "loan10k", date: "2026-12-25", accountId: "a",
            principalCents: 830_000, interestCents: 3_000, feeCents: 1_000, totalCents: 834_000
        )
        XCTAssertTrue(settledA)
        let planA = try PlanEngine.run(stA.document, today: "2026-12-25")
        XCTAssertEqual(planA.balance, 486_000, "Expected 4,860.00 balance")
        XCTAssertEqual(planA.reserve, 0)
        XCTAssertTrue(planA.scheduled.isEmpty)
        let debtA = try XCTUnwrap(planA.loans.first)
        XCTAssertEqual(debtA.remaining, 0)
        XCTAssertTrue(debtA.isSettled)
        XCTAssertEqual(debtA.paidInterest, 13_000, "Total paid interest = 100 + 30 = 130.00")
        XCTAssertEqual(debtA.interest, 13_000, "Future uncharged interest must NOT be counted as paid")
        XCTAssertEqual(debtA.effectivePayoffFee, 1_000, "Fee 10.00 must be tracked separately")

        // Duplicate payoff submission must be rejected
        let dupPayoff = await stA.settleLoanEarly(
            loanId: "loan10k", date: "2026-12-25", accountId: "a",
            principalCents: 830_000, interestCents: 3_000, feeCents: 1_000, totalCents: 834_000
        )
        XCTAssertFalse(dupPayoff)
        XCTAssertEqual(stA.document.transactions.count, 2)

        // Restart check
        let restartedA = AppState(store: storeA)
        restartedA.isClockPinned = true
        restartedA.today = "2026-12-25"
        await restartedA.loadInitialData()
        let planRestarted = try PlanEngine.run(restartedA.document, today: "2026-12-25")
        XCTAssertEqual(planRestarted.loans.first?.remaining, 0)
        XCTAssertEqual(planRestarted.loans.first?.paidInterest, 13_000)

        // Undo payoff (deleting payoff tx): restores balance 13,200 and remaining principal 8,300
        let undoneDelete = await restartedA.undoLoanPayoff(loanId: "loan10k", deleteTransaction: true)
        XCTAssertTrue(undoneDelete)
        let afterUndoA = try PlanEngine.run(restartedA.document, today: "2026-12-25")
        XCTAssertEqual(afterUndoA.balance, 1_320_000)
        XCTAssertEqual(afterUndoA.loans.first?.remaining, 830_000)
        XCTAssertEqual(afterUndoA.loans.first?.isSettled, false)
        XCTAssertFalse(afterUndoA.scheduled.isEmpty)

        // --- Path B: Link pre-existing ordinary expense (preserves original tx & balance) ---
        let dirB = FileManager.default.temporaryDirectory.appendingPathComponent("p3-payoff-b-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dirB) }
        let stB = AppState(store: LedgerStore(baseDirectory: dirB))
        await stB.loadInitialData()
        stB.isClockPinned = true
        stB.today = "2026-12-25"
        stB.upsertAccount(Account(id: "a", name: "工资卡", initialBalance: 15000))
        stB.upsertLoan(loan)
        await stB.flushPendingSave()
        XCTAssertTrue(stB.confirmLoanInstallment(loanId: "loan10k", installmentId: "loan10k-0"))
        var manualPayoff = Transaction(
            id: "tx-manual-payoff", date: "2026-12-25", type: .expense,
            category: "其他", accountId: "a", amount: 8340, note: "手机银行一次性结清"
        )
        manualPayoff.receipt = "payoff-receipt-img"
        stB.upsertTransaction(manualPayoff)
        await stB.flushPendingSave()
        let liveManual = try XCTUnwrap(stB.document.transactions.first(where: { $0.id == "tx-manual-payoff" }))

        let settledB = await stB.settleLoanEarly(
            loanId: "loan10k", date: "2026-12-25", accountId: "a",
            principalCents: 830_000, interestCents: 3_000, feeCents: 1_000, totalCents: 834_000,
            existingTx: liveManual
        )
        XCTAssertTrue(settledB)
        XCTAssertEqual(stB.document.transactions.count, 2, "Must NOT create a duplicate transaction")
        let boundTx = try XCTUnwrap(stB.document.transactions.first(where: { $0.id == "tx-manual-payoff" }))
        XCTAssertEqual(boundTx.receipt, "payoff-receipt-img")
        XCTAssertEqual(boundTx.paymentKey, "loan10k-payoff")
        XCTAssertEqual(boundTx.originalCategoryBeforeLoanLink, "其他")
        let planB = try PlanEngine.run(stB.document, today: "2026-12-25")
        XCTAssertEqual(planB.balance, 486_000)
        XCTAssertEqual(planB.loans.first?.remaining, 0)
        XCTAssertEqual(planB.loans.first?.paidInterest, 13_000)
        XCTAssertEqual(planB.loans.first?.effectivePayoffFee, 1_000)

        // Undo keeping original tx: balance stays 4,860, category restored to "其他", loan returns to active
        let undoneKeep = await stB.undoLoanPayoff(loanId: "loan10k", deleteTransaction: false)
        XCTAssertTrue(undoneKeep)
        let keptTx = try XCTUnwrap(stB.document.transactions.first(where: { $0.id == "tx-manual-payoff" }))
        XCTAssertNil(keptTx.paymentKey)
        XCTAssertEqual(keptTx.category, "其他")
        XCTAssertEqual(keptTx.receipt, "payoff-receipt-img")
        let planAfterKeep = try PlanEngine.run(stB.document, today: "2026-12-25")
        XCTAssertEqual(planAfterKeep.balance, 486_000)
        XCTAssertEqual(planAfterKeep.loans.first?.remaining, 830_000)

        // Re-settle then delete payoff tx directly -> loan payoff must clear automatically
        let liveManual2 = try XCTUnwrap(stB.document.transactions.first(where: { $0.id == "tx-manual-payoff" }))
        let reSettled = await stB.settleLoanEarly(
            loanId: "loan10k", date: "2026-12-25", accountId: "a",
            principalCents: 830_000, interestCents: 3_000, feeCents: 1_000, totalCents: 834_000,
            existingTx: liveManual2
        )
        XCTAssertTrue(reSettled)
        stB.deleteTransaction(id: "tx-manual-payoff")
        XCTAssertNil(stB.document.plan.loans.first?.payoff, "Deleting payoff tx must clear loan payoff state")
    }

    @MainActor func testP3_3LegacyMigrationAtomicWriteRollbackEncryptedBackupXlsxAndMerge() async throws {
        // 1. Legacy 3.1.2 JSON without lockedHistory/revisions/payoff decodes seamlessly
        let legacyJSON = """
        {
          "meta": {"schema": 1, "app": "记账", "currency": "CNY", "platforms": ["ios"]},
          "settings": {"hidePing": false},
          "accounts": [{"id": "a", "name": "日常卡", "bank": "", "tail": "", "tint": "#007aff", "initialBalance": 15000}],
          "incomeCategories": ["工资"],
          "expenseCategories": [{"name": "贷款还款", "budget": 0}],
          "goals": [],
          "transactions": [],
          "allocations": [],
          "plan": {
            "salary": 15, "bonus": 28,
            "loans": [{"id": "leg1", "name": "旧版分期", "principal": 1000000, "installment": 180000, "apr": 1200, "term": 6, "start": "2026-12-20", "day": 20, "account": "a"}]
          }
        }
        """.data(using: .utf8)!
        let decodedLegacy = try JSONDecoder().decode(LedgerDocument.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.plan.loans.count, 1)
        XCTAssertNil(decodedLegacy.plan.loans[0].lockedHistory)
        XCTAssertNil(decodedLegacy.plan.loans[0].payoff)
        let legacyPlan = try PlanEngine.run(decodedLegacy, today: "2026-12-15")
        XCTAssertEqual(legacyPlan.loans.first?.items.first?.interest, 10_000)

        // 2. Atomic write failure rollback leaves ZERO partial update on payoff
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("p3-rollback-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LedgerStore(baseDirectory: dir)
        let st = AppState(store: store)
        await st.loadInitialData()
        st.isClockPinned = true
        st.today = "2026-12-25"
        st.document = decodedLegacy
        st.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 15000))
        await st.flushPendingSave()
        // Induce disk conflict outside AppState so store.commit throws
        var external = try await store.load()
        external.accounts[0].name = "外部并发改名"
        _ = try await store.save(external, autoDailySnapshot: false)

        let failedPayoff = await st.settleLoanEarly(
            loanId: "leg1", date: "2026-12-25", accountId: "a",
            principalCents: 1_000_000, interestCents: 5_000, feeCents: 0, totalCents: 1_005_000
        )
        XCTAssertFalse(failedPayoff, "Payoff must fail cleanly on disk write conflict")
        XCTAssertNil(st.document.plan.loans.first?.payoff, "Loan payoff must be rolled back completely")
        XCTAssertTrue(st.document.transactions.isEmpty, "No stray payoff transaction may remain after rollback")

        // 3. Reload clean disk state, then test encrypted .ledger3 & XLSX round-trip + cross-device merge with account remapping
        await st.loadInitialData()
        XCTAssertEqual(st.document.accounts.first?.name, "外部并发改名")
        let okPayoff = await st.settleLoanEarly(
            loanId: "leg1", date: "2026-12-25", accountId: "a",
            principalCents: 1_000_000, interestCents: 5_000, feeCents: 2_000, totalCents: 1_007_000
        )
        XCTAssertTrue(okPayoff)
        let key = SecureArchive.newKey()
        let rawJSON = try await st.exportJSONData()
        let sealed = try SecureArchive.seal(rawJSON, using: key)
        let opened = try SecureArchive.open(sealed, using: key)
        let fromEncrypted = try JSONDecoder().decode(LedgerDocument.self, from: opened)
        XCTAssertEqual(fromEncrypted.plan.loans.first?.payoff?.feeCents, 2_000)

        let xlsx = try XlsxCodec.build(document: st.document)
        let parsedXlsx = try XlsxCodec.parse(data: xlsx)
        XCTAssertEqual(parsedXlsx.transactions.first?.paymentKey, "leg1-payoff")

        // Cross-device merge propagates payoff and remaps account ID
        var remote = fromEncrypted
        remote.accounts[0].id = "remote-a"
        remote.accounts[0].name = "外部并发改名"
        remote.plan.loans[0].account = "remote-a"
        remote.plan.loans[0].payoff?.account = "remote-a"
        remote.transactions[0].accountId = "remote-a"
        remote.plan.revisions["loan:leg1"] = Date().timeIntervalSince1970 + 100
        var local = decodedLegacy
        local.accounts[0].name = "外部并发改名"
        let merged = LedgerStore.merge(incoming: remote, into: local)
        XCTAssertEqual(merged.plan.loans.first?.payoff?.account, "a")
        XCTAssertEqual(merged.plan.loans.first?.payoff?.totalCents, 1_007_000)
    }

    // MARK: - Final Audit P0/P1/P2 Hardening Regression Tests

    @MainActor func testP4_1PayoffExcludeGuardsTrashStripAndTombstoneMergeSafety() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("p4-payoff-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.isClockPinned = true
        st.today = "2026-12-25"
        st.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 15000))
        let loan = Loan(id: "L41", name: "结清保护测试", principal: 1_000_000, installment: 180_000, apr: 1200, term: 6, start: "2026-12-20", day: 20, account: "a")
        st.upsertLoan(loan)
        XCTAssertTrue(st.confirmLoanInstallment(loanId: "L41", installmentId: "L41-0"))
        let settledOk = await st.settleLoanEarly(
            loanId: "L41", date: "2026-12-25", accountId: "a",
            principalCents: 830_000, interestCents: 3_000, feeCents: 1_000, totalCents: 834_000
        )
        XCTAssertTrue(settledOk)
        let payoffTx = try XCTUnwrap(st.document.transactions.first(where: { $0.paymentKey == "L41-payoff" }))

        // P0-2: Excluding payoff tx or changing its date/ping category must be blocked (never bricks or desyncs loan)
        st.toggleTransactionInclude(id: payoffTx.id)
        XCTAssertTrue(st.document.transactions.first(where: { $0.id == payoffTx.id })?.include == true)
        XCTAssertFalse(st.batchUpdateInclude(ids: [payoffTx.id], include: false))
        var futureEdit = payoffTx
        futureEdit.date = "2026-12-29"
        st.upsertTransaction(futureEdit)
        XCTAssertEqual(st.document.transactions.first(where: { $0.id == payoffTx.id })?.date, "2026-12-25")
        var earlierEdit = payoffTx
        earlierEdit.date = "2026-12-22"
        st.upsertTransaction(earlierEdit)
        XCTAssertEqual(st.document.transactions.first(where: { $0.id == payoffTx.id })?.date, "2026-12-25")
        var pingEdit = payoffTx
        pingEdit.category = "平账"
        st.upsertTransaction(pingEdit)
        XCTAssertEqual(st.document.transactions.first(where: { $0.id == payoffTx.id })?.category, "贷款还款")

        // P1-1: Deleting payoff tx clears loan.payoff AND strips paymentKey in Trash so Trash restore never creates orphan deadlock
        st.deleteTransaction(id: payoffTx.id)
        XCTAssertNil(st.document.plan.loans.first?.payoff)
        let trashed = try XCTUnwrap(st.document.plan.trash.first(where: { $0.id == payoffTx.id }))
        XCTAssertNil(trashed.row.paymentKey)
        st.restoreItem(trashed)
        let restored = try XCTUnwrap(st.document.transactions.first(where: { $0.id == payoffTx.id }))
        XCTAssertNil(restored.paymentKey)
        // Restored expense can now be cleanly linked to re-settle the loan with zero double deduction!
        let linkedSettleOk = await st.settleLoanEarly(
            loanId: "L41", date: "2026-12-25", accountId: "a",
            principalCents: 830_000, interestCents: 3_000, feeCents: 1_000, totalCents: 834_000,
            existingTx: restored
        )
        XCTAssertTrue(linkedSettleOk)
        XCTAssertEqual(MoneyMath.toCents(LedgerCalculator.accountBalance(for: "a", in: st.document, asOf: st.today)), 486_000)

        // P0-2 cross-device tombstone: if incoming tombstones the payoff tx, merged loan.payoff is cleared cleanly
        var remote = st.document
        let poId = try XCTUnwrap(remote.plan.loans.first?.payoff?.txId)
        remote.transactions.removeAll { $0.id == poId }
        remote.deletedIds[poId] = Date().timeIntervalSince1970 + 100
        let merged = LedgerStore.merge(incoming: remote, into: st.document)
        XCTAssertNil(merged.plan.loans.first?.payoff)
    }

    @MainActor func testP4_2MultiEditCalibrationLoweringEffectiveIndexAndDuplicateLockedHistorySafety() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("p4-cal-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.isClockPinned = true
        st.today = "2026-12-01"
        st.upsertAccount(Account(id: "a", name: "日常卡", initialBalance: 15000))
        let loan = Loan(id: "L42", name: "二次编辑测试", principal: 1_000_000, installment: 180_000, apr: 1200, term: 6, start: "2026-11-20", day: 20, account: "a")
        st.upsertLoan(loan)
        XCTAssertTrue(st.confirmLoanInstallment(loanId: "L42", installmentId: "L42-0"))

        // Edit 1 at effectiveIndex=1 (before Period 1 2026-12-20 is due): calibrate remaining principal 8300 -> 8000, APR 12% -> 6%
        let edit1Ok = await st.updateLoanPlan(
            loanId: "L42", newName: "二次编辑测试", newAccount: "a",
            newApr: 600, newInstallment: 180_000, newTerm: 6, newDay: 20,
            effectiveIndex: 1, adjustedRemainingPrincipal: 800_000, principalAdjustReason: "银行对账单核对"
        )
        XCTAssertTrue(edit1Ok)
        // Re-editing APR at the SAME effectiveIndex=1 (6% -> 6% then 6% -> 5.4% -> 6%) must NOT wipe the 8000 calibration!
        let sameIdxEditOk = await st.updateLoanPlan(
            loanId: "L42", newName: "二次编辑测试", newAccount: "a",
            newApr: 540, newInstallment: 180_000, newTerm: 6, newDay: 20,
            effectiveIndex: 1
        )
        XCTAssertTrue(sameIdxEditOk)
        XCTAssertEqual(st.document.plan.loans[0].principalAdjustmentCents, 800_000, "Same effectiveIndex edit must keep calibration")
        let restoreAprOk = await st.updateLoanPlan(
            loanId: "L42", newName: "二次编辑测试", newAccount: "a",
            newApr: 600, newInstallment: 180_000, newTerm: 6, newDay: 20,
            effectiveIndex: 1
        )
        XCTAssertTrue(restoreAprOk)
        XCTAssertEqual(st.document.plan.loans[0].principalAdjustmentCents, 800_000)
        // Advance to 2026-12-25 and pay Period 1 (interest = 4000, principal = 176000, remaining = 624000)
        st.today = "2026-12-25"
        XCTAssertTrue(st.confirmLoanInstallment(loanId: "L42", installmentId: "L42-1"))
        let midPlan = try PlanEngine.run(st.document, today: st.today)
        XCTAssertEqual(midPlan.loans.first?.remaining, 624_000)
        XCTAssertEqual(st.remainingPrincipalBefore(effectiveIndex: 2, for: "L42"), 624_000)

        // Edit 2 at effectiveIndex=2: APR 6% -> 5% (no new calibration) MUST preserve prior calibration (624000 -> 2600 interest)
        let edit2Ok = await st.updateLoanPlan(
            loanId: "L42", newName: "二次编辑测试", newAccount: "a",
            newApr: 500, newInstallment: 180_000, newTerm: 6, newDay: 20,
            effectiveIndex: 2
        )
        XCTAssertTrue(edit2Ok)
        let after2 = try PlanEngine.run(st.document, today: st.today)
        let d2 = try XCTUnwrap(after2.loans.first)
        XCTAssertEqual(d2.remaining, 624_000, "Prior calibration must survive second edit")
        XCTAssertEqual(d2.items[2].interest, 2_600, "6240 * 5% / 12 = 26.00")

        // Lowering effectiveIndex: Edit 3 at effectiveIndex=3 locks unpaid index 2, then Edit 4 at effectiveIndex=2 prunes index 2 lock
        let edit3Ok = await st.updateLoanPlan(
            loanId: "L42", newName: "二次编辑测试", newAccount: "a",
            newApr: 400, newInstallment: 180_000, newTerm: 6, newDay: 20,
            effectiveIndex: 3
        )
        XCTAssertTrue(edit3Ok)
        XCTAssertTrue(st.document.plan.loans[0].lockedHistory?.contains(where: { $0.index == 2 }) == true)
        let edit4Ok = await st.updateLoanPlan(
            loanId: "L42", newName: "二次编辑测试", newAccount: "a",
            newApr: 300, newInstallment: 180_000, newTerm: 6, newDay: 20,
            effectiveIndex: 2
        )
        XCTAssertTrue(edit4Ok)
        XCTAssertFalse(st.document.plan.loans[0].lockedHistory?.contains(where: { $0.index == 2 }) == true)
        let afterLower = try PlanEngine.run(st.document, today: st.today)
        XCTAssertEqual(afterLower.loans.first?.items[2].interest, 1_560, "6240 * 3% / 12 = 15.60 after lowering effectiveIndex")

        // P1-3: Duplicate lockedHistory.index must NOT crash projectInstallments and MUST fail LedgerStore.validate
        var badLoan = loan
        badLoan.lockedHistory = [
            LoanHistoryEntry(index: 0, date: "2026-11-20", principal: 170_000, interest: 10_000, cents: 180_000),
            LoanHistoryEntry(index: 0, date: "2026-11-20", principal: 170_000, interest: 10_000, cents: 180_000)
        ]
        XCTAssertFalse(ScheduleOverlapDetector.projectInstallments(for: badLoan, paidKeys: [], asOf: st.today).isEmpty)
        var badDoc = st.document
        badDoc.plan.loans = [badLoan]
        XCTAssertThrowsError(try LedgerStore.validate(badDoc))
    }

    @MainActor func testP4_3BalanceOnlyLoanGuardBatchAccountProtectionAndMergePayoffSync() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("p4-guard-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.isClockPinned = true
        st.today = "2026-12-25"
        st.upsertAccount(Account(id: "a", name: "卡A", initialBalance: 10000))
        st.upsertAccount(Account(id: "b", name: "卡B", initialBalance: 5000))
        st.upsertLoan(Loan(id: "L43", name: "保护测试", principal: 360_000, installment: 180_000, apr: 0, term: 2, start: "2026-12-20", day: 20, account: "a"))
        XCTAssertTrue(st.confirmLoanInstallment(loanId: "L43", installmentId: "L43-0"))
        let loanTx = try XCTUnwrap(st.document.transactions.first(where: { $0.paymentKey == "L43-0" }))
        let normalTx = Transaction(id: "normal-1", date: "2026-12-21", type: .expense, category: "餐饮", accountId: "a", amount: 50)
        st.upsertTransaction(normalTx)

        // P1-4 & P1-2: Setting balanceOnly=true or '平账' category on loan payment must be rejected (incl. batchUpdateCategory)
        var balEdit = loanTx
        balEdit.balanceOnly = true
        st.upsertTransaction(balEdit)
        XCTAssertNil(st.document.transactions.first(where: { $0.id == loanTx.id })?.balanceOnly)
        var pingLoanEdit = loanTx
        pingLoanEdit.category = "平账"
        st.upsertTransaction(pingLoanEdit)
        XCTAssertEqual(st.document.transactions.first(where: { $0.id == loanTx.id })?.category, "贷款还款")
        XCTAssertFalse(st.batchUpdateCategory(ids: [loanTx.id], category: "平账", forType: .expense))
        XCTAssertTrue(st.batchUpdateCategory(ids: [loanTx.id, normalTx.id], category: "平账", forType: .expense))
        XCTAssertEqual(st.document.transactions.first(where: { $0.id == loanTx.id })?.category, "贷款还款")
        XCTAssertEqual(st.document.transactions.first(where: { $0.id == normalTx.id })?.category, "平账")

        // P1-4: batchUpdateAccount must skip loan-linked tx while updating ordinary tx
        XCTAssertTrue(st.batchUpdateAccount(ids: [loanTx.id, normalTx.id], accountId: "b"))
        XCTAssertEqual(st.document.transactions.first(where: { $0.id == loanTx.id })?.accountId, "a")
        XCTAssertEqual(st.document.transactions.first(where: { $0.id == normalTx.id })?.accountId, "b")
        XCTAssertFalse(st.batchUpdateAccount(ids: [loanTx.id], accountId: "b"))

        // P2-6: Merge with competing payoff transactions keeps newer winner and updates loan.payoff.txId
        var localDoc = st.document
        var localPoTx = Transaction(id: "po-old", date: "2026-12-24", type: .expense, category: "贷款还款", accountId: "a", amount: 1800, createdAt: 100, updatedAt: 100)
        localPoTx.paymentKey = "L43-payoff"
        localDoc.transactions.append(localPoTx)
        localDoc.plan.loans[0].payoff = LoanPayoffRecord(date: "2026-12-24", account: "a", totalCents: 180_000, principalCents: 180_000, interestCents: 0, feeCents: 0, txId: "po-old", linkedExisting: false, settledAt: 100)
        var remoteDoc = localDoc
        remoteDoc.transactions.removeAll { $0.id == "po-old" }
        var remotePoTx = Transaction(id: "po-new", date: "2026-12-25", type: .expense, category: "贷款还款", accountId: "a", amount: 1800, createdAt: 200, updatedAt: 200)
        remotePoTx.paymentKey = "L43-payoff"
        remoteDoc.transactions.append(remotePoTx)
        let merged = LedgerStore.merge(incoming: remoteDoc, into: localDoc)
        XCTAssertEqual(merged.plan.loans[0].payoff?.txId, "po-new")
        XCTAssertNil(merged.transactions.first(where: { $0.id == "po-old" })?.paymentKey)
    }

    @MainActor func testP4_4MultiBookCanonicalUUIDSafeRollbackIntentGuardAndReminderCopy() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("p4-books-\(UUID().uuidString)")
        let suite = "ledger.test.p4.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: root)
            defaults.removePersistentDomain(forName: suite)
        }
        let st = AppState(booksRootDirectory: root, userDefaults: defaults)
        await st.loadInitialData()
        let createdSubId = await st.createAndSwitchBook(name: "测试副账本")
        let subId = try XCTUnwrap(createdSubId)
        st.upsertAccount(Account(id: "sub-a", name: "副卡", initialBalance: 500))
        st.ledgerFilter.accountId = "sub-a"
        await st.flushPendingSave()

        // Soft-delete current sub-book resets ledgerFilter AND rejects lowercase UUID switchBook
        let softDeleted = await st.softDeleteBook(id: subId)
        XCTAssertTrue(softDeleted)
        XCTAssertNil(st.ledgerFilter.accountId, "softDeleteBook must reset stale sub-book ledgerFilter")
        let lowerSwitched = await st.switchBook(subId.lowercased())
        XCTAssertFalse(lowerSwitched, "Lowercase deleted UUID must be rejected")
        XCTAssertEqual(st.bookID, "")

        // Shortcut appendIntent targeting a soft-deleted sub-book directory must fail without recreating ghost dir
        let ghostDir = root.appendingPathComponent("books", isDirectory: true).appendingPathComponent(subId, isDirectory: true)
        let deletedStore = LedgerStore(baseDirectory: ghostDir)
        let intentTx = Transaction(id: "intent-1", date: "2026-12-25", type: .expense, category: "餐饮", accountId: "sub-a", amount: 10)
        let deletedIds = BookDirectoryManager.deletedBookIds(from: defaults)
        do {
            _ = try await deletedStore.appendIntent(intentTx, candidates: [], deletedBookIds: deletedIds)
            XCTFail("appendIntent must reject soft-deleted sub-book")
        } catch {
            XCTAssertFalse(FileManager.default.fileExists(atPath: ghostDir.path), "Rejected appendIntent must not recreate ghost directory")
        }

        // P1-5: restoreDeletedBook failure when active dir exists must NOT invert-move active dir into deleted_books
        try FileManager.default.createDirectory(at: ghostDir, withIntermediateDirectories: true)
        let marker = ghostDir.appendingPathComponent("keep.txt")
        try "important".write(to: marker, atomically: true, encoding: .utf8)
        XCTAssertFalse(st.restoreDeletedBook(id: subId))
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path), "Failed restore must NOT move active dir into deleted_books")

        // P2-2: ReminderCenter.nextReminderDescription with remindEnabled == false must not say '提醒时刻已过'
        let desc = ReminderCenter.nextReminderDescription(
            for: "L1-0",
            dueDate: "2026-12-28",
            inScheduledWindow: true,
            status: .idleNoUpcoming,
            remindEnabled: false
        )
        XCTAssertTrue(desc.contains("账单到期提醒已关闭"), "Got: \(desc)")
    }

    @MainActor func testReviewUnlinkThenReplaceSchedule() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.isClockPinned = true
        st.today = "2026-12-20"
        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "a", name: "测试卡", initialBalance: 5000)]
        doc.plan.salary = 15
        doc.plan.bonus = 28
        doc.plan.loans = [Loan(id: "car", name: "车贷", principal: 1000000, installment: 180000, apr: 1200, term: 6, start: "2026-12-20", day: 20, account: "a")]
        let tx = Transaction(id: "manual", date: "2026-12-20", type: .expense, category: "交通", accountId: "a", amount: 1800)
        doc.transactions = [tx]
        st.document = doc
        XCTAssertTrue(st.linkLoanInstallment(loanId: "car", installmentId: "car-0", existingTx: tx))
        let firstEdit = await st.updateLoanPlan(loanId: "car", newName: "车贷", newAccount: "a", newApr: 600, newInstallment: 180000, newTerm: 6, newDay: 20, effectiveIndex: 1)
        XCTAssertTrue(firstEdit)
        XCTAssertTrue(st.unlinkLoanInstallment(loanId: "car", installmentId: "car-0", txId: "manual"))
        XCTAssertEqual(try PlanEngine.run(st.document, today: st.today).loans.first?.done, 0)
        let secondEdit = await st.updateLoanPlan(loanId: "car", newName: "车贷", newAccount: "a", newPrincipal: 1000000, newStart: "2026-12-25", newApr: 600, newInstallment: 160000, newTerm: 7, newDay: 25, effectiveIndex: 0)
        XCTAssertTrue(secondEdit)
        let saved = try XCTUnwrap(st.document.plan.loans.first)
        XCTAssertEqual(saved.installment, 160000)
        XCTAssertEqual(saved.start, "2026-12-25")
        XCTAssertNil(saved.lockedHistory)
        XCTAssertNil(saved.principalAdjustmentIndex)
        XCTAssertNil(saved.principalAdjustmentCents)
        let result = try PlanEngine.run(st.document, today: st.today)
        let due = try XCTUnwrap(result.loans.first?.items.first)
        XCTAssertEqual(result.balance, 320000)
        XCTAssertEqual(st.document.transactions.count, 1)
        XCTAssertEqual(due.date, "2026-12-25")
        XCTAssertEqual(due.cents, 160000)
        XCTAssertEqual(result.reserve, 160000)
        XCTAssertEqual(result.available, 160000)
    }
}

// MARK: - Independent Audit Acceptance Suite (from Ledger-3.1.2-AuditKit, unmodified assertions)

final class IndependentAuditTests: XCTestCase {
    private func fixture() -> LedgerDocument {
        var d = LedgerDocument.empty()
        d.accounts = [Account(id: "a", name: "日常卡", initialBalance: 2450)]
        return d
    }

    @MainActor private func excludedBill(batch: Bool) async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.today = "2026-12-20"
        st.isClockPinned = true
        st.document = fixture()
        let r = RecurringRule(id: "housing", title: "住房", dayOfMonth: 20, type: .expense,
                              category: "住房", accountId: "a", amount: 1800, createdMonth: "2026-12")
        st.upsertRecurringRule(r)
        let day = try XCTUnwrap(LedgerDate.date(from: st.today))
        st.confirmRecurringRule(r, forMonth: "2026-12", now: day)
        let id = try XCTUnwrap(st.document.transactions.first?.id)
        let paid = try PlanEngine.run(st.document, today: st.today)
        XCTAssertEqual(paid.available, 65000)
        if batch { _ = st.batchUpdateInclude(ids: [id], include: false) }
        else { st.toggleTransactionInclude(id: id) }
        await st.flushPendingSave()
        XCTAssertFalse(st.isDirty)
        let after = try PlanEngine.run(st.document, today: st.today)
        XCTAssertEqual(after.available, 65000, "拒绝取消计入，或同时恢复待扣预留。不可无提示释放资金。")
    }
    @MainActor func testA1SingleExcludeBill() async throws { try await excludedBill(batch: false) }
    @MainActor func testA1BatchExcludeBill() async throws { try await excludedBill(batch: true) }

    func testA2FixedRefundDoesNotReleaseLivingCap() throws {
        var d = fixture()
        d.plan.firstLimit = 50000
        var fixed = Transaction(id: "housing", date: "2026-12-20", type: .expense,
                                category: "住房", accountId: "a", amount: 1000)
        fixed.fixedRule = "r"
        d.recurringRules = [RecurringRule(id: "r", title: "住房", dayOfMonth: 20,
            type: .expense, category: "住房", accountId: "a", amount: 1000,
            lastHandledMonth: "2026-12", createdMonth: "2026-12",
            periodStates: ["2026-12": RecurringPeriodRecord(status: .confirmed, txId: fixed.id)])]
        d.transactions = [
            fixed,
            Transaction(id: "food", date: fixed.date, type: .expense, category: "餐饮", accountId: "a", amount: 300),
            Transaction(id: "refund", date: fixed.date, type: .income, category: "退款",
                        accountId: "a", amount: 200, refundForTxId: "housing", offsetExpenseCategory: "住房")
        ]
        let p = try PlanEngine.run(d, today: fixed.date)
        XCTAssertEqual(p.available, 20000)
        XCTAssertEqual(p.spent, 30000)
        XCTAssertEqual(LedgerCalculator.livingExpense(year: 2026, month: 12, in: d, asOf: fixed.date), 300)
        XCTAssertEqual(LedgerCalculator.periodTotals(year: 2026, month: 12, in: d, asOf: fixed.date).expense, 1100)
    }

    func testB1FutureRowNotInCurrentImportDelta() throws {
        let base = fixture()
        var incoming = base
        let future = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 5, to: Date()))
        incoming.transactions = [Transaction(id: "later", date: LedgerDate.isoString(from: future),
                                              type: .expense, category: "交通", accountId: "a", amount: 900)]
        let diff = LedgerStore.analyzeImport(incoming: incoming, current: base, sourceName: "future.json")
        XCTAssertEqual(diff.balanceChange, 0, "今日净资产变动不能包含未来实记。若产品决定改名为包含未来，需改测独立的今日字段。")
    }

    func testB2InvalidLoanMustNotDropEntireList() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LedgerStore(baseDirectory: dir)
        var doc = fixture()
        doc.plan.loans = [Loan(name: "有效计划", principal: 120000, installment: 10000, apr: 0,
                               term: 12, start: "2026-12-20", day: 20, account: "a")]
        let data = try JSONEncoder().encode(doc)
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String:Any])
        var plan = try XCTUnwrap(root["plan"] as? [String:Any])
        var loans = try XCTUnwrap(plan["loans"] as? [[String:Any]])
        loans.append(["id":"incomplete", "name":"缺少字段"])
        plan["loans"] = loans
        root["plan"] = plan
        let mixed = try JSONSerialization.data(withJSONObject: root)
        do {
            let decoded = try await store.decodeDocument(from: mixed)
            XCTAssertEqual(decoded.plan.loans.first?.name, "有效计划", "应报错或保留有效项目并提示，不能把两笔一起清空")
        } catch { return }
    }

    func testB3ReimportOwnWorkbookDoesNotDuplicateRefund() throws {
        var d = fixture()
        d.transactions = [
            Transaction(id: "expense-a", date: "2026-12-15", type: .expense,
                        category: "餐饮", accountId: "a", amount: 100),
            Transaction(id: "refund-a", date: "2026-12-16", type: .income, category: "退款",
                        accountId: "a", amount: 20, refundForTxId: "expense-a", offsetExpenseCategory: "餐饮")
        ]
        let x = try XlsxCodec.build(document: d)
        let parsed = try XlsxCodec.parse(data: x)
        let merged = LedgerStore.merge(incoming: parsed, into: d)
        XCTAssertEqual(merged.transactions.count, 2)
        XCTAssertEqual(LedgerCalculator.netWorth(in: merged, asOf: "2026-12-20"), 2370)
    }

    @MainActor func testB4MemoCannotPretendToAffectBalanceOnConfirmation() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.today = "2026-12-20"
        st.document = fixture()
        st.upsertTransaction(Transaction(id: "memo", date: "2026-12-28", type: .income,
                                         category: "工资", accountId: "a", amount: 200,
                                         include: false, isPendingPlanned: true))
        st.confirmPlannedTransaction(id: "memo")
        await st.flushPendingSave()
        let t = try XCTUnwrap(st.document.transactions.first)
        XCTAssertTrue(t.isPendingPlanned == true || LedgerCalculator.countsInActualBalance(t, asOf: st.today),
                      "保留为计划并提示，或经明确确认后计入实际余额")
    }

    @MainActor func testB5CannotWithdrawFuturePocketDeposit() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.today = "2026-12-20"
        st.document = fixture()
        let pocket = Pocket(name: "专项", target: 100000, monthly: 10000, entries: [
            GoalPayment(date: "2026-12-10", cents: 10000), GoalPayment(date: "2026-12-30", cents: 10000)])
        st.upsertPocket(pocket)
        st.recordPocketPayment(pocketId: pocket.id, cents: -15000)
        await st.flushPendingSave()
        let p = try PlanEngine.run(st.document, today: st.today)
        XCTAssertEqual(p.goals.first?.value, 10000, "仅测试写入层，正常界面另有禁用按钮")
    }

    func testB6ExplicitInvalidInclusionFlagMustNotBecomeTrue() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LedgerStore(baseDirectory: dir)
        var doc = fixture()
        doc.transactions = [Transaction(id: "flag", date: "2026-12-15", type: .expense,
                                         category: "交通", accountId: "a", amount: 100, include: false)]
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(doc)) as? [String:Any])
        var rows = try XCTUnwrap(obj["transactions"] as? [[String:Any]])
        rows[0]["include"] = "false"
        obj["transactions"] = rows
        let data = try JSONSerialization.data(withJSONObject: obj)
        do {
            let decoded = try await store.decodeDocument(from: data)
            XCTAssertEqual(decoded.transactions.first?.include, false)
        } catch { return }
    }
}

extension RegressionTests {
    private func splitFixture() -> (LedgerDocument, Transaction, [Allocation]) {
        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "a", name: "工资"), Account(id: "b", name: "生活"), Account(id: "c", name: "存款")]
        doc.accounts[2].savingsOnly = true
        let income = Transaction(id: "salary-1", date: "2026-12-15", type: .income, category: "工资", accountId: "a", amount: 10000)
        doc.transactions = [income]
        let rows = zip(["a", "b", "c"], [5000.0,3000.0,2000.0]).map { destination, amount in
            Allocation(date: income.date, source: income.category, fromAccountId: "a", toAccountId: destination, amount: amount, note: "")
        }
        return (doc, income, rows)
    }

    func testSplitAndSavingsSpreadsheetRoundTrip() throws {
        var (doc, tx, rows) = splitFixture()
        rows[1].share = 3000
        rows[2].takesRemaining = true
        XCTAssertNil(doc.replaceSplit(income: tx, previous: [], rows: rows, draft: true, today: tx.date))
        var goal = SavingsGoal(name: "储蓄目标", target: 50000, due: "2027-12-01")
        goal.monthlyCents = 120000
        goal.savingsAccountsOnly = true
        doc.goals = [goal]
        let copy = try XlsxCodec.parse(data: XlsxCodec.build(document: doc))
        XCTAssertEqual(copy.splits(for: tx.id).count, 3)
        XCTAssertTrue(copy.allocations.allSatisfy { $0.draft == true })
        XCTAssertTrue(copy.allocations.contains { $0.share == 3000 })
        XCTAssertTrue(copy.allocations.contains { $0.takesRemaining == true })
        XCTAssertEqual(copy.goals.first?.monthlyCents, 120000)
        XCTAssertEqual(copy.goals.first?.savingsAccountsOnly, true)
        XCTAssertEqual(copy.account(by: "c")?.savingsOnly, true)
    }

    func testWholeSplitPreviewAndTailCents() {
        var a = SplitLine(account: "a")
        a.input = "5000"
        var b = SplitLine(account: "b")
        b.input = "30"
        b.kind = .percent
        var c = SplitLine(account: "c")
        c.kind = .rest
        let proposal = SplitPreview(lines: [a, b, c], income: 1000001)
        XCTAssertEqual(proposal.amounts, [500000,300000,200001])
        XCTAssertEqual(proposal.remainder, 0)
        XCTAssertFalse(SplitPreview(lines: [a, c, c], income: 1000000).valid)
        XCTAssertFalse(SplitPreview(lines: [a, b], income: 600000).valid)
        b.input = "10.001"
        XCTAssertFalse(SplitPreview(lines: [a, b], income: 1000000).valid)
    }

    func testDraftResumeAndCommitGuards() throws {
        let (initial, tx, rows) = splitFixture()
        var doc = initial
        let partial = Array(rows.prefix(2))
        XCTAssertNotNil(doc.replaceSplit(income: tx, previous: [], rows: partial, draft: false, today: tx.date))
        XCTAssertNotNil(doc.replaceSplit(income: tx, previous: [], rows: rows + [rows[0]], draft: true, today: tx.date))
        XCTAssertNil(doc.replaceSplit(income: tx, previous: [], rows: partial, draft: true, today: tx.date))
        XCTAssertEqual(LedgerCalculator.flowOverview(year: 2026, month: 12, in: doc).grandTotal, 0)
        doc = try JSONDecoder().decode(LedgerDocument.self, from: JSONEncoder().encode(doc))
        let saved = doc.splits(for: tx.id)
        XCTAssertEqual(saved.count, 2)
        XCTAssertNotNil(doc.replaceSplit(income: tx, previous: [], rows: rows, draft: false, today: tx.date))
        XCTAssertNil(doc.replaceSplit(income: tx, previous: saved, rows: rows, draft: false, today: tx.date))
        XCTAssertEqual(doc.splitStatus(tx), "已全部分配")
        XCTAssertEqual(LedgerCalculator.flowOverview(year: 2026, month: 12, in: doc).grandTotal, 10000)
        XCTAssertEqual(LedgerCalculator.accountBalance(for: "a", in: doc), 10000)
        XCTAssertEqual(doc.transactions.count, 1)
    }

    @MainActor func testQuickIncomeThenImmediateSplitUsesSavedRow() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LedgerStore(baseDirectory: dir)
        let (fixture, tx, rows) = splitFixture()
        var initial = fixture
        initial.transactions = []
        _ = try await store.save(initial, autoDailySnapshot: false)
        let st = AppState(store: store)
        await st.loadInitialData()
        st.isClockPinned = true
        st.today = tx.date
        st.upsertTransaction(tx)
        let income = try XCTUnwrap(st.recordedIncome(id: tx.id))
        XCTAssertEqual(income, st.document.transactions.first)
        XCTAssertNotNil(income.updatedAt)
        let ok = await st.commitSplit(income: income, previous: [], rows: rows, draft: false)
        XCTAssertTrue(ok)
        let saved = try await store.load()
        XCTAssertEqual(saved.splits(for: tx.id).count, 3)
        XCTAssertEqual(saved.transactions.count, 1)
        XCTAssertEqual(saved.allocationState(income), .complete)
    }

    @MainActor func testWholeSplitRestartTransferAndDuplicate() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LedgerStore(baseDirectory: dir)
        let (initial, tx, rows) = splitFixture()
        _ = try await store.save(initial, autoDailySnapshot: false)
        let st = AppState(store: store)
        await st.loadInitialData()
        st.isClockPinned = true
        st.today = tx.date
        let saved = await st.commitSplit(income: tx, previous: [], rows: rows, draft: false)
        XCTAssertTrue(saved)
        let plan = try await store.load()
        let a = try XCTUnwrap(plan.allocations.first)
        let c = try XCTUnwrap(plan.allocations.last)
        st.link(a)
        st.link(c)
        st.link(c)
        XCTAssertEqual(st.document.transactions.count, 2)
        XCTAssertEqual(LedgerCalculator.accountBalance(for: "c", in: st.document), 2000)
        XCTAssertEqual(try PlanEngine.run(st.document, today: tx.date).available, 800000)
        let existing = Transaction(date: tx.date, type: .transfer, category: "转账", accountId: "a", toAccountId: "b", amount: 3000)
        st.upsertTransaction(existing)
        st.link(plan.allocations[1], existing: existing)
        st.link(plan.allocations[1], existing: existing)
        XCTAssertEqual(st.document.transactions.count, 3)
        XCTAssertEqual(LedgerCalculator.netWorth(in: st.document), 10000)
        st.deleteTransaction(id: tx.id)
        XCTAssertTrue(st.document.transactions.contains(tx))
        let removed = await st.commitSplit(income: tx, previous: plan.allocations, rows: [], draft: false, remove: true)
        XCTAssertFalse(removed)
        st.unlinkAllocation(c.id)
        st.unlinkAllocation(plan.allocations[1].id)
        let cleared = await st.commitSplit(income: tx, previous: plan.allocations, rows: [], draft: false, remove: true)
        XCTAssertTrue(cleared)
        XCTAssertEqual(st.document.transactions.count, 3)
    }

    func testSavingsAndSharedPotLimits() throws {
        let (initial, _, _) = splitFixture()
        var doc = initial
        doc.accounts[2].initialBalance = 20000
        var total = SavingsGoal(name: "总目标", target: 100000, due: "")
        total.savingsAccountsOnly = true
        let card = SavingsGoal(name: "购车", target: 100000, due: "", accountId: "c")
        doc.goals = [total, card]
        doc.plan.pockets = [Pocket(name: "应急", target: 1000000, monthly: 50000,
            entries: [GoalPayment(date: "2026-12-16", cents: 1000000)], accountID: "c")]
        XCTAssertEqual(doc.pocketCapacity(account: "c", today: "2026-12-16"), 1000000)
        XCTAssertEqual(LedgerCalculator.goalProgress(for: total, in: doc).current, 20000)
        XCTAssertEqual(LedgerCalculator.goalProgress(for: card, in: doc).current, 20000)
        XCTAssertEqual(LedgerCalculator.netWorth(in: doc), 30000)
        XCTAssertEqual(doc.everydayIDs, ["a","b"])
    }

    @MainActor func testPotDepositRejectsDoubleUse() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let st = AppState(store: LedgerStore(baseDirectory: dir))
        await st.loadInitialData()
        st.document = splitFixture().0
        st.upsertPocket(Pocket(id: "p", name: "应急", target: 1000000, monthly: 50000, accountID: "a"))
        st.upsertPocket(Pocket(id: "q", name: "旅游", target: 1000000, monthly: 50000, accountID: "a"))
        XCTAssertTrue(st.recordPocketPayment(pocketId: "p", cents: 700000))
        XCTAssertFalse(st.recordPocketPayment(pocketId: "q", cents: 300001))
        XCTAssertTrue(st.recordPocketPayment(pocketId: "q", cents: 300000))
        XCTAssertTrue(st.recordPocketPayment(pocketId: "q", cents: -300000))
        XCTAssertEqual(LedgerCalculator.netWorth(in: st.document), 10000)
        await st.flushPendingSave()
    }

    func testBudgetFilterRetainsMonthAndRefund() {
        var doc = sample()
        let original = row("food", amount: 100)
        var earlier = row("prior", amount: 50)
        earlier.date = "2026-11-29"
        let refund = Transaction(id: "refund", date: original.date, type: .income, category: "退款", accountId: "a", amount: 20,
            refundForTxId: original.id, offsetExpenseCategory: "交通")
        doc.transactions = [original, earlier, refund]
        var filter = LedgerFilter(year: 2026, month: 12, type: .expense, category: "交通")
        filter.netCategory = true
        filter.setDateRange(from: nil, through: "2026-12-20", crossMonth: false)
        XCTAssertEqual(filter.activeCount, 3)
        XCTAssertFalse(filter.ignorePeriod)
        let result = LedgerCalculator.filteredLedger(doc: doc, filter: filter, asOf: "2026-12-20")
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.totalExpense, 80)
    }

    func testLegacySplitAndNewSchemeRoundTrip() throws {
        let (initial, tx, rows) = splitFixture()
        var doc = initial
        var old = rows[0]
        old.id = "dist-" + tx.id + "-save"
        doc.allocations = [old]
        XCTAssertEqual(doc.splits(for: tx.id), [old])
        doc.plan.frequency = .once
        doc.saveScheme(name: "按比例", category: "工资", rules: [Distribution(name: "日常", to: "a", percent: true, value: 5000)])
        doc.saveScheme(name: "奖金", category: "奖金", rules: [Distribution(name: "储蓄", to: "c", percent: false, value: 0, takesRemaining: true)])
        let reloaded = try JSONDecoder().decode(LedgerDocument.self, from: JSONEncoder().encode(doc))
        XCTAssertEqual(reloaded.savedSchemes.count, 2)
        XCTAssertEqual(reloaded.plan.frequency, .once)
        XCTAssertTrue(reloaded.account(by: "c")?.savingsOnly == true)
        XCTAssertEqual(reloaded.savedSchemes.first(where: { $0.name == "奖金" })?.rules.first?.takesRemaining, true)
    }
}

extension RegressionTests {
    func testFlowSeparatesRetainedBookedAndOpenAmounts() throws {
        let (fixture, income, rows) = splitFixture()
        var doc = fixture
        XCTAssertNil(doc.replaceSplit(income: income, previous: [], rows: rows, draft: false, today: income.date))
        var tx = Transaction(id: "moved", date: income.date, type: .transfer, category: "转账", accountId: "a", toAccountId: "b", amount: 3000)
        tx.sourceAllocation = rows[1].id
        doc.transactions.append(tx)
        let result = AllocationDashboard(doc: doc, year: 2026, month: 12, today: income.date)
        XCTAssertEqual(result.total, 1000000)
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result.open, 0)
        XCTAssertEqual(result.branches.map(\.permille), [500,300,200])
        XCTAssertEqual(result.branches.map(\.retained), [500000,0,0])
        XCTAssertEqual(result.branches.map(\.booked), [0,300000,0])
        XCTAssertEqual(result.branches.map(\.outstanding), [0,0,200000])
        XCTAssertEqual(MoneyMath.toCents(LedgerCalculator.flowOverview(year: 2026, month: 12, in: doc).grandTotal), result.total)
    }

    func testFlowCentsPartialAndMismatch() throws {
        let (fixture, income, rows) = splitFixture()
        var doc = fixture
        XCTAssertNil(doc.replaceSplit(income: income, previous: [], rows: rows, draft: false, today: income.date))
        var tx = Transaction(id: "part", date: income.date, type: .transfer, category: "转账", accountId: "a", toAccountId: "c", amount: 600.01)
        tx.sourceAllocation = rows[2].id
        doc.transactions.append(tx)
        func branch() throws -> AllocationDashboard.Branch {
            try XCTUnwrap(AllocationDashboard(doc: doc, year: 2026, month: 0, today: income.date).branches.first { $0.id == "c" })
        }
        XCTAssertEqual(try branch().booked, 60001)
        XCTAssertEqual(try branch().outstanding, 139999)
        for mutation in 0...5 {
            var invalid = tx
            switch mutation {
            case 0: invalid.date = "2026-12-16"
            case 1: invalid.isPendingPlanned = true
            case 2: invalid.toAccountId = "b"
            case 3: invalid.amount = 2000.01
            case 4: invalid.balanceOnly = true
            default: invalid.include = false
            }
            doc.transactions[1] = invalid
            XCTAssertEqual(try branch().review, 200000)
            XCTAssertEqual(try branch().booked, 0)
            XCTAssertEqual(try branch().outstanding, 0)
        }
    }

    func testFlowPeriodScopeDraftAndUnboundHistory() throws {
        let (fixture, income, rows) = splitFixture()
        var doc = fixture
        XCTAssertNil(doc.replaceSplit(income: income, previous: [], rows: [rows[0]], draft: true, today: income.date))
        var manual = rows[1]
        manual.date = "2026-11-15"
        doc.allocations.append(manual)
        let dec = AllocationDashboard(doc: doc, year: 2026, month: 12, today: income.date)
        XCTAssertEqual(dec.drafts, 1)
        XCTAssertEqual(dec.open, 1)
        XCTAssertEqual(dec.total, 0)
        XCTAssertEqual(dec.branches, [])
        let year = AllocationDashboard(doc: doc, year: 2026, month: 0, today: income.date)
        XCTAssertEqual(year.total, 300000)
        XCTAssertEqual(year.unbound, 1)
        XCTAssertEqual(year.open, 1)
        XCTAssertEqual(AllocationDashboard(doc: doc, year: 2025, month: 0, today: income.date).total, 0)
        XCTAssertEqual(AllocationDashboard(doc: doc, year: 2026, month: 12, today: "2026-12-10").open, 0)
    }

    func testFlowAggregatesAccountsAndRoundsToOneHundred() {
        var (doc, tx, rows) = splitFixture()
        for index in rows.indices { rows[index].amount = 1 }
        rows[0].amount = 0.99
        var extra = rows[0]
        extra.id = "another"
        extra.amount = 0.01
        extra.source = "奖金"
        doc.allocations = rows + [extra]
        let result = AllocationDashboard(doc: doc, year: 2026, month: 12, today: tx.date)
        XCTAssertEqual(result.branches.count, 3)
        XCTAssertEqual(result.total, 300)
        XCTAssertEqual(result.branches.map(\.permille).sorted(), [333,333,334])
        XCTAssertEqual(result.branches.first(where: { $0.id == "a" })?.sources, Set(["工资","奖金"]))
        XCTAssertEqual(result.open, 1)
        doc.allocations.reverse()
        XCTAssertEqual(result, AllocationDashboard(doc: doc, year: 2026, month: 12, today: tx.date))
    }

    func testFlowRestoresOldLayoutWithoutResurrectingHiddenModule() {
        let old = HomeModuleID.defaultOrder.filter { $0 != .allocationFlow }
        let current = HomeModuleID.sanitize(old)
        XCTAssertEqual(current.filter { $0 != .allocationFlow }, old)
        XCTAssertEqual(current.filter { $0 == .allocationFlow }.count, 1)
        XCTAssertFalse(HomeModuleID.hiddenForUpgrade(order: old, hidden: [.netWorth]).contains(.allocationFlow))
        XCTAssertTrue(HomeModuleID.hiddenForUpgrade(order: current, hidden: [.allocationFlow]).contains(.allocationFlow))
        XCTAssertTrue(HomeModuleID.hiddenForUpgrade(order: old, hidden: [.allocationFlow]).contains(.allocationFlow))
        XCTAssertEqual(HomeModuleID.sanitize(current), current)
    }

    func testLedgerFilterDatesSurviveTypeChanges() {
        var filter = LedgerFilter(year: 2026, month: 12)
        filter.setDateRange(from: nil, through: nil, crossMonth: true)
        XCTAssertEqual(filter.activeCount, 1)
        filter.selectType(.income)
        XCTAssertTrue(filter.ignorePeriod)
        filter.setDateRange(from: "2026-12-11", through: nil, crossMonth: false)
        filter.selectType(.expense)
        XCTAssertFalse(filter.ignorePeriod)
        XCTAssertEqual(filter.fromDate, "2026-12-11")
        filter.setDateRange(from: nil, through: "2026-12-14", crossMonth: true)
        filter.selectType(.transfer)
        XCTAssertTrue(filter.ignorePeriod)
        XCTAssertEqual(filter.activeCount, 2)
        filter.selectType(.reimbursePending)
        filter.setDateRange(from: nil, through: nil, crossMonth: false)
        filter.selectType(.reimbursePending)
        XCTAssertFalse(filter.ignorePeriod)
    }

    @MainActor func testFlowDrillDownKeepsPeriodAndClearsOldDestination() {
        let state = AppState()
        state.selectedYear = 2026
        state.selectedMonth = 11
        state.openAssetsFlow(destination: "c")
        XCTAssertEqual(state.selectedTab, .assets)
        XCTAssertEqual(state.selectedAssetsSegment, .flow)
        XCTAssertEqual(state.flowDestination, "c")
        state.openAssetsFlow()
        XCTAssertNil(state.flowDestination)
        XCTAssertEqual(state.selectedMonth, 11)
        XCTAssertEqual(state.selectedYear, 2026)
    }

    func testFlowLegacyReferenceAndCandidateEligibility() {
        let (fixture, income, rows) = splitFixture()
        var doc = fixture
        doc.allocations = rows.enumerated().map { index, row in
            var copy = row
            copy.id = "dist-\(income.id)-\(index)"
            return copy
        }
        XCTAssertEqual(AllocationDashboard(doc: doc, year: 2026, month: 12, today: income.date).open, 0)
        var tx = Transaction(id: "fixed", date: income.date, type: .transfer, category: "转账", accountId: "a", toAccountId: "b", amount: 3000)
        tx.fixedRule = "loan"
        doc.transactions.append(tx)
        XCTAssertTrue(doc.candidateTransfers(for: doc.allocations[1], includeHistory: true).isEmpty)
        doc.transactions[1].fixedRule = nil
        doc.transactions[1].balanceOnly = true
        XCTAssertTrue(doc.candidateTransfers(for: doc.allocations[1], includeHistory: true).isEmpty)
    }
}

extension RegressionTests {
    @MainActor func testDeleteManualPlanRetainsTransferAndUndoRestoresLink() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LedgerStore(baseDirectory: dir)
        let (fixture, income, rows) = splitFixture()
        var doc = fixture
        doc.allocations = [rows[1]]
        var tx = Transaction(id: "qa-booked", date: income.date, type: .transfer, category: "转账", accountId: "a", toAccountId: "b", amount: 3000)
        tx.sourceAllocation = rows[1].id
        doc.transactions.append(tx)
        _ = try await store.save(doc, autoDailySnapshot: false)
        let state = AppState(store: store)
        await state.loadInitialData()
        state.isClockPinned = true
        state.today = income.date
        var altered = rows[1]
        altered.amount = 800
        XCTAssertFalse(state.upsertAllocation(altered))
        XCTAssertTrue(state.deleteAllocation(id: rows[1].id))
        XCTAssertEqual(state.document.transactions.count, 2)
        XCTAssertEqual(state.document.candidateTransfers(for: rows[1], includeHistory: true).map(\.id), [tx.id])
        XCTAssertEqual(LedgerCalculator.accountBalance(for: "b", in: state.document), 3000)
        state.performUndo()
        XCTAssertEqual(state.document.allocations, [rows[1]])
        XCTAssertEqual(state.document.transactions.last?.sourceAllocation, rows[1].id)
        await state.flushPendingSave()
    }

    @MainActor func testSingleRowEditsCannotBreakFullIncome() throws {
        let (fixture, income, rows) = splitFixture()
        let state = AppState()
        state.document = fixture
        XCTAssertNil(state.document.replaceSplit(income: income, previous: [], rows: rows, draft: false, today: income.date))
        XCTAssertFalse(state.deleteAllocation(id: rows[0].id))
        XCTAssertFalse(state.upsertAllocation(rows[0]))
        XCTAssertEqual(state.document.allocationState(income), .complete)
    }

    @MainActor func testSyncManualPlanRejectsFutureOrMixedAccountDirections() {
        let (fixture, income, rows) = splitFixture()
        let state = AppState()
        state.document = fixture
        state.isClockPinned = true
        state.today = income.date
        state.document.allocations = [rows[1]]
        var tx = Transaction(id: "future", date: "2026-12-29", type: .transfer, category: "转账", accountId: "a", toAccountId: "b", amount: 500)
        tx.sourceAllocation = rows[1].id
        state.document.transactions.append(tx)
        state.syncAllocationAmountWithLinkedTx(rows[1].id)
        XCTAssertEqual(state.document.allocations.first?.amount, 3000)
        state.document.transactions[1].date = income.date
        tx.id = "other"
        tx.date = income.date
        tx.toAccountId = "c"
        state.document.transactions.append(tx)
        state.syncAllocationAmountWithLinkedTx(rows[1].id)
        XCTAssertEqual(state.document.allocations.first?.amount, 3000)
    }

    func testIncomeTreeConservationCrossMonthAndStatuses() throws {
        var doc = LedgerDocument.empty()
        doc.accounts = [
            Account(id: "a", name: "工资卡", tint: "#007aff"),
            Account(id: "b", name: "生活卡", tint: "#34c759"),
            Account(id: "c", name: "储蓄卡", tint: "#ff9500")
        ]
        // 1. Full income with cross-month linked transfer (transfer dated Jan 2027, income Dec 2026)
        let inc1 = Transaction(id: "inc-1", date: "2026-12-15", type: .income, category: "工资", accountId: "a", amount: 10000, note: "12月实发")
        // 2. Partial + draft income
        let inc2 = Transaction(id: "inc-2", date: "2026-12-10", type: .income, category: "绩效", accountId: "a", amount: 3000)
        // 3. Over-allocated + wrong-account income + legacy longest-prefix matching
        let incShort = Transaction(id: "inc-p", date: "2026-12-05", type: .income, category: "奖金", accountId: "a", amount: 2000)
        let incLong = Transaction(id: "inc-p-extra", date: "2026-12-06", type: .income, category: "兼职", accountId: "a", amount: 1000)
        // 4. Future income must be excluded
        let futureInc = Transaction(id: "inc-fut", date: "2026-12-28", type: .income, category: "工资", accountId: "a", amount: 5000)
        doc.transactions = [inc1, inc2, incShort, incLong, futureInc]

        var rowRetained = Allocation(id: "r-keep", date: "2026-12-15", source: "工资", fromAccountId: "a", toAccountId: "a", amount: 4000, note: "留存")
        rowRetained.incomeID = "inc-1"
        // Cross-month edited allocation date (2027-01-02) still belongs to its Dec 2026 income root!
        var rowTransfer = Allocation(id: "r-life", date: "2027-01-02", source: "工资", fromAccountId: "a", toAccountId: "b", amount: 6000, note: "生活费")
        rowTransfer.incomeID = "inc-1"
        var rowDraft = Allocation(id: "r-draft", date: "2026-12-10", source: "绩效", fromAccountId: "a", toAccountId: "c", amount: 1200, note: "存钱")
        rowDraft.incomeID = "inc-2"
        rowDraft.draft = true
        var rowOver = Allocation(id: "r-over", date: "2026-12-05", source: "奖金", fromAccountId: "b", toAccountId: "c", amount: 2500, note: "超额")
        rowOver.incomeID = "inc-p"
        // Legacy 3.1 `dist-` prefix without explicit incomeID: must bind to longest matching prefix ("inc-p-extra"), NOT "inc-p"
        let rowLegacy = Allocation(id: "dist-inc-p-extra-0", date: "2026-12-06", source: "兼职", fromAccountId: "a", toAccountId: "c", amount: 1000, note: "旧格式")
        // Independent legacy plan not bound to any income
        let rowIndep = Allocation(id: "manual-legacy", date: "2026-12-12", source: "补录", fromAccountId: "a", toAccountId: "c", amount: 800, note: "独立补录")
        doc.allocations = [rowRetained, rowTransfer, rowDraft, rowOver, rowLegacy, rowIndep]

        // Cross-month linked transfer dated Jan 2027
        var crossTx = Transaction(id: "tx-cross", date: "2027-01-02", type: .transfer, category: "转账", accountId: "a", toAccountId: "b", amount: 6000)
        crossTx.sourceAllocation = "r-life"
        doc.transactions.append(crossTx)

        // Evaluated on 2026-12-20: crossTx is in the future (2027-01-02 > 2026-12-20), so r-life flags "转账待核对"
        let treeDec = IncomeTree(doc: doc, year: 2026, month: 12, today: "2026-12-20")
        XCTAssertEqual(treeDec.title, "2026 年 12 月")
        XCTAssertEqual(treeDec.total, 1_600_000) // 10000 + 3000 + 2000 + 1000 (future 5000 & independent 800 excluded)
        XCTAssertEqual(treeDec.sources.count, 4)
        XCTAssertEqual(treeDec.independent.map(\.id), ["manual-legacy"])

        let src1Dec = try XCTUnwrap(treeDec.sources.first(where: { $0.id == "inc-1" }))
        XCTAssertEqual(MoneyMath.toCents(src1Dec.tx.amount), 1_000_000)
        XCTAssertEqual(src1Dec.leaves.reduce(Int64(0)) { $0 + $1.cents }, 1_000_000)
        XCTAssertEqual(src1Dec.discrepancy, 0)
        XCTAssertFalse(src1Dec.wrongAccount)
        XCTAssertEqual(src1Dec.leaves.first(where: { $0.id == "row-r-keep" })?.status, "原卡留存")
        XCTAssertEqual(src1Dec.leaves.first(where: { $0.id == "row-r-life" })?.status, "转账待核对")

        // Evaluated on 2027-01-05 (still viewing 2026-12 period): cross-month transfer is now effective and matched!
        let treeJan = IncomeTree(doc: doc, year: 2026, month: 12, today: "2027-01-05")
        let src1Jan = try XCTUnwrap(treeJan.sources.first(where: { $0.id == "inc-1" }))
        XCTAssertEqual(src1Jan.leaves.first(where: { $0.id == "row-r-life" })?.status, "已转账")

        // Draft + remaining conservation on inc-2
        let src2 = try XCTUnwrap(treeDec.sources.first(where: { $0.id == "inc-2" }))
        XCTAssertTrue(src2.draft)
        XCTAssertEqual(src2.leaves.count, 2)
        XCTAssertEqual(src2.leaves.reduce(Int64(0)) { $0 + $1.cents }, 300_000)
        XCTAssertEqual(src2.leaves.last?.name, "待分配")
        XCTAssertEqual(src2.leaves.last?.cents, 180_000)
        XCTAssertEqual(src2.leaves.last?.attention, true)

        // Over-allocated & wrong-account detection on inc-p
        let srcOver = try XCTUnwrap(treeDec.sources.first(where: { $0.id == "inc-p" }))
        XCTAssertEqual(srcOver.discrepancy, 50_000)
        XCTAssertTrue(srcOver.wrongAccount)

        // Longest-prefix legacy match on inc-p-extra
        let srcLong = try XCTUnwrap(treeDec.sources.first(where: { $0.id == "inc-p-extra" }))
        XCTAssertEqual(srcLong.leaves.map(\.id), ["row-dist-inc-p-extra-0"])
        XCTAssertEqual(srcLong.discrepancy, 0)
    }

    func testLoanOverviewSnapshotTotalsOverdueSortingAndEdgeCases() throws {
        // 1. Empty state
        let emptyDoc = LedgerDocument.empty()
        let emptySnap = LoanOverviewSnapshot(doc: emptyDoc, plan: nil, today: "2026-12-15")
        XCTAssertFalse(emptySnap.isLoading)
        XCTAssertTrue(emptySnap.activeItems.isEmpty)
        XCTAssertEqual(emptySnap.settledCount, 0)

        // 2. Loading state (loans exist, plan not yet computed)
        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "salary", name: "工资卡", tint: "#007aff", initialBalance: 20000)]
        let overdueLoan = Loan(id: "l-overdue", name: "车贷", principal: 240000, installment: 20500, apr: 480, term: 12, start: "2026-11", day: 10, account: "salary")
        let soonLoan = Loan(id: "l-soon", name: "免息分期", principal: 60000, installment: 10000, apr: 0, term: 6, start: "2026-11", day: 18, account: "salary")
        let settledLoan = Loan(id: "l-done", name: "已结清分期", principal: 20000, installment: 10000, apr: 0, term: 2, start: "2026-10", day: 5, account: "salary")
        let invalidPayoffLoan = Loan(
            id: "l-bad-payoff",
            name: "异常结清贷",
            principal: 100000,
            installment: 20000,
            apr: 360,
            term: 5,
            start: "2026-12",
            day: 25,
            account: "salary",
            payoff: LoanPayoffRecord(
                date: "2026-12-10",
                account: "salary",
                totalCents: 100000,
                principalCents: 100000,
                interestCents: 0,
                feeCents: 0,
                txId: "missing-tx-id",
                linkedExisting: false,
                settledAt: 1000,
                note: nil
            )
        )
        doc.plan.loans = [soonLoan, overdueLoan, settledLoan, invalidPayoffLoan]

        let loadingSnap = LoanOverviewSnapshot(doc: doc, plan: nil, today: "2026-12-15")
        XCTAssertTrue(loadingSnap.isLoading)

        // Mark l-done as fully paid (2/2), l-soon period 0 paid + add probable duplicate expense near 2026-12-18
        func paidTx(id: String, date: String, category: String, amount: Double, key: String) -> Transaction {
            var tx = Transaction(id: id, date: date, type: .expense, category: category, accountId: "salary", amount: amount)
            tx.paymentKey = key
            return tx
        }
        doc.transactions = [
            paidTx(id: "p-done-0", date: "2026-10-05", category: "还款", amount: 100, key: "l-done-0"),
            paidTx(id: "p-done-1", date: "2026-11-05", category: "还款", amount: 100, key: "l-done-1"),
            paidTx(id: "p-soon-0", date: "2026-11-18", category: "购物", amount: 100, key: "l-soon-0"),
            Transaction(id: "dup-soon-1", date: "2026-12-15", type: .expense, category: "购物", accountId: "salary", amount: 100, note: "疑似手动已记")
        ]

        let plan = try PlanEngine.run(doc, today: "2026-12-15")
        let snap = LoanOverviewSnapshot(doc: doc, plan: plan, today: "2026-12-15")
        XCTAssertFalse(snap.isLoading)
        XCTAssertEqual(snap.settledCount, 1)
        XCTAssertEqual(snap.activeItems.count, 3)

        // Sorting: overdue first -> earliest next due date -> largest remaining principal
        XCTAssertEqual(snap.activeItems.map(\.id), ["l-overdue", "l-soon", "l-bad-payoff"])

        let first = try XCTUnwrap(snap.activeItems.first)
        XCTAssertTrue(first.isOverdue)
        XCTAssertEqual(first.nextInstallment?.date, "2026-11-10")
        XCTAssertEqual(first.nextDaysDelta, -35)
        XCTAssertEqual(first.aprText, "年化 4.80%")
        // l-overdue has 2 overdue installments (2026-11-10 and 2026-12-10)
        XCTAssertEqual(snap.overdueCount, 2)
        XCTAssertGreaterThan(snap.overdueCents, 0)

        let second = snap.activeItems[1]
        XCTAssertFalse(second.isOverdue)
        XCTAssertTrue(second.isDueSoon)
        XCTAssertEqual(second.nextInstallment?.date, "2026-12-18")
        XCTAssertEqual(second.nextDaysDelta, 3)
        XCTAssertEqual(second.aprText, "免息")
        XCTAssertEqual(second.donePeriods, 1)
        XCTAssertEqual(second.totalPeriods, 6)
        XCTAssertEqual(second.remainingPeriods, 5)
        XCTAssertEqual(second.duplicateCount, 1)

        let third = snap.activeItems[2]
        XCTAssertTrue(third.invalidPayoff)
        XCTAssertEqual(snap.invalidPayoffCount, 1)

        XCTAssertEqual(snap.totalRemainingObligation, snap.totalRemainingPrincipal + snap.totalRemainingInterest)
        XCTAssertEqual(snap.totalDonePeriods, 1)
        XCTAssertEqual(snap.totalPeriods, 12 + 6 + 5)
        XCTAssertEqual(snap.latestPayoffDate, "2027-10-10")

        // 3. All-settled state
        var allDoneDoc = LedgerDocument.empty()
        allDoneDoc.accounts = [Account(id: "salary", name: "工资卡", tint: "#007aff")]
        allDoneDoc.plan.loans = [settledLoan]
        allDoneDoc.transactions = [
            paidTx(id: "p-done-0", date: "2026-10-05", category: "还款", amount: 100, key: "l-done-0"),
            paidTx(id: "p-done-1", date: "2026-11-05", category: "还款", amount: 100, key: "l-done-1")
        ]
        let allDonePlan = try PlanEngine.run(allDoneDoc, today: "2026-12-15")
        let allDoneSnap = LoanOverviewSnapshot(doc: allDoneDoc, plan: allDonePlan, today: "2026-12-15")
        XCTAssertTrue(allDoneSnap.activeItems.isEmpty)
        XCTAssertEqual(allDoneSnap.settledCount, 1)
    }

    @MainActor func testLedgerCacheInvalidationAndSettledCentsParity() throws {
        let state = AppState(userDefaults: UserDefaults(suiteName: "test.cache.\(UUID().uuidString)")!)
        state.isClockPinned = true
        state.today = "2026-12-15"
        state.selectedYear = 2026
        state.selectedMonth = 12
        state.syncPeriodToFilter()

        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "a", name: "工资卡", tint: "#007aff", initialBalance: 5000)]
        let exp = Transaction(id: "exp-1", date: "2026-12-10", type: .expense, category: "交通", accountId: "a", amount: 300, reimburseStatus: .pending)
        let ref1 = Transaction(id: "ref-1", date: "2026-12-12", type: .income, category: "报销入账", accountId: "a", amount: 120, refundForTxId: "exp-1", offsetExpenseCategory: "交通")
        let refMemo = Transaction(id: "ref-memo", date: "2026-12-13", type: .income, category: "报销入账", accountId: "a", amount: 50, include: false, refundForTxId: "exp-1", offsetExpenseCategory: "交通")
        let refPlan = Transaction(id: "ref-plan", date: "2026-12-14", type: .income, category: "报销入账", accountId: "a", amount: 40, refundForTxId: "exp-1", offsetExpenseCategory: "交通", isPendingPlanned: true)
        doc.transactions = [exp, ref1, refMemo, refPlan]
        state.document = doc

        // 1. O(1) settledCents parity with LedgerDocument.settledCents
        XCTAssertEqual(state.settledCents(for: "exp-1"), state.document.settledCents("exp-1"))
        XCTAssertEqual(state.settledCents(for: "exp-1"), 12000)
        XCTAssertEqual(state.settledCents(for: "missing"), 0)

        // 2. Overview cache bounded to 2 periods & invalidated on privacy toggle / planResult / doc mutation
        let mods: [HomeModuleID] = [.heroBalance, .allocationFlow, .loans]
        let ovDec = state.overview(mods)
        XCTAssertNotNil(ovDec.flow)
        XCTAssertNotNil(ovDec.loans)
        XCTAssertEqual(state.ledgerCache.home.count, 1)

        state.selectedMonth = 11
        _ = state.overview(mods)
        XCTAssertEqual(state.ledgerCache.home.count, 2)

        state.selectedMonth = 10
        _ = state.overview(mods)
        XCTAssertEqual(state.ledgerCache.home.count, 2) // bounded to 2

        state.hideAmounts = true
        let ovHidden = state.overview(mods)
        XCTAssertNil(ovHidden.flow)
        XCTAssertNil(ovHidden.loans)
        state.hideAmounts = false

        // 3. planResult didSet bumps planResultRevision automatically and invalidates overview loans
        let prevRev = state.planResultRevision
        state.planResult = try PlanEngine.run(state.document, today: state.today)
        XCTAssertNotEqual(state.planResultRevision, prevRev)

        // 4. Document mutation resets LedgerCache completely
        let cacheBefore = state.ledgerCache
        state.document.transactions.append(Transaction(id: "ref-2", date: "2026-12-15", type: .income, category: "报销入账", accountId: "a", amount: 80, refundForTxId: "exp-1", offsetExpenseCategory: "交通"))
        XCTAssertFalse(state.ledgerCache === cacheBefore)
        XCTAssertEqual(state.settledCents(for: "exp-1"), 20000)
        XCTAssertEqual(state.settledCents(for: "exp-1"), state.document.settledCents("exp-1"))
    }

    func testKeypadExpressionEngineHardenedValidation() {
        XCTAssertEqual(KeypadExpressionEngine.evaluate("12+34.50-6.25"), 40.25)
        XCTAssertEqual(KeypadExpressionEngine.evaluate("12＋34－6"), 40.0)
        XCTAssertEqual(KeypadExpressionEngine.evaluate("+18.5"), 18.5)
        XCTAssertEqual(KeypadExpressionEngine.evaluate("-12+30"), 18.0)
        XCTAssertTrue(KeypadExpressionEngine.hasOperator("12＋3"))
        XCTAssertTrue(KeypadExpressionEngine.hasOperator("12－3"))
        XCTAssertFalse(KeypadExpressionEngine.hasOperator("－12"))
        var capped = ""
        for _ in 0..<300 {
            capped = KeypadExpressionEngine.append("+", to: KeypadExpressionEngine.append("1", to: capped))
        }
        XCTAssertLessThanOrEqual(capped.utf8.count, 256)
        XCTAssertNil(KeypadExpressionEngine.evaluate("12++3"))
        XCTAssertNil(KeypadExpressionEngine.evaluate("7+-2"))
        XCTAssertNil(KeypadExpressionEngine.evaluate("7-+2"))
        XCTAssertNil(KeypadExpressionEngine.evaluate("0.123+1"))
        XCTAssertNil(KeypadExpressionEngine.evaluate("1000000000"))
        XCTAssertNil(KeypadExpressionEngine.evaluate(String(repeating: "1+", count: 140) + "1"))
        XCTAssertNil(KeypadExpressionEngine.evaluate(""))
        XCTAssertNil(KeypadExpressionEngine.evaluate("12+"))
    }

    func testHomeModuleLoansUpgradeInsertionAndNonResurrection() {
        // 1. Insert after .budgetAlert when present
        let withBudget = HomeModuleID.sanitize([.heroBalance, .budgetAlert, .recentTx])
        let budgetIdx = withBudget.firstIndex(of: .budgetAlert)!
        XCTAssertEqual(withBudget[budgetIdx + 1], .loans)

        // 2. Fallback after .allocationFlow when .budgetAlert absent
        let noBudget = HomeModuleID.sanitize([.heroBalance, .recentTx])
        let flowIdx = noBudget.firstIndex(of: .allocationFlow)!
        XCTAssertEqual(noBudget[flowIdx + 1], .loans)

        // 3. Auto-unhide once for upgrading user whose saved order didn't contain .loans
        let upgradedHidden = HomeModuleID.hiddenForUpgrade(order: [.heroBalance, .allocationFlow, .budgetAlert], hidden: [])
        XCTAssertFalse(upgradedHidden.contains(.loans))

        // 4. Never resurrect .loans if user explicitly hid it after upgrade
        let persistedHidden = HomeModuleID.hiddenForUpgrade(order: HomeModuleID.defaultOrder, hidden: [.loans, .netWorth])
        XCTAssertTrue(persistedHidden.contains(.loans))
        XCTAssertTrue(persistedHidden.contains(.netWorth))
    }

    func testLoanOverviewSnapshotPrincipalCalibrationZeroTermAndCurrentMonthDue() throws {
        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "salary", name: "工资卡", tint: "#007aff", initialBalance: 50000)]

        // 1. Downward principal calibration: orig 100,000, period 0 paid 20,000, period 1 calibrated down to 50,000
        let downLoan = Loan(
            id: "l-down",
            name: "下调校准贷",
            principal: 100_000,
            installment: 20_000,
            apr: 0,
            term: 5,
            start: "2026-11",
            day: 20,
            account: "salary",
            principalAdjustmentCents: 50_000,
            principalAdjustmentIndex: 1,
            principalAdjustmentReason: "部分提前还本"
        )
        // 2. Upward principal calibration: orig 100,000, period 0 paid 20,000, period 1 calibrated up to 90,000
        let upLoan = Loan(
            id: "l-up",
            name: "上调校准贷",
            principal: 100_000,
            installment: 20_000,
            apr: 0,
            term: 5,
            start: "2026-11",
            day: 22,
            account: "salary",
            principalAdjustmentCents: 90_000,
            principalAdjustmentIndex: 1,
            principalAdjustmentReason: "展期校准"
        )
        // 3. Zero-term malformed loan must be skipped cleanly from activeItems & monthlyPaymentTotal
        let zeroTermLoan = Loan(
            id: "l-zero",
            name: "空期数贷",
            principal: 50_000,
            installment: 10_000,
            apr: 0,
            term: 0,
            start: "2026-12",
            day: 15,
            account: "salary"
        )
        doc.plan.loans = [downLoan, upLoan, zeroTermLoan]

        var pDown = Transaction(id: "tx-down-0", date: "2026-11-20", type: .expense, category: "还款", accountId: "salary", amount: 200)
        pDown.paymentKey = "l-down-0"
        var pUp = Transaction(id: "tx-up-0", date: "2026-11-22", type: .expense, category: "还款", accountId: "salary", amount: 200)
        pUp.paymentKey = "l-up-0"
        doc.transactions = [pDown, pUp]

        let plan = try PlanEngine.run(doc, today: "2026-12-15")
        let snap = LoanOverviewSnapshot(doc: doc, plan: plan, today: "2026-12-15")

        // zero-term loan skipped
        XCTAssertEqual(snap.activeItems.count, 2)
        XCTAssertNil(snap.activeItems.first(where: { $0.id == "l-zero" }))

        let downItem = try XCTUnwrap(snap.activeItems.first(where: { $0.id == "l-down" }))
        XCTAssertEqual(downItem.paidPrincipal, 20_000)
        XCTAssertEqual(downItem.remainingPrincipal, 50_000)
        XCTAssertEqual(downItem.principalProgress, 20_000.0 / 70_000.0, accuracy: 0.0001)

        let upItem = try XCTUnwrap(snap.activeItems.first(where: { $0.id == "l-up" }))
        XCTAssertEqual(upItem.paidPrincipal, 20_000)
        XCTAssertEqual(upItem.remainingPrincipal, 90_000)
        XCTAssertEqual(upItem.principalProgress, 20_000.0 / 110_000.0, accuracy: 0.0001)

        // Portfolio totals & overallPrincipalProgress
        XCTAssertEqual(snap.totalPaidPrincipal, 40_000)
        XCTAssertEqual(snap.totalRemainingPrincipal, 140_000)
        XCTAssertEqual(snap.overallPrincipalProgress, 40_000.0 / 180_000.0, accuracy: 0.0001)

        // Current month due counts/cents (2026-12-20 and 2026-12-22, each 20,000)
        XCTAssertEqual(snap.currentMonthDueCount, 2)
        XCTAssertEqual(snap.currentMonthDueCents, 40_000)
        XCTAssertEqual(snap.monthlyPaymentTotal, 40_000)
    }

    func testIncomeTreeIgnoresEmptyIncomeID() throws {
        var doc = LedgerDocument.empty()
        doc.accounts = [
            Account(id: "a", name: "工资卡", tint: "#007aff"),
            Account(id: "b", name: "储蓄卡", tint: "#34c759")
        ]
        let inc = Transaction(id: "inc-1", date: "2026-12-15", type: .income, category: "工资", accountId: "a", amount: 5000)
        doc.transactions = [inc]

        // Empty incomeID on an independent row must be treated as independent (NOT silently dropped!)
        var emptyIndep = Allocation(id: "manual-empty-id", date: "2026-12-15", source: "补录", fromAccountId: "a", toAccountId: "b", amount: 1000)
        emptyIndep.incomeID = ""

        // Empty incomeID on a legacy `dist-` row must still fall back to longest prefix match
        var emptyLegacy = Allocation(id: "dist-inc-1-0", date: "2026-12-15", source: "工资", fromAccountId: "a", toAccountId: "b", amount: 2000)
        emptyLegacy.incomeID = ""

        doc.allocations = [emptyIndep, emptyLegacy]

        let tree = IncomeTree(doc: doc, year: 2026, month: 12, today: "2026-12-15")
        XCTAssertEqual(tree.independent.map(\.id), ["manual-empty-id"])
        let src = try XCTUnwrap(tree.sources.first(where: { $0.id == "inc-1" }))
        XCTAssertEqual(src.leaves.first?.id, "row-dist-inc-1-0")
        XCTAssertEqual(src.leaves.last?.name, "待分配")
        XCTAssertEqual(src.leaves.last?.cents, 300_000)
    }
}

// MARK: - Account totals shared with the Mac income tree
extension RegressionTests {
    private func ledger() -> LedgerDocument {
        var doc = LedgerDocument.empty()
        doc.accounts = [
            Account(id: "A", name: "工资卡", tint: "#3476E4"),
            Account(id: "B", name: "生活卡", tint: "#21ABA4"),
            Account(id: "C", name: "储蓄卡", tint: "#8951CA")
        ]
        func income(_ id: String, _ date: String, _ name: String, _ note: String, _ splits: [(String, Double, String)]) {
            let sum = splits.reduce(Int64(0)) { $0 + MoneyMath.toCents($1.1) }
            let tx = Transaction(id: id, date: date, type: .income, category: name, accountId: "A", amount: MoneyMath.fromCents(sum), note: note)
            doc.transactions.append(tx)
            for (i, s) in splits.enumerated() {
                var row = Allocation(id: "\(id)-\(i)", date: date, source: name, fromAccountId: "A",
                                     toAccountId: s.0, amount: s.1, note: s.2)
                row.incomeID = id
                doc.allocations.append(row)
            }
        }
        income("one", "2026-12-20", "工资", "十二月工资", [("A",5000,"月供预留"),("B",3000,"日常开销"),("C",2000,"定期储蓄")])
        income("two", "2026-12-18", "绩效", "项目奖金", [("A",800.06,"备用金"),("C",1200.07,"旅行基金")])
        income("three", "2026-12-12", "其他收入", "兼职", [("B",500.12,"聚餐"),("C",999.88,"应急储备")])
        var booked = Transaction(id:"payment",date:"2026-12-21",type:.transfer,category:"转账",accountId:"A",toAccountId:"B",amount:3000)
        booked.sourceAllocation = "one-1"
        doc.transactions.append(booked)
        var partial = Transaction(id:"partial",date:"2026-12-20",type:.transfer,category:"转账",accountId:"A",toAccountId:"C",amount:700.02)
        partial.sourceAllocation = "two-1"
        doc.transactions.append(partial)
        return doc
    }

    private func tree(_ doc: LedgerDocument, month: Int = 12) -> IncomeTree {
        IncomeTree(doc: doc, year: 2026, month: month, today: "2026-12-31")
    }
    private func check(_ t: IncomeTree, file: StaticString = #filePath, line: UInt = #line) {
        let d = t.distribution
        XCTAssertEqual(t.total, d.allocated + d.unassigned + d.draft + d.review, file: file, line: line)
        XCTAssertEqual(d.allocated, d.destinations.reduce(Int64(0)) { $0 + $1.branch.total }, file: file, line: line)
        for account in d.destinations {
            XCTAssertEqual(account.entries.reduce(Int64(0)) { $0 + $1.cents }, account.branch.total, file: file, line: line)
            XCTAssertEqual(account.sourceCount, Set(account.entries.map(\.source)).count, file: file, line: line)
            for item in account.entries {
                let leaf = t.sources[item.source].leaves[item.leaf]
                XCTAssertEqual(leaf.destinationID, account.id, file: file, line: line)
                XCTAssertEqual(leaf.cents, item.cents, file: file, line: line)
            }
        }
    }

    func testSharedDestinationsAndSettlement() throws {
        let t = tree(ledger())
        check(t)
        XCTAssertEqual(t.total, 1_350_013)
        XCTAssertEqual(t.distribution.destinations.map(\.id), ["A","C","B"])
        XCTAssertEqual(t.distribution.destinations.map(\.branch.total), [580006,419995,350012])
        XCTAssertEqual(t.distribution.destinations.map(\.sourceCount), [2,3,2])
        let b = try XCTUnwrap(t.distribution.destinations.first { $0.id == "B" })
        XCTAssertEqual(b.branch.booked,300000)
        XCTAssertEqual(b.branch.outstanding,50012)
        let c = try XCTUnwrap(t.distribution.destinations.first { $0.id == "C" })
        XCTAssertEqual(c.branch.booked,70002)
        XCTAssertEqual(c.branch.outstanding,349993)
        XCTAssertEqual(t.distribution.destinations.first?.branch.retained,580006)
    }

    func testDistinctAccountsAndRepeatedPurpose() throws {
        var doc = ledger()
        doc.accounts[1].name = "储蓄卡"; doc.accounts[1].tail = "1188"
        doc.accounts[2].tail = "2266"; doc.accounts[2].archived = true
        var extra = doc.allocations[2]
        extra.id = "extra"; extra.amount = 123.09; extra.note = "分项"
        doc.allocations[2].amount = 1876.91
        doc.allocations.append(extra)
        let t = tree(doc)
        check(t)
        XCTAssertEqual(t.distribution.destinations.map(\.branch.name), ["工资卡","储蓄卡 · 2266","储蓄卡 · 1188"])
        let c = try XCTUnwrap(t.distribution.destinations.first { $0.id == "C" })
        XCTAssertEqual(c.sourceCount,3)
        XCTAssertEqual(c.entries.count,4)
        XCTAssertEqual(c.branch.total,419995)
    }

    func testUnassignedDraftAndIndependentExcluded() {
        var doc = ledger()
        doc.allocations.removeAll { $0.incomeID == "three" }
        for i in doc.allocations.indices where doc.allocations[i].incomeID == "two" { doc.allocations[i].draft = true }
        doc.allocations.append(Allocation(date:"2026-12-01",source:"历史",fromAccountId:"A",toAccountId:"B",amount:8000))
        let t = tree(doc)
        check(t)
        XCTAssertEqual(t.independent.count,1)
        XCTAssertEqual(t.distribution.draft,200013)
        XCTAssertEqual(t.distribution.unassigned,150000)
        XCTAssertEqual(t.distribution.allocated,1000000)
        doc.allocations.removeAll()
        let empty = tree(doc)
        check(empty)
        XCTAssertTrue(empty.distribution.destinations.isEmpty)
        XCTAssertEqual(empty.distribution.unassigned,empty.total)
    }

    func testReviewDoesNotConsumeOtherIncomes() {
        for index in 0...3 {
            var doc = ledger()
            switch index {
            case 0: doc.allocations[0].amount += 0.01
            case 1: doc.allocations[0].fromAccountId = "B"
            case 2: doc.allocations[0].toAccountId = "deleted"
            default: doc.allocations[0].amount = -1
            }
            let t = tree(doc)
            check(t)
            XCTAssertEqual(t.distribution.allocated,350013)
            XCTAssertEqual(t.distribution.review,1000000)
        }
        var doc = ledger()
        doc.transactions[3].toAccountId = "C"
        let t = tree(doc)
        check(t)
        XCTAssertEqual(t.distribution.allocated,t.total)
        XCTAssertEqual(t.distribution.destinations.first { $0.id == "B" }?.branch.review,300000)
    }

    func testCrossMonthAndLegacyLinks() {
        var doc = ledger()
        doc.transactions[0].date = "2026-11-30"
        doc.allocations[2].incomeID = ""
        doc.allocations[2].id = "dist-one-42"
        for m in [0,11,12] { check(tree(doc,month:m)) }
        XCTAssertEqual(tree(doc,month:11).distribution.allocated,1000000)
        XCTAssertEqual(tree(doc,month:12).distribution.allocated,350013)
        XCTAssertEqual(tree(doc,month:0).distribution.allocated,1350013)
        XCTAssertEqual(tree(doc,month:10).distribution.allocated,0)
    }

    @MainActor func testFullPeriodAggregationSurvivesPagingAndEdits() throws {
        let domain = "account.tests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName:domain))
        defer { prefs.removePersistentDomain(forName:domain) }
        let state = AppState(userDefaults:prefs)
        state.isClockPinned=true; state.today="2026-12-30"; state.selectedYear=2026; state.selectedMonth=12
        var doc = ledger()
        for i in 1...61 {
            var tx = doc.transactions[0]
            tx.id = "add-\(i)"; tx.amount=0.01
            doc.transactions.append(tx)
            var row = doc.allocations[0]
            row.id = "row-\(i)"; row.incomeID=tx.id; row.amount=0.01
            doc.allocations.append(row)
        }
        state.document = doc
        let before = state.incomeTree
        check(before)
        XCTAssertEqual(before.sources.count,64)
        XCTAssertEqual(before.distribution.destinations.first?.branch.total,580067)
        state.document.allocations.removeLast()
        XCTAssertEqual(state.incomeTree.distribution.unassigned,1)
        XCTAssertEqual(state.incomeTree.distribution.allocated,1350073)
        state.selectedMonth=11
        XCTAssertTrue(state.incomeTree.distribution.destinations.isEmpty)
        state.selectedMonth=12
        state.document = .empty()
        XCTAssertTrue(state.incomeTree.distribution.destinations.isEmpty)
    }



    func testMobileFlowScalesAndKeepsEveryAccountInReach() {
        for (screen, columns) in [(320, 2), (375, 3), (390, 3), (430, 3), (440, 3), (768, 6)] {
            let available = CGFloat(screen - 56)
            let layout = MobileFlowLayout(width: available, minimum: 96)
            XCTAssertEqual(layout.columns, columns)
            for n in [0, 1, 2, 3, 5, 6, 17] {
                let pages = layout.pages(n)
                XCTAssertEqual(pages.flatMap(Array.init), Array(0..<n))
                for indices in pages {
                    let left = layout.center(0, of: indices.count, in: available)
                    let right = layout.center(indices.count - 1, of: indices.count, in: available)
                    XCTAssertGreaterThanOrEqual(left, layout.cardWidth / 2 - 0.001)
                    XCTAssertEqual(available - left, right, accuracy: 0.001)
                    XCTAssertGreaterThanOrEqual(layout.cardWidth, 96)
                }
            }
        }
        XCTAssertEqual(MobileFlowLayout(width: 319, minimum: 138).columns, 2)
        XCTAssertEqual(MobileFlowLayout(width: 319, minimum: 178).columns, 1)
    }

    func testMobileFiveDestinationsAcrossPages() {
        var doc = ledger()
        for (name, cents) in [("D", 1000.01), ("E", 1000.02)] {
            doc.accounts.append(Account(id: name, name: name))
            var row = doc.allocations[0]
            doc.allocations[0].amount -= cents
            row.id = "extra-" + name
            row.toAccountId = name
            row.amount = cents
            doc.allocations.append(row)
        }
        let flow = tree(doc)
        check(flow)
        XCTAssertEqual(flow.distribution.allocated, 1350013)
        XCTAssertEqual(flow.distribution.destinations.count, 5)
        XCTAssertEqual(flow.sources.first?.leaves.count, 5)
        let grid = MobileFlowLayout(width: 319, minimum: 96)
        XCTAssertEqual(grid.pages(flow.distribution.destinations.count), [0..<3, 3..<5])
    }

    func testPhoneOrdersConnectionsWithoutChangingEditsOrTotals() throws {
        let flow = tree(ledger())
        let grid = MobileFlowLayout(width: 319, minimum: 96)
        let source = try XCTUnwrap(flow.sources.first)
        let ordered = grid.ordered(source.leaves, accounts: flow.distribution.destinations)
        XCTAssertEqual(ordered.compactMap(\.destinationID), ["A","C","B"])
        XCTAssertEqual(source.leaves.compactMap(\.destinationID), ["A","B","C"])
        XCTAssertEqual(ordered.map(\.cents), [500000,200000,300000])
        check(flow)
    }
}
