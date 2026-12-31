import AppKit
import SwiftUI
import XCTest
@testable import LedgerMac

final class WindowRegressionTests: XCTestCase {
    private func sample() throws -> LedgerDocument {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("mac23.json")
        var doc = try JSONDecoder().decode(LedgerDocument.self, from: Data(contentsOf: file))
        let original = try XCTUnwrap(doc.transactions.first)
        let rows = [("salary",5000.0,"原卡留存"),("daily",3000.0,"本月生活费"),("saving",2000.0,"旅行基金")].map { id, amount, purpose in
            Allocation(date: original.date, source: original.category, fromAccountId:"salary", toAccountId:id, amount:amount, note:purpose)
        }
        XCTAssertNil(doc.replaceSplit(income: original, previous: [], rows: rows, draft: false, today:"2026-12-30"))
        for (key, category, note, amount) in [("bonus","奖金","项目年奖",3800.0),("salary2","工资","十二月绩效",2800.4)] {
            let tx = Transaction(id:key,date:"2026-12-10",type:.income,category:category,accountId:"salary",amount:amount,note:note)
            doc.transactions.append(tx)
            let plan = Allocation(date:tx.date,source:category,fromAccountId:"salary",toAccountId:"saving",amount:amount,note:"应急储备")
            XCTAssertNil(doc.replaceSplit(income:tx,previous:[],rows:[plan],draft:false,today:"2026-12-30"))
        }
        return doc
    }

    func testIncomeConservationAndMatching() throws {
        var doc = try sample()
        doc.allocations.append(Allocation(date:"2026-12-11",source:"旧计划",fromAccountId:"salary",toAccountId:"daily",amount:1500))
        var tx = Transaction(date:"2026-12-20",type:.transfer,category:"转账",accountId:"salary",amount:800)
        tx.toAccountId="daily"
        tx.sourceAllocation=doc.allocations[1].id
        doc.transactions.append(tx)
        for i in 0..<5 {
            var excluded = Transaction(date:i == 0 ? "2026-12-31" : "2026-12-11",type:.income,category:"忽略",accountId:"salary",amount:100)
            if i == 1 { excluded.isPendingPlanned=true }
            if i == 2 { excluded.include=false }
            if i == 3 { excluded.balanceOnly=true }
            if i == 4 { excluded.offsetExpenseCategory="生活"; excluded.refundForTxId="tx-daily" }
            doc.transactions.append(excluded)
        }
        func tree() -> IncomeTree { IncomeTree(doc:doc,year:2026,month:12,today:"2026-12-30") }
        let model = tree()
        XCTAssertEqual(model.total,1660040)
        XCTAssertEqual(model.independent.count,1)
        XCTAssertEqual(model.sources.count,3)
        XCTAssertEqual(model.sources.filter { $0.tx.category == "工资" }.count,2)
        XCTAssertEqual(model.sources.flatMap(\.leaves).reduce(Int64(0)) { $0 + $1.cents },model.total)
        let salary = try XCTUnwrap(model.sources.first { $0.id == "tx-salary" })
        XCTAssertEqual(salary.leaves.map(\.name), ["工资卡","生活卡","储蓄卡"])
        XCTAssertEqual(salary.leaves[1].note, "本月生活费")
        XCTAssertTrue(salary.leaves[1].status.contains("2,200"))
        doc.allocations[0].draft=true
        doc.allocations[0].amount=4800.25
        XCTAssertTrue(tree().sources[0].draft)
        XCTAssertEqual(tree().sources[0].leaves.last?.cents,19975)
        doc.allocations[0].amount=5400
        XCTAssertEqual(tree().sources[0].discrepancy,40000)
        XCTAssertEqual(tree().total,1660040)
    }

    @MainActor func testCacheInvalidation() throws {
        let domain = "test.cache." + UUID().uuidString
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ledger-cache-test-" + UUID().uuidString)
        let prefs = try XCTUnwrap(UserDefaults(suiteName:domain))
        defer { prefs.removePersistentDomain(forName:domain); try? FileManager.default.removeItem(at: dir) }
        let state = AppState(store: LedgerStore(baseDirectory: dir), booksRootDirectory: dir, userDefaults: prefs)
        state.isLoaded = true
        state.isClockPinned=true; state.today="2026-12-30"
        state.selectedYear=2026; state.selectedMonth=12; state.syncPeriodToFilter()
        state.document=try sample()
        state.document.plan.loans = [
            Loan(id: "cache-loan", name: "缓存测试分期", principal: 600000, installment: 100000, apr: 0, term: 6, start: "2026-12", day: 28, account: "daily")
        ]
        state.planResult = try PlanEngine.run(state.document, today: state.today)
        let visible: [HomeModuleID] = [.heroBalance,.allocationFlow,.loans,.agenda,.recentTx]
        let income = state.overview(visible).summary.income
        let worth = state.desktopSummary.netWorth
        let count = state.desktopLedger.count
        XCTAssertEqual(state.incomeTree.total,1660040)
        XCTAssertEqual(state.overview(visible).loans?.activeItems.count, 1)
        XCTAssertEqual(state.overview(visible).loans?.totalRemainingPrincipal, 600000)
        state.planResult = nil
        XCTAssertTrue(state.overview(visible).loans?.isLoading == true)
        state.planResult = try PlanEngine.run(state.document, today: state.today)
        XCTAssertEqual(state.overview(visible).loans?.isLoading, false)

        // End-to-end upsertLoan -> confirmLoanInstallment -> deleteLoan cache refresh
        let addedLoan = Loan(id: "cache-loan-2", name: "新增分期", principal: 300000, installment: 100000, apr: 0, term: 3, start: "2026-12", day: 20, account: "daily")
        state.upsertLoan(addedLoan)
        state.planResult = try PlanEngine.run(state.document, today: state.today)
        XCTAssertEqual(state.overview(visible).loans?.activeItems.count, 2)
        XCTAssertEqual(state.overview(visible).loans?.totalRemainingPrincipal, 900000)

        XCTAssertTrue(state.confirmLoanInstallment(loanId: "cache-loan-2", installmentId: "cache-loan-2-0"))
        state.planResult = try PlanEngine.run(state.document, today: state.today)
        XCTAssertEqual(state.overview(visible).loans?.totalRemainingPrincipal, 800000)
        XCTAssertEqual(state.overview(visible).loans?.totalPaidPrincipal, 100000)

        state.deleteLoan(id: "cache-loan-2")
        state.planResult = try PlanEngine.run(state.document, today: state.today)
        XCTAssertEqual(state.overview(visible).loans?.activeItems.count, 1)
        XCTAssertEqual(state.overview(visible).loans?.totalRemainingPrincipal, 600000)

        state.document.transactions[0].amount += 200
        XCTAssertEqual(state.desktopSummary.netWorth,worth+200-1000,accuracy:0.01)
        XCTAssertEqual(state.overview(visible).summary.income,income+200,accuracy:0.01)
        XCTAssertEqual(state.incomeTree.total,1680040)
        state.ledgerFilter.category="交通"
        XCTAssertLessThan(state.desktopLedger.count,count)
        state.hideAmounts=true
        let hiddenOverview = state.overview(visible)
        XCTAssertNil(hiddenOverview.flow)
        XCTAssertNil(hiddenOverview.loans)
        XCTAssertTrue(hiddenOverview.recent.isEmpty)
        XCTAssertTrue(hiddenOverview.agenda.isEmpty)
        XCTAssertTrue(hiddenOverview.posted.isEmpty)
        state.today="2026-12-01"
        XCTAssertEqual(state.incomeTree.total,0)
        XCTAssertEqual(state.overview(visible).summary.income,0)
        for m in 1...12 { state.selectedMonth=m; _ = state.overview(visible) }
        XCTAssertLessThanOrEqual(state.desktopCache.home.count,2)
        state.document = .empty()
        XCTAssertEqual(state.desktopCache.home.count,0)
        XCTAssertEqual(state.desktopSummary.netWorth,0)
    }

    @MainActor func testNativeArrowsAndYearRollover() async throws {
        _ = NSApplication.shared
        let domain = "test.period." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName:domain))
        defer { prefs.removePersistentDomain(forName:domain) }
        let state = AppState(userDefaults:prefs)
        state.selectedYear=2026; state.selectedMonth=12
        let bar = MacPeriodPickerBar(state:state,year:2026,month:12,today:"2026-12-30",years:[2026,2025])
        let control = PeriodControl(frame:NSRect(x:0,y:0,width:236,height:32))
        control.update(bar)
        for identifier in ["period.next","period.previous"] {
            let arrow = try XCTUnwrap(control.subviews.first { $0.identifier?.rawValue == identifier } as? NSButton)
            XCTAssertFalse(arrow.mouseDownCanMoveWindow)
            for dx in [3.0,18,33] {
                for dy in [3.0,16,29] {
                    XCTAssertTrue(control.hitTest(.init(x:arrow.frame.minX+dx,y:dy)) === arrow)
                }
            }
            arrow.performClick(nil)
            XCTAssertEqual(state.selectedMonth,identifier == "period.next" ? 1 : 12)
            XCTAssertEqual(state.ledgerFilter.year,identifier == "period.next" ? 2027 : 2026)
        }
        state.selectedMonth=0
        (control.subviews.first { $0.identifier?.rawValue == "period.previous" } as? NSButton)?.performClick(nil)
        XCTAssertEqual(state.ledgerFilter.year,2025)
        XCTAssertEqual(state.ledgerFilter.month,0)
    }

    @MainActor func testOverviewParityWithUncachedLedger() throws {
        let domain = "test.parity." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName:domain))
        defer { prefs.removePersistentDomain(forName:domain) }
        let state = AppState(userDefaults:prefs)
        var doc = try sample()
        doc.plan.rollover = true
        for year in 2025...2027 {
            for month in 1...12 {
                let iso = String(format:"%04d-%02d-01",year,month)
                doc.transactions.append(Transaction(date:iso,type:.expense,category:"交通",accountId:"daily",amount:Double(month)+2.01))
                doc.transactions.append(Transaction(date:iso,type:.income,category:"工资",accountId:"salary",amount:Double(year)+0.29))
                doc.transactions.append(Transaction(date:iso,type:.transfer,category:"转账",accountId:"salary",toAccountId:"daily",amount:200.01))
            }
        }
        doc.plan.loans = [
            Loan(id: "parity-loan", name: "一致性分期", principal: 360000, installment: 60000, apr: 300, term: 6, start: "2027-01", day: 20, account: "daily")
        ]
        state.document = doc
        state.isClockPinned = true
        state.today = "2027-02-18"
        let plan = try PlanEngine.run(doc, today: state.today)
        state.planResult = plan
        let expectedLoans = LoanOverviewSnapshot(doc: doc, plan: plan, today: state.today)
        let now = try XCTUnwrap(LedgerDate.date(from:state.today))
        let modules: [HomeModuleID] = [.heroBalance,.budgetAlert,.loans,.trendChart,.allocationFlow,.recentTx]
        for year in 2026...2027 {
            for month in 0...12 {
                state.selectedYear = year; state.selectedMonth = month
                let actual = state.overview(modules)
                let expected = LedgerCalculator.periodSummary(year:year,month:month,in:doc,asOf:state.today)
                XCTAssertEqual(actual.summary,expected)
                XCTAssertEqual(actual.budget,LedgerCalculator.budgetOverview(year:year,month:month,in:doc,now:now,asOf:state.today))
                XCTAssertEqual(actual.recent,LedgerCalculator.dashboardRecent(in:doc,year:year,month:month,today:state.today))
                XCTAssertEqual(actual.flow?.total,MoneyMath.toCents(expected.income))
                XCTAssertEqual(actual.loans?.totalRemainingPrincipal, expectedLoans.totalRemainingPrincipal)
                XCTAssertEqual(actual.loans?.activeItems.map(\.id), expectedLoans.activeItems.map(\.id))
                let last = LedgerCalculator.chartEnd(year:year,month:0,today:state.today)
                XCTAssertEqual(actual.monthly,Array(LedgerCalculator.monthlySeries(year:year,in:doc,asOf:state.today).prefix(last)))
            }
        }
    }

    func testLegacySplitChoosesLongestIncomeIDAndSeparateManualRows() throws {
        var doc = try sample()
        let income = Transaction(id:"tx-salary-extra",date:"2026-12-01",type:.income,category:"其他",accountId:"daily",amount:100.58)
        doc.transactions.append(income)
        doc.allocations.append(Allocation(id:"dist-tx-salary-extra-old",date:"2026-11-30",source:"其他",fromAccountId:"daily",toAccountId:"daily",amount:100.58,note:"留存"))
        doc.allocations.append(Allocation(date:"2026-12-01",source:"其他",fromAccountId:"daily",toAccountId:"daily",amount:100.58,note:"历史补录"))
        let model = IncomeTree(doc:doc,year:2026,month:12,today:"2026-12-30")
        XCTAssertEqual(model.independent.map(\.note),["历史补录"])
        XCTAssertEqual(model.sources.first { $0.id == "tx-salary" }?.leaves.count,3)
        let extra = try XCTUnwrap(model.sources.first { $0.id == income.id })
        XCTAssertEqual(extra.leaves.map(\.cents),[10058])
        XCTAssertEqual(extra.leaves.first?.note,"留存")
        XCTAssertEqual(extra.leaves.first?.status,"原卡留存")
    }


    @MainActor func testPresentedEntryAndResizing() async throws {
        _ = NSApplication.shared
        let domain = "test.sheet." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName:domain))
        defer { prefs.removePersistentDomain(forName:domain) }
        let state = AppState(userDefaults:prefs)
        state.isLoaded = true
        state.isClockPinned = true
        state.today = "2026-12-30"; state.selectedYear = 2026; state.selectedMonth = 12; state.syncPeriodToFilter()
        var doc = try sample()
        doc.plan.loans = [
            Loan(id: "loan-car", name: "新能源车贷", principal: 12000000, installment: 355000, apr: 380, term: 36, start: "2026-10", day: 20, account: "salary"),
            Loan(id: "loan-mac", name: "电脑 12 期免息", principal: 1440000, installment: 120000, apr: 0, term: 12, start: "2026-11", day: 31, account: "daily")
        ]
        var carPaid0 = Transaction(id: "tx-car-0", date: "2026-10-20", type: .expense, category: "还款", accountId: "salary", amount: 3550)
        carPaid0.paymentKey = "loan-car-0"
        var carPaid1 = Transaction(id: "tx-car-1", date: "2026-11-20", type: .expense, category: "还款", accountId: "salary", amount: 3550)
        carPaid1.paymentKey = "loan-car-1"
        var macPaid0 = Transaction(id: "tx-mac-0", date: "2026-11-30", type: .expense, category: "还款", accountId: "daily", amount: 1200)
        macPaid0.paymentKey = "loan-mac-0"
        doc.transactions.append(contentsOf: [carPaid0, carPaid1, macPaid0])
        state.document = doc
        state.recalculate()
        state.themeConfig.style = .frostedWallpaper
        state.themeConfig.cardOpacity = 0.63
        state.themeConfig.appearance = .light
        let window = NSWindow(contentRect:.init(x:-9000,y:0,width:960,height:640),styleMask:[.titled,.resizable,.closable],backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        let host = NSHostingView(rootView:MacRootView().environment(state).frame(minWidth:960,minHeight:640))
        window.contentView = host
        window.setFrameOrigin(NSPoint(x:-9000,y:0))
        window.orderBack(nil)
        defer { if let sheet = window.attachedSheet { window.endSheet(sheet) }; window.orderOut(nil); window.close() }
        func save(_ view: NSView, _ name: String, skip: CGFloat = 228) throws {
            view.layoutSubtreeIfNeeded()
            let rect = view.bounds.insetBy(dx:0,dy:0).divided(atDistance:skip,from:.minXEdge).remainder
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in:rect))
            view.cacheDisplay(in:rect,to:bitmap)
            let png = try XCTUnwrap(bitmap.representation(using:.png,properties:[:]))
            XCTAssertGreaterThan(png.count,6500)
            if let dir = ProcessInfo.processInfo.environment["LEDGER_TEST_SHOTS"] {
                let folder = URL(fileURLWithPath:dir)
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                try png.write(to:folder.appendingPathComponent(name+"-内容.png"))
            }
        }
        for (w,h) in [(960,640),(1440,860),(1840,900),(960,640)] {
            window.setContentSize(NSSize(width:w,height:h))
            try await Task.sleep(for:.milliseconds(420))
            XCTAssertEqual(host.bounds.width,CGFloat(w),accuracy:2)
            try save(host,"总览\(w)")
        }
        state.activeSheet = .quickEntry(editing:nil, initialType:nil)
        try await Task.sleep(for:.milliseconds(800))
        let sheet = try XCTUnwrap(window.attachedSheet)
        let content = try XCTUnwrap(sheet.contentView)
        print("Presented entry in \(window.frame.size) -> \(content.bounds.size)")
        XCTAssertGreaterThanOrEqual(content.bounds.width,880)
        XCTAssertGreaterThanOrEqual(content.bounds.height,550)
        XCTAssertLessThanOrEqual(sheet.frame.width,window.frame.width)
        XCTAssertLessThanOrEqual(sheet.frame.height,window.frame.height)
        try save(content,"记一笔",skip:0)
        state.activeSheet=nil
        try await Task.sleep(for:.milliseconds(450))
        XCTAssertNil(window.attachedSheet)
        for dark in [false,true] {
            window.appearance = NSAppearance(named:dark ? .darkAqua : .aqua)
            state.themeConfig.appearance = dark ? .dark : .light
            for page in [MacSection.books,.home,.ledger,.distribution,.budget,.home,.books] {
                state.selectedSection=page
                try await Task.sleep(for:.milliseconds(65))
                window.displayIfNeeded()
            }
            try await Task.sleep(for:.milliseconds(300))
            try save(host,dark ? "账本深色" : "账本浅色")
            state.selectedSection = .home
            try await Task.sleep(for:.milliseconds(300))
            try save(host,dark ? "总览深色" : "总览浅色")
        }
    }
}
