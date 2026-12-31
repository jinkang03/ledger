import AppKit
import SwiftUI
import XCTest
@testable import LedgerMac

final class DesktopTests: XCTestCase {
    private var sample23: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("mac23.json")
    }

    func testMacTypedExpressions() {
        XCTAssertEqual(KeypadExpressionEngine.evaluate(" 120.45 ＋ 30 － 0.12 "),150.33)
        for s in ["12++3", "7+-2", "0.123+2", "1.2.3", "1000000000-1", String(repeating:"9",count:512)] {
            XCTAssertNil(KeypadExpressionEngine.evaluate(s))
        }
    }

    @MainActor func testLegacy23ReadBackAndQuitFlush() async throws {
        let folder = BookDirectoryManager.defaultRootDirectory.appendingPathComponent(UUID().uuidString)
        let backups = folder.appendingPathComponent("backups")
        try FileManager.default.createDirectory(at: backups,withIntermediateDirectories:true)
        let file = folder.appendingPathComponent("ledger.json")
        try FileManager.default.copyItem(at:sample23,to:file)
        try FileManager.default.copyItem(at:sample23,to:backups.appendingPathComponent("ledger-20261213-备份.json"))
        let domain = "mac.review." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName:domain))
        defer { defaults.removePersistentDomain(forName:domain); try? FileManager.default.removeItem(at:folder) }
        defaults.set(true, forKey:"ledgermac.pref.hideAmounts")
        defaults.set(["heroBalance","trendChart","recentTx"], forKey:"ledgermac.home.order")
        defaults.set(["trendChart"], forKey:"ledgermac.home.hidden")
        let store = LedgerStore(baseDirectory:folder)
        let state = AppState(store:store,booksRootDirectory:folder,userDefaults:defaults)
        await state.loadInitialData()
        XCTAssertTrue(state.canUseBook)
        XCTAssertTrue(state.hideAmounts)
        XCTAssertTrue(state.hiddenHomeModules.contains(.trendChart))
        XCTAssertFalse(state.hiddenHomeModules.contains(.allocationFlow))
        XCTAssertFalse(state.hiddenHomeModules.contains(.loans))
        XCTAssertEqual(state.document.accounts.count,3)
        XCTAssertEqual(state.document.transactions.count,3)
        XCTAssertEqual(state.document.settings.monthlyTotalBudget,5300)
        XCTAssertEqual(state.document.deletedIds["tx-deleted"],1787777700)
        XCTAssertEqual(state.document.categoryStyles["交通"]?.icon,"bus")
        XCTAssertEqual(try Data(contentsOf:file),try Data(contentsOf:sample23))
        let old = await store.listBackups()
        let backup = try await store.loadBackup(XCTUnwrap(old.first))
        XCTAssertEqual(backup,state.document)
        state.addExpenseCategory(name:"桌面测试",budget:300)
        XCTAssertTrue(state.isSaving)
        await state.flushPendingSave()
        XCTAssertFalse(state.isSaving)
        let disk = try await LedgerStore(baseDirectory:folder).load()
        XCTAssertEqual(state.document,disk)
        XCTAssertTrue(disk.expenseCategories.contains { $0.name == "桌面测试" && $0.budget == 300 })
        XCTAssertEqual(disk.transactions,backup.transactions)
    }

    @MainActor func testSidebarSelectionAndDesktopRouting() async throws {
        _ = NSApplication.shared
        let domain = "mac.navigation." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName:domain))
        defer { defaults.removePersistentDomain(forName:domain) }
        let state = AppState(userDefaults:defaults)
        state.document = try JSONDecoder().decode(LedgerDocument.self,from:Data(contentsOf:sample23))
        state.isLoaded = true
        let rect = NSRect(x:-8000,y:0,width:1140,height:760)
        let window = NSWindow(contentRect:rect,styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        let host = NSHostingView(rootView:MacRootView().environment(state))
        window.contentView = host
        window.setFrameOrigin(rect.origin)
        window.orderBack(nil)
        defer { window.orderOut(nil);window.close() }
        try await Task.sleep(for:.milliseconds(500))
        func sidebar(_ view:NSView) -> NSTableView? {
            if let table = view as? NSTableView, table.numberOfRows >= MacSection.allCases.count { return table }
            for child in view.subviews { if let result=sidebar(child) { return result } }
            return nil
        }
        let list = try XCTUnwrap(sidebar(host))
        let home = list.selectedRow
        XCTAssertGreaterThanOrEqual(home,0)
        list.selectRowIndexes(IndexSet(integer:home+1),byExtendingSelection:false)
        try await Task.sleep(for:.milliseconds(400))
        XCTAssertEqual(state.selectedSection,.ledger)
        state.openAssetsFlow(destination:"saving")
        XCTAssertEqual(state.selectedSection,.assets)
        XCTAssertEqual(state.flowDestination,"saving")
        XCTAssertEqual(state.selectedAssetsSegment,.flow)
        state.jumpToLedger(category:"交通",type:.expense)
        XCTAssertEqual(state.selectedSection,.ledger)
        XCTAssertEqual(state.ledgerFilter.category,"交通")
        XCTAssertGreaterThan(state.ledgerFilter.activeCount,0)
        state.selectedYear=2026
        state.selectedMonth=12
        state.stepPeriod(by:1)
        XCTAssertEqual(state.selectedYear,2027)
        XCTAssertEqual(state.selectedMonth,1)
    }

    @MainActor func testDesktopWindows() async throws {
        let domain = "mac.visual." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName:domain))
        defer { defaults.removePersistentDomain(forName:domain) }
        let state = AppState(userDefaults:defaults)
        var doc = try JSONDecoder().decode(LedgerDocument.self,from:Data(contentsOf:sample23))
        let income = try XCTUnwrap(doc.transactions.first { $0.id == "tx-salary" })
        let rows = zip(["salary","daily","saving"],[5000.0,3000,2000]).map {
            Allocation(date:income.date,source:income.category,fromAccountId:"salary",toAccountId:$0.0,amount:$0.1,note:"")
        }
        XCTAssertNil(doc.replaceSplit(income:income,previous:[],rows:rows,draft:false,today:"2026-12-30"))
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
        state.isLoaded = true
        state.today = "2026-12-30"
        state.isClockPinned = true
        state.selectedYear = 2026
        state.selectedMonth = 12
        state.syncPeriodToFilter()
        state.document = doc
        state.recalculate()
        state.themeConfig.style = .frostedWallpaper
        state.themeConfig.cardOpacity = 0.61
        _ = NSApplication.shared
        try await Task.sleep(for:.milliseconds(450))
        for page in MacSection.allCases {
            state.selectedSection = page
            try await render(MacRootView(),state:state,name:page.id)
        }
        state.selectedSection = .ledger
        let wallpaper = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:128,pixelsHigh:64,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0))
        for x in 0..<128 {
            for y in 0..<64 {
                wallpaper.setColor(NSColor(calibratedRed:CGFloat(x)/160+0.1,green:0.45,blue:CGFloat(y)/128+0.48,alpha:1),atX:x,y:y)
            }
        }
        let png = try XCTUnwrap(wallpaper.representation(using:.png,properties:[:]))
        try state.applyWallpaperJPEG(WallpaperStore.prepareJPEG(png))
        XCTAssertTrue(state.themeConfig.hasCustomWallpaper)
        state.themeConfig.cardOpacity = 0.45
        let light = try await render(MacRootView(),state:state,name:"自定义背景45")
        state.themeConfig.cardOpacity = 0.92
        let dark = try await render(MacRootView(),state:state,name:"自定义背景92")
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            let low = try XCTUnwrap(NSBitmapImageRep(data:light))
            let high = try XCTUnwrap(NSBitmapImageRep(data:dark))
            var different = 0
            for x in stride(from:low.pixelsWide / 4,to:low.pixelsWide,by:24) {
                for y in stride(from:0,to:low.pixelsHigh,by:24) {
                    let c1 = low.colorAt(x:x,y:y)?.usingColorSpace(.deviceRGB)?.greenComponent ?? 0
                    let c2 = high.colorAt(x:x,y:y)?.usingColorSpace(.deviceRGB)?.greenComponent ?? 0
                    if abs(c2-c1)>0.06 { different += 1 }
                }
            }
            XCTAssertGreaterThan(different,80,"两档卡片遮罩应有明显的可见差异")
        }
        try state.clearCustomWallpaper()
        state.themeConfig.appearance = .dark
        state.hideAmounts = true
        state.selectedSection = .home
        try await render(MacRootView(),state:state,name:"隐私总览",width:1180,height:760)
        state.selectedSection = .ledger
        try await render(MacRootView(),state:state,name:"隐私明细",width:960,height:640)
        state.hideAmounts = false
        state.selectedSection = .home
        try state.applyWallpaperJPEG(WallpaperStore.prepareJPEG(png))
        state.themeConfig.appearance = .light
        state.themeConfig.cardOpacity = 0.55
        try await render(MacRootView(),state:state,name:"总览壁纸贷款",width:1440,height:960)
        try state.clearCustomWallpaper()
        try await render(QuickEntrySheet(editing:income),state:state,name:"编辑流水",width:880,height:600)
        try await render(NavigationStack { IncomePlanner(income:income) }.formStyle(.grouped),state:state,name:"分配编辑",width:760,height:650)
        state.isLockEnabled = true
        state.isUnlocked = false
        try await render(MacRootView(),state:state,name:"锁定")
    }

    @discardableResult @MainActor private func render<V:View>(_ root:V,state:AppState,name:String,width:CGFloat = 1180,height:CGFloat = 760) async throws -> Data {
        let rect = NSRect(x:-9000,y:0,width:width,height:height)
        let window = NSWindow(contentRect:rect,styleMask:[.titled,.resizable,.closable],backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.appearance = NSAppearance(named:state.themeConfig.appearance == .dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView:root.environment(state).frame(width:width,height:height).background(Color(nsColor:.windowBackgroundColor)))
        window.contentView = host
        window.setFrameOrigin(rect.origin)
        window.orderBack(nil)
        defer { window.orderOut(nil); window.close() }
        try await Task.sleep(for:.milliseconds(400))
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        if name == MacSection.home.id {
            func sidebarRows(_ view:NSView) -> Int {
                if let list = view as? NSTableView { return list.numberOfRows }
                return view.subviews.map(sidebarRows).max() ?? 0
            }
            XCTAssertGreaterThanOrEqual(sidebarRows(host),MacSection.allCases.count)
        }
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in:host.bounds))
        host.cacheDisplay(in:host.bounds,to:bitmap)
        let image = try XCTUnwrap(bitmap.representation(using:.png,properties:[:]))
        XCTAssertGreaterThanOrEqual(bitmap.pixelsWide,Int(width))
        XCTAssertGreaterThan(image.count,6000,"\(name) 内容过少")
        if let path = ProcessInfo.processInfo.environment["LEDGER_TEST_SHOTS"] {
            let folder = URL(fileURLWithPath:path)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            try image.write(to:folder.appendingPathComponent(name+".png"))
            if ["总览","明细","收入分配","计划与对账","自定义背景45","自定义背景92"].contains(name) {
                let content = NSRect(x:228, y:0, width:width-228, height:height)
                let view = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in:content))
                host.cacheDisplay(in:content,to:view)
                try XCTUnwrap(view.representation(using:.png,properties:[:])).write(to:folder.appendingPathComponent(name+"-内容.png"))
            }
        }
        return image
    }
}
