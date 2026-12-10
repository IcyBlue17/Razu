import Foundation
import RazuCore

/// Checks that an address points at a working NeteaseCloudMusicApi server, for the setup sheet.
public struct NetEaseServerProbe: Sendable {
    public struct Result: Hashable, Sendable {
        public var latency: Duration
        public var version: String?

        public init(latency: Duration, version: String?) {
            self.latency = latency
            self.version = version
        }
    }

    private struct VersionResponse: Decodable {
        struct Payload: Decodable {
            var version: String?
        }

        var data: Payload?
    }

    private let client: NetEaseClient

    public init(serverURL: URL, transport: any HTTPTransport) {
        client = NetEaseClient(serverURL: serverURL, transport: transport, cookie: { nil })
    }

    /// Asks the server for its version and times the round trip.
    public func run() async throws -> Result {
        let clock = ContinuousClock()
        let start = clock.now
        let response = try await client.get("inner/version", as: VersionResponse.self)
        return Result(latency: clock.now - start, version: response.data?.version)
    }
}
