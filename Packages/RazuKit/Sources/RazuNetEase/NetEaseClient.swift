import Foundation
import RazuCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A thin client for a self-hosted NeteaseCloudMusicApi server.
///
/// The server keeps the encryption and request signing; Razu only speaks its JSON API.
/// The login cookie travels in the `Cookie` header and is never stored in the database.
struct NetEaseClient: Sendable {
    var serverURL: URL
    var transport: any HTTPTransport
    var cookie: @Sendable () -> String?

    func get<Value: Decodable>(
        _ path: String,
        _ query: [String: String] = [:],
        as type: Value.Type = Value.self
    ) async throws -> Value {
        var components = URLComponents(
            url: serverURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        )!
        // `timestamp` defeats the server's response cache for account-specific calls.
        var items = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        items.append(URLQueryItem(name: "timestamp", value: String(Int(Date.now.timeIntervalSince1970 * 1000))))
        components.queryItems = items

        var request = URLRequest(url: components.url!)
        if let cookie = cookie(), !cookie.isEmpty {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }

        let (data, response) = try await transport.send(request)
        let status = try? JSONDecoder().decode(NetEaseDTO.Status.self, from: data)
        if let status, status.code != 200, !Self.passthroughCodes.contains(status.code) {
            if status.code == 301 {
                throw SourceError.notSignedIn
            }
            throw SourceError.server(code: status.code, message: status.message ?? status.msg)
        }
        guard (200 ..< 300).contains(response.statusCode) || status?.code == 200 else {
            throw SourceError.server(code: response.statusCode, message: String(data: data, encoding: .utf8))
        }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    /// QR login reports progress through non-200 codes that are not errors.
    private static let passthroughCodes: Set<Int> = [800, 801, 802, 803]
}
