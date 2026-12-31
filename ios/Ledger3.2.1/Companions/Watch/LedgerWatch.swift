import SwiftUI
import WatchConnectivity
import WatchKit

final class Sender: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = Sender()
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}
    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
}

@main struct LedgerWatch: App {
    var body: some Scene { WindowGroup { WristEntry() } }
}

struct WristEntry: View {
    @State private var amount = ""
    @State private var category = "餐饮"
    @State private var message = ""
    @State private var isError = false

    var body: some View {
        NavigationStack {
            List {
                TextField("支出金额（元）", text: $amount)
                Picker("分类", selection: $category) {
                    ForEach(["餐饮", "交通", "日常", "购物", "娱乐", "汽车油费", "其他"], id: \.self) { Text($0).tag($0) }
                }
                Button("发送至 iPhone") {
                    WKInterfaceDevice.current().play(.click)
                    guard let value = Double(amount), value >= 0.01, value < 1_000_000_000 else {
                        isError = true
                        message = "请检查金额"
                        WKInterfaceDevice.current().play(.failure)
                        return
                    }
                    guard WCSession.isSupported(), WCSession.default.activationState == .activated else {
                        Sender.shared.activate()
                        isError = true
                        message = "正在连接，请稍后重试"
                        WKInterfaceDevice.current().play(.failure)
                        return
                    }
                    let info: [String: Any] = [
                        "category": category,
                        "id": UUID().uuidString,
                        "date": Date().timeIntervalSince1970,
                        "cents": Int64((value * 100).rounded())
                    ]
                    WCSession.default.transferUserInfo(info)
                    amount = ""
                    isError = false
                    message = "已排队，请到手机设置的手表待入账中确认"
                    WKInterfaceDevice.current().play(.success)
                }
                .buttonStyle(.borderedProminent)
                .disabled(amount.isEmpty)
                if !message.isEmpty {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(isError ? .red : .green)
                }
            }
            .navigationTitle("记支出")
        }
        .onAppear { Sender.shared.activate() }
    }
}
