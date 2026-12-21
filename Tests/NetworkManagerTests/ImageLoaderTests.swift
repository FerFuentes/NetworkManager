import Foundation
import Testing
@testable import NetworkManager

struct ImageLoaderTests {
    private func loader() -> ImageLoader {
        ImageLoader(directoryName: "ImageLoaderTests-\(UUID().uuidString)", configuration: StubURLProtocol.configuration())
    }

    @Test func identicalRequestsInFlightShareOneDownload() async throws {
        let host = StubURLProtocol.register { _, _ in
            Thread.sleep(forTimeInterval: 0.2)
            return (200, ["Content-Type": "image/png"], Data([9, 9]))
        }
        let images = loader()
        let url = URL(string: "https://\(host)/a.png")!
        async let first = images.data(from: url)
        async let second = images.data(from: url)
        async let third = images.data(from: url)
        let results = try await [first, second, third]
        #expect(results.allSatisfy { $0 == Data([9, 9]) })
        #expect(StubURLProtocol.requests(for: host).count == 1)
    }

    @Test func failedDownloadKeepsTheStatus() async throws {
        let host = StubURLProtocol.register { _, _ in (404, [:], Data()) }
        do {
            _ = try await loader().data(from: URL(string: "https://\(host)/missing.png")!)
            Issue.record("Expected 404")
        } catch {
            #expect(error.statusCode == 404)
        }
    }

    @Test func removeAllClearsCaches() async throws {
        let host = StubURLProtocol.register { _, _ in (200, ["Cache-Control": "max-age=600"], Data([1])) }
        let images = loader()
        let url = URL(string: "https://\(host)/b.png")!
        _ = try await images.data(from: url)
        await images.removeAll()
        _ = try await images.data(from: url)
        #expect(StubURLProtocol.requests(for: host).count == 2)
    }
}
