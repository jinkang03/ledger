import SwiftUI
import AppKit
@testable import LedgerMac

@MainActor
final class TestDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        NSLog("Test driver ready")
        Task {
            try? await Task.sleep(for: .seconds(2))
            NSLog("Test windows %@", NSApp.windows.map { $0.title }.joined(separator:","))
            if let win = NSApp.windows.first(where: { $0.frame.width >= 940 }) { win.makeKeyAndOrderFront(nil) }
            try? await Task.sleep(for: .seconds(90))
            print("FAIL window timeout")
            exit(2)
        }
    }
}

@main
struct ToolbarCheck: App {
    @NSApplicationDelegateAdaptor(TestDelegate.self) private var delegate
    @State private var state = AppState(userDefaults: UserDefaults(suiteName: "mac.toolbar." + UUID().uuidString)!)
    @State private var started = false
    var body: some Scene {
        Window("测试账本", id:"test") {
            MacRootView().environment(state).frame(minWidth:960,minHeight:640)
                .task {
                    guard !started else { return }
                    started = true
                    NSLog("Test scene launched")
                    do {
                        try await run()
                        print("PASS native toolbar")
                        exit(0)
                    } catch { print("FAIL", error); exit(1) }
                }
        }.defaultSize(width:1180,height:760).defaultLaunchBehavior(.presented)
    }

    private func find(_ v: NSView, id: String) -> NSButton? {
        if let b = v as? NSButton, b.identifier?.rawValue == id { return b }
        for child in v.subviews {
            if let b = find(child,id:id) { return b }
        }
        return nil
    }
    enum Failure: Error { case noWindow, noArrow(String), hitTest(String), wrongPeriod, noSheet, titleBackground }
    private func run() async throws {
        let file = Bundle.main.url(forResource:"mac23",withExtension:"json")!
        state.document = try JSONDecoder().decode(LedgerDocument.self,from:Data(contentsOf:file))
        state.isClockPinned=true
        state.today="2026-12-30"
        state.selectedYear=2026; state.selectedMonth=12; state.syncPeriodToFilter()
        state.themeConfig.style = .frostedWallpaper
        state.isLoaded = true
        // Scene creation and toolbar attachment are asynchronous on a busy desktop.
        // Wait for a real window, then run the same hit and period checks without retries.
        var ready: NSWindow?
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(100))
            if let candidate = NSApp.windows.first(where: {
                $0.frame.width >= 940 && $0.toolbar != nil && $0.contentView?.superview != nil
            }) {
                ready = candidate
                break
            }
        }
        guard let win = ready, let view = win.contentView?.superview else { throw Failure.noWindow }
        NSLog("Test examining toolbar")
        win.setFrameOrigin(.init(x:-9000,y:0))
        for dark in [false,true] {
            state.themeConfig.appearance = dark ? .dark : .light
            win.setContentSize(dark ? .init(width:960,height:640) : .init(width:1180,height:760))
            try await Task.sleep(for: .milliseconds(250))
            let pages: [MacSection] = [.home,.books,.ledger,.assets,.budget,.distribution,.home]
            var transitions = 0
            for page in pages + pages.reversed() {
                state.selectedSection = page
                try await Task.sleep(for: .milliseconds(32))
                win.displayIfNeeded()
                guard win.titlebarAppearsTransparent else { throw Failure.titleBackground }
                transitions += 1
            }
            print("Rapid section changes, transparent title bar", transitions)
            for page in pages {
                state.selectedSection = page
                try await Task.sleep(for:.milliseconds(145))
                win.displayIfNeeded()
                print("Toolbar",page.rawValue, dark ? "dark" : "light",win.frame.size,"transparent",win.titlebarAppearsTransparent)
                guard win.titlebarAppearsTransparent else { throw Failure.titleBackground }
                NSLog("Checking %@", page.rawValue)
                if page == .books { continue }
                for key in ["next","previous"] {
                    let id = "period." + key
                    guard let b = find(view,id:id) else { throw Failure.noArrow(id) }
                    let point = b.convert(.init(x:b.bounds.midX,y:b.bounds.midY),to:nil)
                    let target = view.hitTest(view.convert(point,from:nil))
                    guard target === b else { print("hit",String(describing:target),point); throw Failure.hitTest(id) }
                    let was = "\(state.selectedYear)-\(state.selectedMonth)"
                    let stamp = ProcessInfo.processInfo.systemUptime
                    func mouse(_ type:NSEvent.EventType) -> NSEvent {
                        NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:stamp,
                            windowNumber:win.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                    }
                    NSApp.postEvent(mouse(.leftMouseUp),atStart:true)
                    win.sendEvent(mouse(.leftMouseDown))
                    try await Task.sleep(for:.milliseconds(60))
                    print("Period", page.rawValue, key, was, "->", state.selectedYear, state.selectedMonth,
                          "filter", state.ledgerFilter.year, state.ledgerFilter.month, "key", win.isKeyWindow,
                          "enabled", b.isEnabled, "point", point, "scale", win.backingScaleFactor)
                    let year = key == "next" ? 2027 : 2026
                    if state.selectedYear != year || state.ledgerFilter.year != year ||
                        state.selectedMonth != (key == "next" ? 1 : 12) || state.selectedMonth != state.ledgerFilter.month {
                        throw Failure.wrongPeriod
                    }
                }
            }
        }
        state.activeSheet = .quickEntry(editing:nil, initialType:nil)
        try await Task.sleep(for:.milliseconds(750))
        guard let sheet = win.attachedSheet, let size = sheet.contentView?.bounds.size, size.width >= 880, size.height >= 550 else {
            throw Failure.noSheet
        }
        print("Entry",size)
        state.activeSheet = nil
        try await Task.sleep(for:.milliseconds(300))
    }
}
