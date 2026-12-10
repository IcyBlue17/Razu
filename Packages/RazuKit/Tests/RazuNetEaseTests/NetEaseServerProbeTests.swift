import Foundation
import RazuCore
@testable import RazuNetEase
import Testing

struct NetEaseServerProbeTests {
    @Test func readsTheServerVersion() async throws {
        let transport = StubTransport()
        transport.responses["/inner/version"] = Data(#"{"code":200,"data":{"version":"4.29.7"}}"#.utf8)
        let probe = try NetEaseServerProbe(serverURL: #require(URL(string: "https://nas.local:3000")), transport: transport)

        let result = try await probe.run()

        #expect(result.version == "4.29.7")
        #expect(result.latency >= .zero)
    }

    @Test func failsWhenTheServerIsMissing() async throws {
        let probe = try NetEaseServerProbe(serverURL: #require(URL(string: "https://nas.local:3000")), transport: StubTransport())
        await #expect(throws: (any Error).self) { try await probe.run() }
    }
}
