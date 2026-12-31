import SwiftUI
import WatchConnectivity

struct WatchRow: Codable, Identifiable, Sendable {
    let id:String
    let cents:Int64
    let category:String
    let timestamp:Double
}

final class PhoneBridge: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared=PhoneBridge()
    private let lock=NSLock()
    private let storage="ledger.watch.inbox"
    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate=self
        WCSession.default.activate()
    }
    private func read()->[WatchRow] {
        guard let bytes=UserDefaults.standard.data(forKey:storage) else { return [] }
        return (try? JSONDecoder().decode([WatchRow].self,from:bytes)) ?? []
    }
    func rows()->[WatchRow] {
        lock.lock(); defer { lock.unlock() }
        return read()
    }
    func remove(_ id:String) {
        lock.lock(); defer { lock.unlock() }
        UserDefaults.standard.set(try? JSONEncoder().encode(read().filter { $0.id != id }),forKey:storage)
    }
    func session(_ session:WCSession, activationDidCompleteWith activationState:WCSessionActivationState, error:Error?) {}
    func sessionDidBecomeInactive(_ session:WCSession) {}
    func sessionDidDeactivate(_ session:WCSession) { session.activate() }
    func session(_ session:WCSession,didReceiveUserInfo userInfo:[String:Any]) {
        guard let id=userInfo["id"] as? String, UUID(uuidString:id) != nil,
              let amount=userInfo["cents"] as? NSNumber, amount.int64Value>0, amount.int64Value<100_000_000_000,
              let date=userInfo["date"] as? Double, let category=userInfo["category"] as? String else { return }
        lock.lock(); defer { lock.unlock() }
        var list=read()
        if list.contains(where:{ $0.id==id }) {return}
        list.append(WatchRow(id:id,cents:amount.int64Value,category:category,timestamp:date))
        UserDefaults.standard.set(try? JSONEncoder().encode(list),forKey:storage)
        NotificationCenter.default.post(name:Notification.Name("LedgerWatchChanged"),object:nil)
    }
}

struct WatchInbox: View {
    @Environment(AppState.self) var state
    @State private var account=""
    @State private var rows=PhoneBridge.shared.rows()
    @State private var busy=false
    var body:some View {
        Form {
            Section("当前账本 · "+state.currentName) {
                Picker("支出账户",selection:$account) {
                    Text("请选择").tag("")
                    ForEach(state.document.activeAccounts) { a in Text(a.name).tag(a.id) }
                }
                Text("使用含手表的构建版本，在配对的 Apple Watch 提交，传到手机后选择账本与账户确认。").font(.caption)
            }
            if rows.isEmpty { Text("没有待确认支出") }
            ForEach(rows) { row in
                Section(Date(timeIntervalSince1970:row.timestamp).formatted()) {
                    LabeledContent(row.category,value:state.cash(row.cents))
                    Button("确认入账") {
                        busy=true
                        Task {
                            defer { busy=false }
                            let id="watch-"+row.id
                            if !state.document.transactions.contains(where:{$0.id==id}) {
                                state.upsertTransaction(Transaction(id:id,date:LedgerDate.todayISO(now:Date(timeIntervalSince1970:row.timestamp)),
                                    type:.expense,category:row.category,accountId:account,amount:MoneyMath.fromCents(row.cents),note:"Apple Watch"))
                            }
                            await state.flushPendingSave()
                            if !state.isDirty && state.document.transactions.contains(where:{$0.id==id}) { remove(row) }
                        }
                    }.disabled(account.isEmpty || busy)
                    Button("忽略",role:.destructive) { remove(row) }
                }
            }
        }.navigationTitle("手表待入账")
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("LedgerWatchChanged")).receive(on:RunLoop.main)) { _ in
            rows=PhoneBridge.shared.rows()
        }
    }
    private func remove(_ r:WatchRow) { PhoneBridge.shared.remove(r.id);rows=PhoneBridge.shared.rows() }
}
