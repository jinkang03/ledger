import Foundation
import AppKit

@main
struct CheckLaunch {
    @MainActor static func main() async throws {
        let arguments = CommandLine.arguments
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("mac-check-\(UUID().uuidString)")
        let data = root.appendingPathComponent("Library/Application Support/记账")
        let ledger = data.appendingPathComponent("ledger.json")
        try FileManager.default.createDirectory(at:data,withIntermediateDirectories:true)
        let broken = arguments.count > 3
        let original = broken ? Data("{bad".utf8) : try Data(contentsOf:URL(fileURLWithPath:arguments[2]))
        try original.write(to:ledger)
        let p = Process()
        p.executableURL = URL(fileURLWithPath:arguments[1])
        var env = ProcessInfo.processInfo.environment
        env["CFFIXED_USER_HOME"] = root.path
        env["HOME"] = root.path
        p.environment = env
        p.arguments = ["-ApplePersistenceIgnoreState","YES","-AppleLanguages","(zh-Hans)"]
        let prior = NSWorkspace.shared.frontmostApplication
        try p.run()
        defer {
            if p.isRunning { p.terminate() }
            else { try? FileManager.default.removeItem(at:root) }
        }
        var started = false
        for i in 0..<35 {
            try await Task.sleep(for:.milliseconds(300))
            if !p.isRunning { break }
            if i == 3 || i == 10 {
                if let app = NSRunningApplication(processIdentifier:p.processIdentifier) {
                    print("QA active", app.activate(options:[.activateAllWindows]))
                }
            }
            guard let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String:Any]] else { continue }
            for w in windows where (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == p.processIdentifier {
                if let bounds = w[kCGWindowBounds as String] as? [String:Any],
                   let width = (bounds["Width"] as? NSNumber)?.doubleValue,let height = (bounds["Height"] as? NSNumber)?.doubleValue, width >= 960, height >= 630 {
                    print("QA window \(width) × \(height)")
                    started = true
                    break
                }
            }
            if started { break }
        }
        try await Task.sleep(for:.seconds(2))
        let instance = NSRunningApplication(processIdentifier:p.processIdentifier)
        let active = instance?.isFinishedLaunching == true && p.isRunning
        let requested = instance?.terminate() == true
        for _ in 0..<60 where p.isRunning { try await Task.sleep(for:.milliseconds(100)) }
        if let prior, NSWorkspace.shared.frontmostApplication == nil { prior.activate() }
        let damagedFiles = (try? FileManager.default.contentsOfDirectory(atPath:data.appendingPathComponent("quarantine").path)) ?? []
        let verified = broken ? damagedFiles.count == 1 : damagedFiles.isEmpty
        let unchanged = try Data(contentsOf:ledger) == original
        print("QA running \(active), terminate \(requested), exited \(!p.isRunning), quarantine as expected \(verified), original unchanged \(unchanged)")
        if !started || !active || !requested || p.isRunning || p.terminationStatus != 0 || !verified || !unchanged {
            if p.isRunning { p.terminate() } else { try? FileManager.default.removeItem(at:root) }; exit(1)
        }
    }
}
