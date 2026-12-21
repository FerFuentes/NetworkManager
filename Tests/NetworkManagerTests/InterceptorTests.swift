import Foundation
import Testing
@testable import NetworkManager

struct InterceptorTests {
    @Test func interceptorsSeeEveryAttemptAndMayChangeTheRequest() async throws {
        struct Stamp: Interceptor {
            func prepare(_ request: URLRequest) async throws -> URLRequest {
                var stamped = request
                stamped.setValue("1", forHTTPHeaderField: "X-Stamp")
                return stamped
            }
        }
        let metrics = Recorder<RequestMetric>()
        let host = StubURLProtocol.register { _, count in count == 1 ? (500, [:], Data()) : (200, [:], json("{}")) }
        let client = Client(
            configuration: ClientConfiguration(
                baseURL: URL(string: "https://\(host)")!,
                retryPolicy: RetryPolicy(baseDelay: .milliseconds(1), jitter: false),
                interceptors: [Stamp(), LoggingInterceptor(logsBodies: true), MetricsInterceptor { metrics.append($0) }]
            ),
            session: StubURLProtocol.session()
        )
        _ = try await client.send(Endpoint<EmptyResponse>.get("/v1/foods", query: [URLQueryItem(name: "token", value: "s3cret")]))
        #expect(StubURLProtocol.requests(for: host).allSatisfy { $0.value(forHTTPHeaderField: "X-Stamp") == "1" })
        #expect(metrics.values.map(\.statusCode) == [500, 200])
        #expect(metrics.values.map(\.attempt) == [1, 2])
        #expect(metrics.values.map(\.failed) == [true, false])
        #expect(metrics.values.allSatisfy { $0.path == "/v1/foods" && $0.host == host })
    }

    @Test func redactsHeadersQueryAndJSONKeys() throws {
        let redactor = Redactor()
        #expect(redactor.redact(URL(string: "https://x.test/a?token=abc&page=2")) == "https://x.test/a?token=%3Credacted%3E&page=2")
        #expect(redactor.redact(["Authorization": "Bearer abc", "Accept": "json"]) == ["Authorization": "<redacted>", "Accept": "json"])
        let body = redactor.redact(body: json(#"{"user":{"password":"p","name":"Ana"},"items":[{"api_key":"k"}]}"#))
        #expect(body == #"{"items":[{"api_key":"<redacted>"}],"user":{"name":"Ana","password":"<redacted>"}}"#)
        #expect(redactor.redact(body: Data([0xFF, 0x00])) == "<2 bytes>")
    }

    @Test func requestDescriptionNeverCarriesSecrets() {
        var request = URLRequest(url: URL(string: "https://x.test/a?apikey=K1")!)
        request.setValue("Bearer T1", forHTTPHeaderField: "Authorization")
        request.httpBody = json(#"{"refresh_token":"R1"}"#)
        let line = Redactor().describe(request, includeBody: true)
        #expect(!line.contains("K1") && !line.contains("T1") && !line.contains("R1"))
    }
}
