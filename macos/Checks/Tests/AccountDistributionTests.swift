import XCTest
import SwiftUI
import AppKit
@testable import LedgerMac

final class AccountDistributionTests: XCTestCase {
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


    func testFlowGridBalancesShortRowsAndKeepsCardWidths() {
        for (available, expected) in [(CGFloat(590),2), (750,3), (990,3), (1119,3), (1120,5), (1440,5)] {
            let grid = FlowGrid(capacity: FlowGrid.capacity(available), sources: 3, accounts: 5)
            XCTAssertEqual(grid.accountsPerRow, expected)
        }
        for available in stride(from: CGFloat(400), through: 2000, by: 8) {
            for n in 1...16 {
                let grid = FlowGrid(capacity: FlowGrid.capacity(available), sources: 3, accounts: n)
                let w = grid.width(in: available)
                XCTAssertGreaterThanOrEqual(w, FlowGrid.minWidth)
                XCTAssertLessThanOrEqual(w, FlowGrid.maxWidth)
                for count in 1...grid.columns {
                    let a = grid.center(0, count: count, in: available)
                    let b = grid.center(count - 1, count: count, in: available)
                    XCTAssertEqual(a+b, available, accuracy: 0.001)
                    XCTAssertGreaterThanOrEqual(a - w / 2, FlowGrid.gap / 2)
                    if count > 1 {
                        XCTAssertEqual(grid.center(1, count: count, in: available) - a - w, FlowGrid.gap)
                    }
                }
            }
        }
    }

    func testEverySourceFansOutHorizontallyWithoutOverlaps() {
        for counts in [[3,2,2], [5], [5,2,2], [3,2,2,1,1], [10,9,1]] {
            for width in [CGFloat(510), 610, 790, 992, 1152, 1480] {
                let band = FlowBand(counts:counts, available:width)
                var previous: CGFloat?
                for i in counts.indices {
                    let begin = band.position(i,0)
                    let end = band.position(i,counts[i] - 1)
                    XCTAssertEqual((begin + end) / 2, band.center(i))
                    for j in 0..<counts[i] {
                        let x = band.position(i,j)
                        if let previous {
                            XCTAssertGreaterThanOrEqual(x - previous - band.card, j == 0 ? FlowBand.groupGap : FlowBand.gap)
                        }
                        XCTAssertGreaterThanOrEqual(x,band.card/2)
                        XCTAssertLessThanOrEqual(x+band.card/2,band.extent)
                        previous = x
                    }
                }
                XCTAssertEqual(band.scrolls,band.extent > width)
            }
        }
        XCTAssertFalse(FlowBand(counts:[3,2,2],available:992).scrolls)
        XCTAssertFalse(FlowBand(counts:[5],available:790).scrolls)
        XCTAssertTrue(FlowBand(counts:[5,2,2],available:790).scrolls)
    }

    func testAlignedRowsUseAccountOrderOnlyWhenEachAccountHasOneLeaf() {
        let wide = FlowGrid(capacity:5,sources:1,accounts:5)
        let compact = FlowGrid(capacity:3,sources:1,accounts:5)
        let doc = fiveAccounts(sources: 1)
        let one = tree(doc)
        XCTAssertEqual(one.alignedLeaves(in:wide)?.compactMap(\.destinationID),one.distribution.destinations.map(\.id))
        XCTAssertNil(one.alignedLeaves(in:compact))
        XCTAssertNil(tree(fiveAccounts(sources:3)).alignedLeaves(in:wide))
        for i in 0...3 {
            var changed = doc
            switch i {
            case 0: changed.allocations[0].amount -= 1
            case 1: changed.allocations[0].draft = true
            case 2: changed.allocations[0].toAccountId = "B"
            default: changed.allocations[1].amount += 1
            }
            XCTAssertNil(tree(changed).alignedLeaves(in:wide))
        }
    }

    private func fiveAccounts(sources: Int) -> LedgerDocument {
        var doc = ledger()
        doc.accounts.append(Account(id: "D", name: "房贷卡", tint: "#DC7943"))
        doc.accounts.append(Account(id: "E", name: "旅行卡", tint: "#CE5482"))
        if sources == 1 {
            doc.transactions.removeAll { $0.id != "one" }
            doc.allocations.removeAll { $0.incomeID != "one" }
        }
        for (i, id, name, amount, note) in [(4,"D","年终奖",1800.0,"本月还贷"), (5,"E","稿费",600.0,"假期出行")] {
            let key = sources == 5 ? "extra-\(i)" : "one"
            if sources == 5 {
                doc.transactions.append(Transaction(id:key,date:"2026-12-0\(i)",type:.income,
                    category:name,accountId:"A",amount:amount,note: i == 4 ? "年终奖金" : "稿件结算"))
            } else {
                doc.allocations[0].amount -= amount
            }
            var row = Allocation(id:"income-row-\(i)",date:"2026-12-20",
                                 source:sources == 5 ? name : "工资",fromAccountId:"A",
                                 toAccountId:id,amount:amount,note:note)
            row.incomeID = key
            doc.allocations.append(row)
        }
        return doc
    }


    @MainActor func testTreeAppearanceAndClickThrough() async throws {
        _ = NSApplication.shared
        let domain = "test.distribution." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let state = AppState(userDefaults: defaults)
        state.isClockPinned = true
        state.today = "2026-12-31"
        state.selectedYear = 2026; state.selectedMonth = 12
        state.isLoaded = true
        state.document = ledger()
        state.themeConfig.style = .frostedWallpaper
        state.themeConfig.cardOpacity = 0.72
        let window = NSWindow(contentRect: .init(x:-9500,y:0,width:1060,height:780),
                              styleMask: [.titled,.resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        defer { window.orderOut(nil); window.close() }
        func show<V:View>(_ root: V, dark: Bool, width: CGFloat, height: CGFloat) async throws -> NSView {
            state.themeConfig.appearance = dark ? .dark : .light
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.setContentSize(.init(width:width,height:height))
            let v = NSHostingView(rootView: root.frame(width: width, height: height, alignment: .top)
                .background { MacAmbientBackground() }.environment(state).environment(\.colorScheme,dark ? .dark : .light))
            window.contentView = v
            window.setFrameOrigin(.init(x:-9500,y:0))
            window.makeKeyAndOrderFront(nil)
            try await Task.sleep(for:.milliseconds(450))
            v.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            return v
        }
        func capture(_ view: NSView, _ name: String) throws -> Data {
            view.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in:view.bounds))
            view.cacheDisplay(in:view.bounds,to:bitmap)
            let data = try XCTUnwrap(bitmap.representation(using:.png,properties:[:]))
            XCTAssertGreaterThan(data.count,6000)
            if let dir = ProcessInfo.processInfo.environment["LEDGER_TEST_SHOTS"] {
                let folder = URL(fileURLWithPath:dir)
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                try data.write(to:folder.appendingPathComponent(name+"-内容.png"))
            }
            return data
        }
        let model = state.incomeTree
        let tree = NavigationStack {
            VStack(spacing:0) {
                IncomeTreeCard(tree:model).padding(16)
                Spacer(minLength: 0)
            }
        }
        let light = try await show(tree,dark:false,width:1060,height:410)
        let unmasked = try capture(light,"账户汇总")
        state.hideAmounts = true
        try await Task.sleep(for:.milliseconds(300))
        let masked = try capture(light,"隐藏账户汇总")
        XCTAssertNotEqual(unmasked,masked)
        state.hideAmounts = false
        let dark = try await show(tree,dark:true,width:680,height:510)
        _ = try capture(dark,"账户汇总深色")
        for (sources, title, width, height, dark) in [
            (3,"五账户宽屏",1220,430,false), (3,"五账户换行",860,540,false),
            (3,"五账户窄屏",680,610,true), (5,"五来源五账户",1350,430,false),
            (1,"单笔分五账户",1230,396,false)
        ] {
            state.document = fiveAccounts(sources:sources)
            let five = state.incomeTree
            XCTAssertEqual(five.sources.count, sources)
            XCTAssertEqual(five.distribution.destinations.count, 5)
            XCTAssertEqual(five.distribution.allocated, five.total)
            check(five)
            let example = NavigationStack {
                VStack(spacing: 0) {
                    IncomeTreeCard(tree:five, compact:true).padding(16)
                    Spacer(minLength:0)
                }
            }
            let rendered = try await show(example,dark:dark,width:CGFloat(width),height:CGFloat(height))
            _ = try capture(rendered,title)
        }
        state.document = ledger()

        var picked: String?
        let selection = Binding<String?>(get:{ picked },set:{ picked=$0 })
        let footer = AccountDistributionView(tree:model,selection:selection,connectSources:false,grid:FlowGrid(capacity:4,sources:3,accounts:3))
        func prototype() -> some View {
            NavigationStack {
                VStack(spacing:0) {
                    MacCard { footer }.padding(14)
                    Spacer(minLength:0)
                }
            }
        }
        var target = try await show(prototype(),dark:false,width:960,height:470)
        func click(_ x: CGFloat) async throws {
            let point = target.convert(.init(x:x,y:target.isFlipped ? 78 : target.bounds.height - 78),to:nil)
            func mouse(_ kind: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with:kind,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                    windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            }
            print("Account tap", point, window.isKeyWindow, target.bounds)
            window.sendEvent(mouse(.leftMouseDown))
            window.sendEvent(mouse(.leftMouseUp))
            try await Task.sleep(for:.milliseconds(220))
        }
        try await click(480)
        XCTAssertEqual(picked,"C")
        target = try await show(prototype(),
                                    dark:false,width:960,height:470)
        _ = try capture(target,"账户来源明细")
        try await click(480)
        XCTAssertNil(picked)
    }
}
