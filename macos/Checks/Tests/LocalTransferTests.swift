import XCTest
@testable import LedgerMac

final class LocalTransferTests: XCTestCase {
    @MainActor func testLocalPairDownloadAndPendingUpload() async throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("mac23.json")
        let data = try Data(contentsOf:file)
        let fixture = try JSONDecoder().decode(LedgerDocument.self,from:data)
        let server = LanSyncServer()
        let dir = BookDirectoryManager.defaultRootDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "mac.sync." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName:suite))
        let state = AppState(store:LedgerStore(baseDirectory:dir),booksRootDirectory:dir,userDefaults:defaults)
        defer { server.stop(); defaults.removePersistentDomain(forName:suite); try? FileManager.default.removeItem(at:dir) }
        await state.loadInitialData()
        server.start(documentProvider:{ fixture },statusProvider: { id in
            await MainActor.run { state.canUseBook && !state.hideAmounts ? state.importStatus(id) : nil }
        },onUpload:{ data, name in
            do {
                try await state.stageImport(data:data,filename:name,fromNetwork:true)
                return await MainActor.run { state.pendingImport?.id.uuidString }
            } catch { return nil }
        })
        for _ in 0..<80 where !server.isRunning { try await Task.sleep(for:.milliseconds(50)) }
        XCTAssertTrue(server.isRunning,server.statusMessage)
        let url = server.serverURLString, code = server.pairingCode
        XCTAssertEqual(code.count,6)
        guard url.hasPrefix("http://127.0.0.1:") else { XCTFail("Only local tests are supported");return }
        let response = try await IPhoneSyncClient.fetchSummary(serverAddress:url,pairingCode:code)
        XCTAssertEqual(response.txCount,3)
        let raw = try await IPhoneSyncClient.pullJSON(serverAddress:url,pairingCode:code)
        let downloaded = try JSONDecoder().decode(LedgerDocument.self,from:raw)
        XCTAssertEqual(downloaded,fixture)
        try await IPhoneSyncClient.pushJSON(raw,serverAddress:url,pairingCode:code)
        let pending = try XCTUnwrap(state.pendingImport)
        XCTAssertTrue(state.document.transactions.isEmpty)
        XCTAssertEqual(pending.incoming.transactions.count,3)
        XCTAssertEqual(state.importStatus(pending.id.uuidString),"等待 Mac 确认")
        await state.applyPendingImport(mode:.merge)
        XCTAssertEqual(state.document.transactions.count,3)
        XCTAssertEqual(state.importStatus(pending.id.uuidString),"已写入")
        state.hideAmounts = true
        do {
            try await state.stageImport(data:data,filename:"模拟上传.json",fromNetwork:true)
            XCTFail("隐藏金额应关闭网络导入")
        } catch { XCTAssertNil(state.pendingImport) }
        server.stop()
        XCTAssertFalse(server.isRunning)
        XCTAssertTrue(server.pairingCode.isEmpty)
    }

    @MainActor func testLanSyncRejectsSmugglingAndLocksOutAfterTenFailures() async throws {
        let server = LanSyncServer()
        defer { server.stop() }
        server.start(
            documentProvider: { .empty() },
            statusProvider: { _ in "等待 Mac 确认" },
            onUpload: { _, _ in nil }
        )
        for _ in 0..<80 where !server.isRunning { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(server.isRunning)
        let baseURL = server.serverURLString
        let port = try XCTUnwrap(URL(string: baseURL)?.port)

        // Helper sending raw HTTP bytes over loopback socket and returning first response status line
        func rawStatus(_ rawHTTP: String) throws -> String {
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = UInt16(port).bigEndian
            addr.sin_addr.s_addr = inet_addr("127.0.0.1")
            let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
            XCTAssertGreaterThanOrEqual(fd, 0)
            defer { Darwin.close(fd) }
            let rc = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            XCTAssertEqual(rc, 0)
            let bytes = Array(rawHTTP.utf8)
            _ = bytes.withUnsafeBufferPointer { Darwin.send(fd, $0.baseAddress, $0.count, 0) }
            var buf = [UInt8](repeating: 0, count: 512)
            let n = Darwin.recv(fd, &buf, buf.count, 0)
            let reply = n > 0 ? String(decoding: buf.prefix(n), as: UTF8.self) : ""
            return reply.components(separatedBy: "\r\n").first ?? ""
        }

        // 1. Transfer-Encoding must be rejected with 400
        let teStatus = try rawStatus("POST /api/upload HTTP/1.1\r\nHost: 127.0.0.1\r\nTransfer-Encoding: chunked\r\nX-Pair-Code: \(server.pairingCode)\r\n\r\n0\r\n\r\n")
        XCTAssertTrue(teStatus.contains("400"), "Expected 400 for Transfer-Encoding, got: \(teStatus)")

        // 2. POST without Content-Length must be rejected with 400
        let noLenStatus = try rawStatus("POST /api/upload HTTP/1.1\r\nHost: 127.0.0.1\r\nX-Pair-Code: \(server.pairingCode)\r\n\r\n{}")
        XCTAssertTrue(noLenStatus.contains("400"), "Expected 400 for missing POST Content-Length, got: \(noLenStatus)")

        // 3. 10 consecutive wrong pairing codes trigger 429 lockout and stop server
        let summaryURL = try XCTUnwrap(URL(string: "\(baseURL)/api/summary"))
        for attempt in 1...10 {
            var req = URLRequest(url: summaryURL)
            req.setValue("000000", forHTTPHeaderField: "X-Pair-Code")
            let (_, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if attempt < 10 {
                XCTAssertEqual(code, 401)
            } else {
                XCTAssertEqual(code, 429)
            }
        }
        for _ in 0..<40 where server.isRunning { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(server.isRunning)
        XCTAssertTrue(server.pairingCode.isEmpty)
    }
}
