import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The one network call connectors make. Tests substitute a stub.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

extension URLSession: HTTPTransport {
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }
}

extension HTTPTransport {
    /// Sends `request` and decodes a JSON body, throwing `SourceError.server` on non-2xx.
    public func json<Value: Decodable>(
        _ type: Value.Type,
        for request: URLRequest,
        decoder: JSONDecoder = JSONDecoder()
    ) async throws -> Value {
        let (data, response) = try await send(request)
        guard (200 ..< 300).contains(response.statusCode) else {
            throw SourceError.server(code: response.statusCode, message: String(data: data, encoding: .utf8))
        }
        return try decoder.decode(Value.self, from: data)
    }
}
