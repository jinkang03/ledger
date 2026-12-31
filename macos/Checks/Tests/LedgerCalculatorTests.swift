import XCTest
@testable import LedgerMac

final class LedgerCalculatorTests: XCTestCase {

    func testEmptyDocumentStartsCleanWithoutPersonalData() {
        let doc = LedgerDocument.empty()
        XCTAssertTrue(doc.accounts.isEmpty)
        XCTAssertTrue(doc.transactions.isEmpty)
        XCTAssertTrue(doc.allocations.isEmpty)
        XCTAssertTrue(doc.goals.isEmpty)
        XCTAssertEqual(LedgerCalculator.netWorth(in: doc), 0)
    }

    func testTransferUpdatesAccountBalancesWithoutInflatingIncomeOrExpense() {
        var doc = LedgerDocument.empty()
        doc.accounts = [
            Account(id: "salary", name: "工资卡", initialBalance: 1000),
            Account(id: "save", name: "储蓄卡", initialBalance: 500)
        ]
        doc.transactions = [
            Transaction(id: "t1", date: "2026-05-01", type: .income, category: "工资", accountId: "salary", amount: 5000),
            Transaction(id: "t2", date: "2026-05-02", type: .expense, category: "餐饮", accountId: "salary", amount: 200),
            Transaction(id: "t3", date: "2026-05-03", type: .transfer, category: "账户转账", accountId: "salary", toAccountId: "save", amount: 2000)
        ]

        XCTAssertEqual(LedgerCalculator.accountBalance(for: "salary", in: doc), 3800)
        XCTAssertEqual(LedgerCalculator.accountBalance(for: "save", in: doc), 2500)
        XCTAssertEqual(LedgerCalculator.netWorth(in: doc), 6300)

        let summary = LedgerCalculator.periodSummary(year: 2026, month: 5, in: doc)
        XCTAssertEqual(summary.income, 5000)
        XCTAssertEqual(summary.expense, 200)
        XCTAssertEqual(summary.balance, 4800)
        XCTAssertEqual(summary.transferVolume, 2000)
        XCTAssertEqual(summary.savingsRate ?? 0, 96.0, accuracy: 0.01)
    }

    func testCrossYearMoMInJanuaryAndHidePing() {
        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "a1", name: "主卡")]
        doc.settings.hidePing = true
        doc.transactions = [
            Transaction(id: "t1", date: "2025-12-10", type: .income, category: "工资", accountId: "a1", amount: 4000),
            Transaction(id: "t2", date: "2025-12-15", type: .expense, category: "日常", accountId: "a1", amount: 1000),
            Transaction(id: "t3", date: "2026-01-10", type: .income, category: "工资", accountId: "a1", amount: 5000),
            Transaction(id: "t4", date: "2026-01-12", type: .expense, category: "日常", accountId: "a1", amount: 500),
            Transaction(id: "t5", date: "2026-01-13", type: .expense, category: "平帐", accountId: "a1", amount: 3000)
        ]

        // hidePing excludes 平帐 from monthly stats, but keeps real account balance accurate.
        let jan = LedgerCalculator.periodSummary(year: 2026, month: 1, in: doc)
        XCTAssertEqual(jan.income, 5000)
        XCTAssertEqual(jan.expense, 500)
        XCTAssertEqual(jan.incomeDelta?.text, "+25.0%")
        XCTAssertEqual(jan.incomeDelta?.isFavorable, true)
        XCTAssertEqual(jan.expenseDelta?.text, "-50.0%")
        XCTAssertEqual(jan.expenseDelta?.isFavorable, true)

        // Real account balance still includes 平帐: (4000 - 1000) + (5000 - 500 - 3000) = 4500.
        XCTAssertEqual(LedgerCalculator.accountBalance(for: "a1", in: doc), 4500)
    }

    func testLegacyNumericSortAndFilteredTotals() {
        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "a1", name: "生活卡")]
        doc.transactions = [
            Transaction(id: "tx9", date: "2026-09-01", type: .expense, category: "餐饮", accountId: "a1", amount: 10.1, note: "午饭", createdAt: nil),
            Transaction(id: "tx12", date: "2026-09-01", type: .expense, category: "餐饮", accountId: "a1", amount: 20.2, note: "晚饭", createdAt: nil),
            Transaction(id: "tx13", date: "2026-09-02", type: .income, category: "奖金", accountId: "a1", amount: 100.3, note: "午饭补贴", createdAt: nil)
        ]

        let res = LedgerCalculator.filteredLedger(doc: doc, filter: LedgerFilter(year: 2026, month: 9, query: "饭"))
        XCTAssertEqual(res.count, 3)
        XCTAssertEqual(res.totalIncome, 100.3)
        XCTAssertEqual(res.totalExpense, 30.3)
        XCTAssertEqual(res.net, 70.0)
        // On 2026-09-01, tx12 should come before tx9.
        let sept1 = res.groups.first(where: { $0.date == "2026-09-01" })
        XCTAssertEqual(sept1?.items.map(\.id), ["tx12", "tx9"])
    }

    func testBudgetDailyAllowance() {
        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "a1", name: "卡")]
        doc.expenseCategories = [ExpenseCategory(name: "生活", budget: 1000)]
        doc.transactions = [
            Transaction(id: "t1", date: "2026-06-10", type: .expense, category: "生活", accountId: "a1", amount: 400)
        ]
        let now = LedgerDate.date(from: "2026-06-21")! // June has 30 days -> 10 days left (21..30)
        let overview = LedgerCalculator.budgetOverview(year: 2026, month: 6, in: doc, now: now)
        XCTAssertEqual(overview.totalBudget, 1000)
        XCTAssertEqual(overview.totalSpent, 400)
        XCTAssertEqual(overview.remaining, 600)
        XCTAssertEqual(overview.daysRemaining, 10)
        XCTAssertEqual(overview.dailyAllowance, 60)
    }

    func testMoneyCentsPrecisionAvoidsFloatDrift() {
        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "a1", name: "卡")]
        doc.transactions = [
            Transaction(id: "t1", date: "2026-08-01", type: .expense, category: "日常", accountId: "a1", amount: 0.1),
            Transaction(id: "t2", date: "2026-08-01", type: .expense, category: "日常", accountId: "a1", amount: 0.2)
        ]
        let summary = LedgerCalculator.periodSummary(year: 2026, month: 8, in: doc)
        XCTAssertEqual(summary.expense, 0.3)
    }

    func testRefundAndReimbursementOffsetMath() {
        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "a1", name: "生活卡", initialBalance: 1000)]
        doc.expenseCategories = [ExpenseCategory(name: "购物", budget: 500)]
        doc.transactions = [
            Transaction(id: "e1", date: "2026-10-05", type: .expense, category: "购物", accountId: "a1", amount: 300, reimburseStatus: .reimbursed, reimbursedAmount: 100),
            Transaction(id: "r1", date: "2026-10-08", type: .income, category: "退款", accountId: "a1", amount: 100, refundForTxId: "e1", offsetExpenseCategory: "购物")
        ]
        // Real bank balance: 1000 - 300 + 100 = 800
        XCTAssertEqual(LedgerCalculator.accountBalance(for: "a1", in: doc), 800)
        // Stats: income stays 0, net expense is 200 (not 300 expense + 100 fake income!)
        let summary = LedgerCalculator.periodSummary(year: 2026, month: 10, in: doc)
        XCTAssertEqual(summary.income, 0)
        XCTAssertEqual(summary.expense, 200)
        XCTAssertEqual(summary.balance, -200)
        // Category breakdown & budget both reflect 200 net shopping expense
        let slices = LedgerCalculator.categoryBreakdown(rows: summary.countedTransactions, type: .expense)
        XCTAssertEqual(slices.first?.name, "购物")
        XCTAssertEqual(slices.first?.amount, 200)
        let budget = LedgerCalculator.budgetOverview(year: 2026, month: 10, in: doc)
        XCTAssertEqual(budget.totalSpent, 200)
        XCTAssertEqual(budget.remaining, 300)
    }

    func testIndependentMonthlyTotalBudgetAndCreditCardInfo() {
        var doc = LedgerDocument.empty()
        let cc = Account(id: "cc1", name: "招行信用卡", initialBalance: 0, kind: .credit, creditLimit: 20000, statementDay: 5, dueDay: 25)
        doc.accounts = [cc]
        doc.settings.monthlyTotalBudget = 3000
        doc.transactions = [
            Transaction(id: "t1", date: "2026-06-10", type: .expense, category: "餐饮", accountId: "cc1", amount: 1200)
        ]
        let now = LedgerDate.date(from: "2026-06-21")!
        let budget = LedgerCalculator.budgetOverview(year: 2026, month: 6, in: doc, now: now)
        XCTAssertTrue(budget.usesCustomTotalBudget)
        XCTAssertEqual(budget.totalBudget, 3000)
        XCTAssertEqual(budget.remaining, 1800)
        XCTAssertEqual(budget.dailyAllowance, 180)

        let ccInfo = LedgerCalculator.creditCardInfo(for: cc, in: doc, now: now)
        XCTAssertEqual(ccInfo?.usedAmount, 1200)
        XCTAssertEqual(ccInfo?.availableCredit, 18800)
        XCTAssertEqual(ccInfo?.daysUntilDue, 4) // June 21 -> June 25 = 4 days
    }

    func testMultiSortOrders() {
        var doc = LedgerDocument.empty()
        doc.accounts = [Account(id: "a1", name: "卡")]
        doc.transactions = [
            Transaction(id: "t1", date: "2026-09-01", type: .expense, category: "餐饮", accountId: "a1", amount: 50),
            Transaction(id: "t2", date: "2026-09-03", type: .expense, category: "购物", accountId: "a1", amount: 500),
            Transaction(id: "t3", date: "2026-09-02", type: .expense, category: "交通", accountId: "a1", amount: 12)
        ]
        let byAmtDesc = LedgerCalculator.filteredLedger(doc: doc, filter: LedgerFilter(year: 2026, month: 9, sortOrder: .amountDesc))
        XCTAssertEqual(byAmtDesc.transactions.map(\.id), ["t2", "t1", "t3"])
        let byAmtAsc = LedgerCalculator.filteredLedger(doc: doc, filter: LedgerFilter(year: 2026, month: 9, sortOrder: .amountAsc))
        XCTAssertEqual(byAmtAsc.transactions.map(\.id), ["t3", "t1", "t2"])
        let byDateAsc = LedgerCalculator.filteredLedger(doc: doc, filter: LedgerFilter(year: 2026, month: 9, sortOrder: .dateAsc))
        XCTAssertEqual(byDateAsc.transactions.map(\.id), ["t1", "t3", "t2"])
    }
}
