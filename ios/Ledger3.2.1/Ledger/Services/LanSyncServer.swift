import Darwin
import Foundation
import Network
import Observation

/// On-demand Wi-Fi LAN sync server built on Apple's Network.framework.
/// Never runs in the background — only starts when the user opens "电脑局域网同步"
/// and protects all data endpoints behind a fresh 6-digit pairing code.
@MainActor
@Observable
public final class LanSyncServer {
    public private(set) var isRunning = false
    public private(set) var serverURLString: String = ""
    public private(set) var pairingCode: String = ""
    public private(set) var statusMessage: String = "未开启"
    public private(set) var lastActivity: String?

    private final class SyncSession: @unchecked Sendable {
        let pairingCode: String
        private let lock = NSLock()
        private var connections: [ObjectIdentifier: (conn: NWConnection, timeout: Task<Void, Never>)] = [:]
        private var failedAuthAttempts = 0
        private var stopped = false
        private let onLockout: @Sendable () -> Void

        init(pairingCode: String, onLockout: @escaping @Sendable () -> Void) {
            self.pairingCode = pairingCode
            self.onLockout = onLockout
        }

        func register(_ conn: NWConnection, timeout: Task<Void, Never>) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !stopped else { return false }
            connections[ObjectIdentifier(conn)] = (conn, timeout)
            return true
        }

        func unregister(_ conn: NWConnection) {
            lock.lock()
            let entry = connections.removeValue(forKey: ObjectIdentifier(conn))
            lock.unlock()
            entry?.timeout.cancel()
        }

        func recordAuthFailure() -> Bool {
            lock.lock()
            failedAuthAttempts += 1
            let shouldLockout = failedAuthAttempts >= 10 && !stopped
            if shouldLockout {
                stopped = true
            }
            lock.unlock()
            if shouldLockout {
                onLockout()
            }
            return shouldLockout
        }

        func cancelAll() {
            lock.lock()
            stopped = true
            let active = Array(connections.values)
            connections.removeAll()
            lock.unlock()
            for entry in active {
                entry.timeout.cancel()
                entry.conn.cancel()
            }
        }
    }

    private var expiry: Task<Void, Never>?
    private var listener: NWListener?
    private var activeSession: SyncSession?
    private let queue = DispatchQueue(label: "ledger.lansync")
    private var documentProvider: (@Sendable () async -> LedgerDocument?)?
    private var onUpload: (@Sendable (Data, String) async -> String?)?

    public init() {}

    public func start(
        documentProvider: @escaping @Sendable () async -> LedgerDocument?,
        statusProvider: @escaping @Sendable (String) async -> String?,
        onUpload: @escaping @Sendable (Data, String) async -> String?
    ) {
        stop()
        self.documentProvider = documentProvider
        self.onUpload = onUpload
        let code = String(format: "%06d", Int.random(in: 100000...999999))
        self.pairingCode = code

        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let listener = try NWListener(using: params, on: .any)
            self.listener = listener

            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self, self.listener === listener else { return }
                    switch state {
                    case .ready:
                        if let port = listener.port?.rawValue {
                            let ip = Self.wifiIPv4Address() ?? "127.0.0.1"
                            let urlStr = "http://\(ip):\(port)"
                            self.serverURLString = urlStr
                            self.isRunning = true
                            self.statusMessage = "已就绪（局域网已广播，Mac 可自动发现）"
                            var txt = NWTXTRecord()
                            txt["url"] = urlStr
                            txt["device"] = Self.deviceDisplayName()
                            listener.service = NWListener.Service(
                                name: Self.deviceDisplayName(),
                                type: "_ledger._tcp",
                                txtRecord: txt
                            )
                        }
                    case .failed(let err):
                        self.isRunning = false
                        self.statusMessage = "启动失败：\(err.localizedDescription)"
                    case .cancelled:
                        self.isRunning = false
                        self.statusMessage = "已停止"
                    default:
                        break
                    }
                }
            }

            let provider = documentProvider
            let uploadHandler = onUpload
            let syncQueue = self.queue
            let session = SyncSession(pairingCode: code) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.stop(reason: "配对码错误次数过多，服务已自动停止")
                }
            }
            self.activeSession = session
            listener.newConnectionHandler = { [weak self] conn in
                let activeCode = code
                let targetServer = self
                let timeoutTask = Task { [weak conn] in
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                    conn?.cancel()
                }
                guard session.register(conn, timeout: timeoutTask) else {
                    timeoutTask.cancel()
                    conn.cancel()
                    return
                }
                conn.stateUpdateHandler = { state in
                    switch state {
                    case .cancelled, .failed:
                        session.unregister(conn)
                    default:
                        break
                    }
                }
                conn.start(queue: syncQueue)
                Self.handleConnection(conn, session: session, documentProvider: provider, statusProvider: { token in
                    guard await MainActor.run(body: { targetServer?.isRunning == true && targetServer?.pairingCode == activeCode }) else { return nil }
                    return await statusProvider(token)
                }) { data, filename in
                    guard let token = await uploadHandler(data, filename) else { return nil }
                    Task { @MainActor in
                        targetServer?.lastActivity = "收到电脑传来的「\(filename)」，请在手机确认导入"
                    }
                    return token
                } onEvent: { msg in
                    Task { @MainActor in
                        targetServer?.lastActivity = msg
                    }
                }
            }

            listener.start(queue: queue)
            expiry = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(900)) } catch { return }
                self?.stop()
            }
        } catch {
            statusMessage = "无法创建局域网服务：\(error.localizedDescription)"
        }
    }

    public func stop() {
        stop(reason: "已停止")
    }

    private func stop(reason: String) {
        expiry?.cancel()
        expiry = nil
        pairingCode = ""
        listener?.cancel()
        listener = nil
        activeSession?.cancelAll()
        activeSession = nil
        documentProvider = nil
        onUpload = nil
        isRunning = false
        serverURLString = ""
        statusMessage = reason
    }

    // MARK: - HTTP Connection Handling

    private enum HTTPReceiveResult: Sendable {
        case request(HTTPRequest)
        case failure(status: Int, message: String)
    }

    private nonisolated static func handleConnection(
        _ conn: NWConnection,
        session: SyncSession,
        documentProvider: @escaping @Sendable () async -> LedgerDocument?,
        statusProvider: @escaping @Sendable (String) async -> String?,
        onUpload: @escaping @Sendable (Data, String) async -> String?,
        onEvent: @escaping @Sendable (String) -> Void
    ) {
        receiveHTTPRequest(conn: conn, accumulated: Data()) { result in
            switch result {
            case .failure(let status, let message):
                sendResponse(conn: conn, status: status, contentType: "text/plain; charset=utf-8", body: Data(message.utf8))
            case .request(let request):
                Task {
                    await route(
                        request: request,
                        conn: conn,
                        session: session,
                        documentProvider: documentProvider,
                        statusProvider: statusProvider,
                        onUpload: onUpload,
                        onEvent: onEvent
                    )
                }
            }
        }
    }

    private struct HTTPRequest: Sendable {
        let method: String
        let path: String
        let query: [String: String]
        let headers: [String: String]
        let body: Data
    }

    private nonisolated static func receiveHTTPRequest(
        conn: NWConnection,
        accumulated: Data,
        completion: @escaping @Sendable (HTTPReceiveResult) -> Void
    ) {
        let maxBody = 25 * 1024 * 1024
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
            if error != nil {
                completion(.failure(status: 400, message: "Bad Request"))
                return
            }
            var buffer = accumulated
            if let data { buffer.append(data) }

            let marker = Data([13, 10, 13, 10])
            if let range = buffer.range(of: marker) {
                guard let headerText = String(data: buffer.subdata(in: 0..<range.lowerBound), encoding: .utf8) else {
                    completion(.failure(status: 400, message: "Bad Request"))
                    return
                }
                let lines = headerText.components(separatedBy: "\r\n")
                guard let first = lines.first else {
                    completion(.failure(status: 400, message: "Bad Request"))
                    return
                }
                let parts = first.split(separator: " ")
                guard parts.count >= 2 else {
                    completion(.failure(status: 400, message: "Bad Request"))
                    return
                }
                let method = String(parts[0]).uppercased()

                var headers: [String: String] = [:]
                for line in lines.dropFirst() {
                    if let colon = line.firstIndex(of: ":") {
                        let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                        let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                        headers[k] = v
                    }
                }
                if headers["transfer-encoding"] != nil {
                    completion(.failure(status: 501, message: "Transfer-Encoding Not Supported"))
                    return
                }
                let contentLength: Int
                if let rawLength = headers["content-length"] {
                    guard let parsed = Int(rawLength), parsed >= 0 else {
                        completion(.failure(status: method == "POST" ? 411 : 400, message: method == "POST" ? "Length Required" : "Bad Request"))
                        return
                    }
                    contentLength = parsed
                } else if method == "POST" {
                    completion(.failure(status: 411, message: "Length Required"))
                    return
                } else {
                    contentLength = 0
                }
                if contentLength > maxBody {
                    completion(.failure(status: 413, message: "Payload Too Large"))
                    return
                }
                let bodyStart = range.upperBound
                let currentBodyCount = buffer.count - bodyStart
                if currentBodyCount >= contentLength {
                    let body = buffer.subdata(in: bodyStart..<(bodyStart + contentLength))
                    let rawTarget = String(parts[1])
                    let targetParts = rawTarget.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
                    let path = String(targetParts[0])
                    var query: [String: String] = [:]
                    if targetParts.count == 2 {
                        for pair in targetParts[1].split(separator: "&") {
                            let kv = pair.split(separator: "=", maxSplits: 1)
                            if kv.count == 2 {
                                let k = String(kv[0]).removingPercentEncoding ?? String(kv[0])
                                let v = String(kv[1]).removingPercentEncoding ?? String(kv[1])
                                query[k] = v
                            }
                        }
                    }
                    completion(.request(HTTPRequest(method: method, path: path, query: query, headers: headers, body: body)))
                    return
                }
            }

            if isComplete || buffer.count > maxBody + 65536 {
                completion(.failure(status: 400, message: "Bad Request"))
                return
            }
            receiveHTTPRequest(conn: conn, accumulated: buffer, completion: completion)
        }
    }

    private nonisolated static func route(
        request: HTTPRequest,
        conn: NWConnection,
        session: SyncSession,
        documentProvider: @escaping @Sendable () async -> LedgerDocument?,
        statusProvider: @escaping @Sendable (String) async -> String?,
        onUpload: @escaping @Sendable (Data, String) async -> String?,
        onEvent: @escaping @Sendable (String) -> Void
    ) async {
        if request.method == "GET" && request.path == "/" {
            sendResponse(conn: conn, status: 200, contentType: "text/html; charset=utf-8", body: Data(portalHTML.utf8))
            return
        }

        // All API endpoints require matching 6-digit pairing code.
        let providedCode = request.headers["x-pair-code"] ?? ""
        guard providedCode == session.pairingCode else {
            let lockedOut = session.recordAuthFailure()
            let msg = lockedOut ? "{\"error\":\"配对码错误次数过多，服务已停止\"}" : "{\"error\":\"配对码不正确\"}"
            sendResponse(conn: conn, status: 401, contentType: "application/json; charset=utf-8", body: Data(msg.utf8))
            return
        }

        guard let phase = await statusProvider(request.query["id"] ?? "") else {
            sendResponse(conn: conn, status: 403, contentType: "text/plain", body: Data())
            return
        }
        switch (request.method, request.path) {
        case ("GET", "/api/status"):
            sendResponse(conn: conn, status: 200, contentType: "text/plain; charset=utf-8", body: Data(phase.utf8))
        case ("GET", "/api/summary"):
            guard let doc = await documentProvider() else {
                sendResponse(conn: conn, status: 403, contentType: "text/plain", body: Data())
                return
            }
            let now = Date()
            let today = LedgerDate.todayISO(now: now)
            let y = Calendar.current.component(.year, from: now)
            let m = Calendar.current.component(.month, from: now)
            let period = LedgerCalculator.periodSummary(year: y, month: m, in: doc, asOf: today)
            let netWorth = LedgerCalculator.netWorth(in: doc, asOf: today)
            let payload: [String: Any] = [
                "netWorth": netWorth,
                "txCount": doc.transactions.count,
                "accountCount": doc.accounts.count,
                "monthLabel": "\(y)年\(m)月",
                "monthIncome": period.income,
                "monthExpense": period.expense,
                "monthBalance": period.balance
            ]
            let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
            onEvent("电脑已配对连接")
            sendResponse(conn: conn, status: 200, contentType: "application/json; charset=utf-8", body: data)

        case ("GET", "/api/export.json"):
            guard let doc = await documentProvider() else {
                sendResponse(conn: conn, status: 403, contentType: "text/plain", body: Data())
                return
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            guard let data = try? encoder.encode(doc) else {
                sendResponse(conn: conn, status: 500, contentType: "text/plain; charset=utf-8", body: Data("导出失败".utf8))
                return
            }
            onEvent("电脑下载了 ledger.json")
            sendResponse(
                conn: conn,
                status: 200,
                contentType: "application/json; charset=utf-8",
                body: data,
                extraHeaders: [("Content-Disposition", "attachment; filename=\"ledger.json\"")]
            )

        case ("GET", "/api/export.xlsx"):
            guard let doc = await documentProvider() else {
                sendResponse(conn: conn, status: 403, contentType: "text/plain", body: Data())
                return
            }
            guard let data = try? XlsxCodec.build(document: doc) else {
                sendResponse(conn: conn, status: 500, contentType: "text/plain; charset=utf-8", body: Data("Excel 导出失败".utf8))
                return
            }
            onEvent("电脑下载了 Excel 账本")
            sendResponse(
                conn: conn,
                status: 200,
                contentType: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                body: data,
                extraHeaders: [("Content-Disposition", "attachment; filename=\"ledger-export.xlsx\"")]
            )

        case ("POST", "/api/upload"):
            let rawName = request.headers["x-filename"]?.removingPercentEncoding ?? "电脑上传账本.json"
            guard !request.body.isEmpty else {
                sendResponse(conn: conn, status: 400, contentType: "application/json; charset=utf-8", body: Data("{\"error\":\"文件内容为空\"}".utf8))
                return
            }
            guard let token = await onUpload(request.body, rawName) else {
                sendResponse(conn: conn, status: 422, contentType: "application/json; charset=utf-8", body: Data("{\"error\":\"解析失败或有导入待处理，请检查手机\"}".utf8))
                return
            }
            sendResponse(conn: conn, status: 200, contentType: "application/json; charset=utf-8", body: Data("{\"ok\":true,\"id\":\"\(token)\"}".utf8))

        default:
            sendResponse(conn: conn, status: 404, contentType: "text/plain; charset=utf-8", body: Data("Not Found".utf8))
        }
    }

    private nonisolated static func sendResponse(
        conn: NWConnection,
        status: Int,
        contentType: String,
        body: Data,
        extraHeaders: [(String, String)] = []
    ) {
        let reason: String = switch status {
        case 200: "OK"
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 403: "Forbidden"
        case 404: "Not Found"
        case 411: "Length Required"
        case 413: "Payload Too Large"
        case 422: "Unprocessable Content"
        case 501: "Not Implemented"
        default: "Internal Server Error"
        }
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n"
        for (k, v) in extraHeaders {
            head += "\(k): \(v)\r\n"
        }
        head += "\r\n"
        var out = Data(head.utf8)
        out.append(body)
        conn.send(content: out, isComplete: true, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    // MARK: - Device Name & Wi-Fi IP Detection

    private static func deviceDisplayName() -> String {
        #if os(macOS)
        return Host.current().localizedName ?? "Mac"
        #else
        return ProcessInfo.processInfo.hostName
            .replacingOccurrences(of: ".local", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #endif
    }

    private static func wifiIPv4Address() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var fallback: String?
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING)
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp && !isLoopback, let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: current.pointee.ifa_name)
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let bytes = host.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
                    let ip = String(decoding: bytes, as: UTF8.self)
                    if name == "en0" { return ip }
                    if fallback == nil { fallback = ip }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return fallback
    }

    // MARK: - Embedded PC Browser Portal HTML

    private nonisolated static let portalHTML = """
    <!DOCTYPE html>
    <html lang="zh-CN">
    <head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <title>记账 · 电脑局域网同步</title>
    <style>
    :root{color-scheme:light dark;--bg:#f2f5fa;--card:#ffffff;--ink:#1c1c1e;--muted:#6c737f;--accent:#007aff;--ok:#137333;--bad:#c62828}
    @media(prefers-color-scheme:dark){:root{--bg:#0f141e;--card:#1a202c;--ink:#f2f2f7;--muted:#a0a8b8}}
    *{box-sizing:border-box}body{margin:0;padding:32px 16px;font-family:-apple-system,"Segoe UI","PingFang SC",sans-serif;background:var(--bg);color:var(--ink)}
    .wrap{max-width:560px;margin:0 auto;display:flex;flex-direction:column;gap:16px}
    .card{background:var(--card);border-radius:22px;padding:22px;box-shadow:0 12px 32px rgba(0,0,0,.08)}
    h1{margin:0 0 6px;font-size:24px}p{margin:0;color:var(--muted);font-size:14px;line-height:1.5}
    .row{display:flex;gap:10px;margin-top:14px;flex-wrap:wrap}
    input[type=text]{flex:1;min-width:140px;padding:12px 14px;border-radius:14px;border:1px solid rgba(128,128,128,.3);font-size:20px;letter-spacing:6px;text-align:center;background:transparent;color:inherit}
    button,.btn{padding:11px 18px;border-radius:14px;border:0;background:var(--accent);color:#fff;font-size:14px;font-weight:600;cursor:pointer;text-decoration:none;display:inline-flex;align-items:center;justify-content:center}
    button.sec{background:rgba(0,122,255,.14);color:var(--accent)}
    .stats{display:grid;grid-template-columns:repeat(2,1fr);gap:12px;margin-top:14px}
    .stat{padding:12px;border-radius:14px;background:rgba(128,128,128,.08)}
    .stat small{display:block;color:var(--muted);font-size:12px}.stat b{font-size:20px;font-variant-numeric:tabular-nums}
    #msg{margin-top:12px;font-size:13px;font-weight:600}
    [hidden]{display:none!important}
    </style>
    </head>
    <body>
    <div class="wrap">
      <div class="card">
        <h1>记账 · 局域网同步</h1>
        <p>输入 iPhone 屏幕上显示的 6 位配对码，即可在电脑端导出备份或上传 JSON / Excel 到手机确认合并。</p>
        <div class="row">
          <input id="code" type="text" maxlength="6" placeholder="6位配对码" inputmode="numeric">
          <button onclick="connect()">连接手机</button>
        </div>
        <div id="msg"></div>
      </div>

      <div id="panel" class="card" hidden>
        <h2 style="margin:0 0 8px;font-size:18px">手机账本实时概览</h2>
        <div class="stats" id="stats"></div>
        <div class="row" style="margin-top:18px">
          <button onclick="dl('export.json')">下载 ledger.json</button>
          <button class="sec" onclick="dl('export.xlsx')">下载Excel 明细报表</button>
          <button class="sec" onclick="document.getElementById('file').click()">上传 JSON / Excel 到手机</button>
        </div>
        <input id="file" type="file" accept=".json,.xlsx" hidden onchange="upload(this).catch(()=>msg('上传中断，请在手机核对结果',true))">
      </div>
    </div>
    <script>
    let pair = "";
    const msg = (t, bad) => { const el = document.getElementById("msg"); el.textContent = t; el.style.color = bad ? "var(--bad)" : "var(--ok)"; };
    async function connect() {
      pair = document.getElementById("code").value.trim();
      const res = await fetch("/api/summary", { headers: { "X-Pair-Code": pair } });
      if (!res.ok) return msg("配对码不正确，请对照 iPhone 屏幕重新输入。", true);
      const d = await res.json();
      document.getElementById("panel").hidden = false;
      document.getElementById("stats").innerHTML = `
        <div class="stat"><small>总净资产</small><b>¥${Number(d.netWorth).toLocaleString("zh-CN")}</b></div>
        <div class="stat"><small>总流水 / 账户</small><b>${d.txCount} 笔 · ${d.accountCount} 卡</b></div>
        <div class="stat"><small>${d.monthLabel} 收入</small><b>¥${Number(d.monthIncome).toLocaleString("zh-CN")}</b></div>
        <div class="stat"><small>${d.monthLabel} 支出</small><b>¥${Number(d.monthExpense).toLocaleString("zh-CN")}</b></div>`;
      msg("已连接到手机账本。");
    }
    async function dl(endpoint) {
      const res = await fetch("/api/"+endpoint, {headers:{"X-Pair-Code":pair},cache:"no-store"});
      if(!res.ok) return msg("下载失败，请重新配对。",true);
      const link = document.createElement("a");
      link.href = URL.createObjectURL(await res.blob());
      link.download = endpoint.endsWith("json") ? "ledger.json" : "ledger-export.xlsx";
      link.click();
      setTimeout(()=>URL.revokeObjectURL(link.href),30000);
    }
    async function upload(input) {
      const file = input.files[0];
      input.value = "";
      if (!file) return;
      msg("正在上传到 iPhone…");
      const buf = await file.arrayBuffer();
      const res = await fetch("/api/upload", {
        method: "POST",
        headers: { "X-Pair-Code": pair, "X-Filename": encodeURIComponent(file.name) },
        body: buf
      });
      const json = await res.json().catch(() => ({}));
      if (!res.ok) return msg(json.error || "上传失败", true);
      msg("等待手机确认");
      try {
        for (let i=0;i<300;i++) {
          await new Promise(done => setTimeout(done, 1200));
          const check = await fetch("/api/status?id="+encodeURIComponent(json.id), {headers:{"X-Pair-Code":pair},cache:"no-store"});
          if (!check.ok) break;
          const phase = await check.text();
          if (phase === "等待手机确认") continue;
          if (phase === "已写入") await connect();
          return msg(phase,phase !== "已写入");
        }
      } catch (_) {}
      msg("会话结束或超时，请在手机核对结果。",true);
    }
    </script>
    </body>
    </html>
    """
}
