import Foundation
import os
import Testing

/// Answers requests from a per-host script, so tests run in parallel without sharing stubs.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest, Int) throws -> (Int, [String: String], Data)

    private struct Route {
        var handler: Handler
        var requests: [URLRequest] = []
    }

    private static let routes = OSAllocatedUnfairLock(initialState: [String: Route]())

    /// A host routed to `handler`, which gets each request and its number from 1.
    static func register(_ handler: @escaping Handler) -> String {
        let host = "stub-\(UUID().uuidString.lowercased()).test"
        routes.withLock { $0[host] = Route(handler: handler) }
        return host
    }

    static func requests(for host: String) -> [URLRequest] {
        routes.withLock { $0[host]?.requests ?? [] }
    }

    static func session() -> URLSession {
        URLSession(configuration: configuration())
    }

    static func configuration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return configuration
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var body = request
        if body.httpBody == nil, let stream = request.httpBodyStream {
            body.httpBody = Self.read(stream)
        }
        let recorded = body
        let host = request.url?.host ?? ""
        let found: (Handler, Int)? = Self.routes.withLock { routes in
            guard var route = routes[host] else { return nil }
            route.requests.append(recorded)
            routes[host] = route
            return (route.handler, route.requests.count)
        }
        guard let (handler, count) = found else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        do {
            let (status, headers, data) = try handler(recorded, count)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .allowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

func json(_ string: String) -> Data { Data(string.utf8) }

/// Collects values from concurrent code.
final class Recorder<Value: Sendable>: Sendable {
    private let storage = OSAllocatedUnfairLock(initialState: [Value]())
    func append(_ value: Value) { storage.withLock { $0.append(value) } }
    var values: [Value] { storage.withLock { $0 } }
}

#if os(watchOS)
private let runsOnWatchOS = true
#else
private let runsOnWatchOS = false
#endif

extension Trait where Self == ConditionTrait {
    /// Skips a test on watchOS, where `URLSession` hands only GET and HEAD requests to a custom `URLProtocol` and
    /// retries a failed one on the real network, so ``StubURLProtocol`` cannot answer other methods or stub errors.
    /// The test still runs on macOS and iOS, which share the code under test.
    static var needsStubbedWritesOrErrors: Self {
        .disabled(if: runsOnWatchOS, "watchOS URLSession bypasses URLProtocol for non-GET requests and failed loads")
    }
}
