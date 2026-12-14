import Foundation

public enum ProviderError: Error { case notCovered, badResponse(Int), badData }

public enum HTTP {
    public static func json(_ url: URL) async throws -> [String: Any] {
        guard let obj = try JSONSerialization.jsonObject(with: try await data(url)) as? [String: Any] else { throw ProviderError.badData }
        return obj
    }

    public static func data(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Bunnsuite/0.6", forHTTPHeaderField: "User-Agent") // MET Norway requires one
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { throw ProviderError.notCovered }
        guard code == 200 else { throw ProviderError.badResponse(code) }
        return data
    }

    public static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
}
