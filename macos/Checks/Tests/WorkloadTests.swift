import SwiftUI
import AppKit
import XCTest
@testable import LedgerMac

final class WorkloadTests: XCTestCase {
    @MainActor func testDesktopWorkload() async throws {
        guard ProcessInfo.processInfo.environment["LEDGER_BENCHMARK"] == "1" else { throw XCTSkip("Set LEDGER_BENCHMARK=1 for the 10,000 row workload") }
        let domain = "mac.bench." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName:domain))
        defer { prefs.removePersistentDomain(forName:domain) }
        let state = AppState(userDefaults:prefs)
        var doc = LedgerDocument.empty()
        doc.accounts = (0..<8).map { Account(id:"a\($0)", name:"账户 \($0)", initialBalance:2000) }
        doc.expenseCategories = (0..<8).map { ExpenseCategory(name:"项目 \($0)",budget:800) }
        for i in 0..<10000 {
            let date = String(format:"2026-%02d-%02d",i % 12 + 1, i / 12 % 28 + 1)
            let income = i % 53 == 0
            doc.transactions.append(Transaction(id:"tx-\(i)",date:date,type:income ? .income : .expense,
                category:income ? "工资" : "项目 \(i % 8)",accountId:"a\(i % 8)",amount:income ? 8500 : 16.75,note:"核算样本 \(i)"))
        }
        state.document=doc
        state.isLoaded=true
        state.isClockPinned=true
        state.today="2026-12-30"
        state.selectedYear=2026
        state.selectedMonth=12
        state.syncPeriodToFilter()
        state.themeConfig.style = .frostedWallpaper
        _ = NSApplication.shared
        let window = NSWindow(contentRect:NSRect(x:-9000,y:0,width:1200,height:760),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        let host=NSHostingView(rootView:MacRootView().environment(state))
        window.contentView=host
        window.setFrameOrigin(NSPoint(x:-9000,y:0))
        window.orderBack(nil)
        defer { window.orderOut(nil);window.close() }
        try await Task.sleep(for:.milliseconds(600))
        func cpu() -> Double { Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID))/1e9 }
        func peak() -> Double {
            var r = rusage()
            getrusage(RUSAGE_SELF, &r)
            return Double(r.ru_maxrss) / 1048576
        }
        let start = cpu()
        for i in 0..<12 {
            state.themeConfig.cardOpacity = i % 2 == 0 ? 0.65 : 0.8
            state.focusSearchTrigger += 1
            state.toast = ToastMessage(text:"更新 \(i)",isError:false,canUndo:false,jumpToYear:nil,jumpToMonth:nil)
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(for:.milliseconds(45))
        }
        state.toast=nil
        let mid = cpu()
        for m in [11,12,11,12,11,12] {
            state.selectedMonth=m
            state.syncPeriodToFilter()
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(for:.milliseconds(70))
        }
        let end = cpu()
        print(String(format:"PERF rows=10000 redrawCPU=%.4fs monthCPU=%.4fs peakRSS=%.1fMiB",mid-start,end-mid,peak()))
        XCTAssertEqual(state.ledgerFilter.month,12)
    }
}
