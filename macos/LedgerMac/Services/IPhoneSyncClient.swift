import Foundation

public struct RemoteIPhoneSummary: Decodable, Sendable, Equatable {
    public let netWorth: Double
    public let txCount: Int
    public let accountCount: Int
    public let monthLabel: String
    public let monthIncome: Double
    public let monthExpense: Double
    public let monthBalance: Double
}

public enum IPhoneSyncError: LocalizedError, Sendable {
    case invalidURL
    case unauthorized
    case serverError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "iPhone 地址格式不正确（例如 http://192.168.1.20:54321）。"
        case .unauthorized: return "4 位配对码不正确，请对照 iPhone 屏幕重新输入。"
        case .serverError(let msg): return msg
        }
    }
}

/// Direct HTTP client from macOS to the iPhone app's on-demand `LanSyncServer`.
public enum IPhoneSyncClient {

    private static func normalizedBaseURL(_ raw: String) throws -> URL {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("/") { trimmed.removeLast() }
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "http://" + trimmed
        }
        guard let url = URL(string: trimmed), url.host != nil else {
            throw IPhoneSyncError.invalidURL
        }
        return url
    }

    public static func fetchSummary(serverAddress: String, pairingCode: String) async throws -> RemoteIPhoneSummary {
        let base = try normalizedBaseURL(serverAddress)
        let url = base.appendingPathComponent("api/summary")
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue(pairingCode.trimmingCharacters(in: .whitespaces), forHTTPHeaderField: "X-Pair-Code")

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw IPhoneSyncError.serverError("无响应")
        }
        if http.statusCode == 401 { throw IPhoneSyncError.unauthorized }
        guard http.statusCode == 200 else {
            throw IPhoneSyncError.serverError("iPhone 返回状态码 \(http.statusCode)")
        }
        return try JSONDecoder().decode(RemoteIPhoneSummary.self, from: data)
    }

    public static func pullJSON(serverAddress: String, pairingCode: String) async throws -> Data {
        let base = try normalizedBaseURL(serverAddress)
        let url = base.appendingPathComponent("api/export.json")
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue(pairingCode.trimmingCharacters(in: .whitespaces), forHTTPHeaderField: "X-Pair-Code")

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw IPhoneSyncError.serverError("无响应")
        }
        if http.statusCode == 401 { throw IPhoneSyncError.unauthorized }
        guard http.statusCode == 200 else {
            throw IPhoneSyncError.serverError("拉取失败（HTTP \(http.statusCode)）")
        }
        return data
    }

    public static func pushJSON(_ data: Data, serverAddress: String, pairingCode: String, filename: String = "Mac账本同步.json") async throws {
        let base = try normalizedBaseURL(serverAddress)
        let url = base.appendingPathComponent("api/upload")
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.httpBody = data
        req.setValue(pairingCode.trimmingCharacters(in: .whitespaces), forHTTPHeaderField: "X-Pair-Code")
        let encodedName = filename.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "ledger.json"
        req.setValue(encodedName, forHTTPHeaderField: "X-Filename")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (_, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw IPhoneSyncError.serverError("无响应")
        }
        if http.statusCode == 401 { throw IPhoneSyncError.unauthorized }
        guard http.statusCode == 200 else {
            throw IPhoneSyncError.serverError("推送失败（HTTP \(http.statusCode)）")
        }
    }
}
