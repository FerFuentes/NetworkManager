import Foundation
import Testing
@testable import NetworkManager

private struct Meal: Codable, Sendable, Equatable {
    let mealName: String
    let eatenAt: Date
}

private struct APIProblem: Decodable, Sendable, Equatable {
    let title: String
    let detail: String
}

private func client(
    host: String,
    retry: RetryPolicy = RetryPolicy(baseDelay: .milliseconds(1), jitter: false),
    auth: (any AuthProvider)? = nil,
    interceptors: [any Interceptor] = [],
    timeout: TimeInterval = 5,
    errorBody: any (Decodable & Sendable).Type = ErrorResponse.self
) -> Client {
    Client(
        configuration: ClientConfiguration(
            baseURL: URL(string: "https://\(host)/api")!,
            headers: ["X-App": "tests"],
            timeout: timeout,
            retryPolicy: retry,
            auth: auth,
            interceptors: interceptors,
            encoder: { .snakeCaseISO8601() },
            decoder: { .snakeCaseISO8601() },
            errorBody: errorBody
        ),
        session: StubURLProtocol.session()
    )
}

struct ClientTests {
    @Test(.needsStubbedWritesOrErrors) func buildsTheRequestAndDecodesWithConfiguredStrategies() async throws {
        let host = StubURLProtocol.register { _, _ in
            (200, ["Content-Type": "application/json"], json(#"{"meal_name":"Oats","eaten_at":"2026-12-21T08:00:00Z"}"#))
        }
        let meal = Meal(mealName: "Oats", eatenAt: Date(timeIntervalSince1970: 1_798_272_000))
        let saved = try await client(host: host).send(
            Endpoint<Meal>.post("/v1/meals", body: meal).header("X-Trace", "abc")
        )
        #expect(saved.mealName == "Oats")
        let request = try #require(StubURLProtocol.requests(for: host).first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/api/v1/meals")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "X-App") == "tests")
        #expect(request.value(forHTTPHeaderField: "X-Trace") == "abc")
        let body = try #require(request.httpBody.flatMap { String(bytes: $0, encoding: .utf8) })
        #expect(body.contains(#""meal_name":"Oats""#))
        #expect(body.contains("eaten_at"))
    }

    @Test(.needsStubbedWritesOrErrors) func appendsQueryAndAcceptsAbsoluteURLs() async throws {
        let host = StubURLProtocol.register { _, _ in (204, [:], Data()) }
        let api = client(host: host)
        _ = try await api.send(Endpoint<EmptyResponse>.get("/v1/foods", query: [URLQueryItem(name: "q", value: "rice & beans")]))
        _ = try await api.send(Endpoint<EmptyResponse>.delete("https://\(host)/elsewhere"))
        let requests = StubURLProtocol.requests(for: host)
        #expect(requests[0].url?.query == "q=rice%20%26%20beans")
        #expect(requests[1].url?.path == "/elsewhere")
        #expect(requests[1].httpMethod == "DELETE")
    }

    @Test func keepsStatusAndDecodedErrorBody() async throws {
        let host = StubURLProtocol.register { _, _ in (422, ["X-Request-Id": "r1"], json(#"{"message":"Too salty","code":"salt"}"#)) }
        do {
            _ = try await client(host: host).send(Endpoint<Meal>.get("/v1/meals/1"))
            Issue.record("Expected an HTTP error")
        } catch {
            #expect(error.statusCode == 422)
            guard case .http(let http) = error else {
                Issue.record("Expected .http, got \(error)")
                return
            }
            #expect(http.message == "Too salty")
            #expect(http.body(as: ErrorResponse.self)?.code == "salt")
            #expect(http.headers["X-Request-Id"] == "r1")
            #expect(StubURLProtocol.requests(for: host).count == 1)
        }
    }

    @Test func decodesACustomErrorBodyType() async throws {
        let host = StubURLProtocol.register { _, _ in (400, [:], json(#"{"title":"Bad","detail":"No date"}"#)) }
        do {
            _ = try await client(host: host, errorBody: APIProblem.self).send(Endpoint<Meal>.get("/x"))
            Issue.record("Expected an HTTP error")
        } catch {
            #expect(error.errorBody(as: APIProblem.self) == APIProblem(title: "Bad", detail: "No date"))
        }
    }

    @Test func badSuccessBodyIsADecodingError() async throws {
        let host = StubURLProtocol.register { _, _ in (200, [:], json(#"{"nope":1}"#)) }
        do {
            _ = try await client(host: host).send(Endpoint<Meal>.get("/x"))
            Issue.record("Expected a decoding error")
        } catch {
            guard case .decoding(_, let body) = error else {
                Issue.record("Got \(error)")
                return
            }
            #expect(body == json(#"{"nope":1}"#))
        }
    }

    @Test func rawDataIsReturnedUndecoded() async throws {
        let host = StubURLProtocol.register { _, _ in (200, [:], Data([1, 2, 3])) }
        #expect(try await client(host: host).send(Endpoint<Data>.get("/blob")) == Data([1, 2, 3]))
    }

    @Test func retriesIdempotentRequestsOn5xx() async throws {
        let host = StubURLProtocol.register { _, count in count < 3 ? (503, [:], Data()) : (200, [:], json("[]")) }
        let meals = try await client(host: host).send(Endpoint<[Meal]>.get("/v1/meals"))
        #expect(meals.isEmpty)
        #expect(StubURLProtocol.requests(for: host).count == 3)
    }

    @Test func givesUpAfterMaxAttempts() async throws {
        let host = StubURLProtocol.register { _, _ in (500, [:], Data()) }
        await #expect(throws: NetworkError.self) {
            try await client(host: host).send(Endpoint<EmptyResponse>.get("/x"))
        }
        #expect(StubURLProtocol.requests(for: host).count == 3)
    }

    @Test(.needsStubbedWritesOrErrors) func doesNotRetryAPostOn5xx() async throws {
        let host = StubURLProtocol.register { _, _ in (503, [:], Data()) }
        _ = try? await client(host: host).send(Endpoint<EmptyResponse>.post("/v1/meals"))
        #expect(StubURLProtocol.requests(for: host).count == 1)
    }

    @Test(.needsStubbedWritesOrErrors) func retriesAPostMarkedIdempotent() async throws {
        let host = StubURLProtocol.register { _, count in count == 1 ? (502, [:], Data()) : (204, [:], Data()) }
        var endpoint = Endpoint<EmptyResponse>.post("/v1/meals")
        endpoint.isIdempotent = true
        _ = try await client(host: host).send(endpoint)
        #expect(StubURLProtocol.requests(for: host).count == 2)
    }

    @Test(.needsStubbedWritesOrErrors) func honoursRetryAfterOn429EvenForPost() async throws {
        let host = StubURLProtocol.register { _, count in count == 1 ? (429, ["Retry-After": "0"], Data()) : (204, [:], Data()) }
        _ = try await client(host: host).send(Endpoint<EmptyResponse>.post("/v1/meals"))
        #expect(StubURLProtocol.requests(for: host).count == 2)
    }

    @Test(.needsStubbedWritesOrErrors) func retriesTransportErrorsForGet() async throws {
        let host = StubURLProtocol.register { _, count in
            if count == 1 { throw URLError(.networkConnectionLost) }
            return (204, [:], Data())
        }
        _ = try await client(host: host).send(Endpoint<EmptyResponse>.get("/x"))
        #expect(StubURLProtocol.requests(for: host).count == 2)
    }

    @Test(.needsStubbedWritesOrErrors) func transportErrorsAreTyped() async throws {
        let host = StubURLProtocol.register { _, _ in throw URLError(.notConnectedToInternet) }
        do {
            _ = try await client(host: host, retry: .none).send(Endpoint<EmptyResponse>.get("/x"))
            Issue.record("Expected a transport error")
        } catch {
            guard case .transport(let urlError) = error else {
                Issue.record("Got \(error)")
                return
            }
            #expect(urlError.code == .notConnectedToInternet)
        }
    }

    @Test func cancellationStopsRetries() async throws {
        let host = StubURLProtocol.register { _, _ in (503, [:], Data()) }
        let api = client(host: host, retry: RetryPolicy(maxAttempts: 5, baseDelay: .seconds(10), jitter: false))
        let task = Task { try await api.send(Endpoint<EmptyResponse>.get("/x")) }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        let result = await task.result
        guard case .failure(let error as NetworkError) = result, case .cancelled = error else {
            Issue.record("Expected .cancelled, got \(result)")
            return
        }
        #expect(StubURLProtocol.requests(for: host).count == 1)
    }

    @Test func endpointTimeoutReachesTheRequest() async throws {
        let host = StubURLProtocol.register { _, _ in (204, [:], Data()) }
        var endpoint = Endpoint<EmptyResponse>.get("/x")
        endpoint.timeout = 3
        let request = try client(host: host, timeout: 9).makeRequest(for: endpoint)
        #expect(request.timeoutInterval == 3)
        #expect(try client(host: host, timeout: 9).makeRequest(for: Endpoint<EmptyResponse>.get("/x")).timeoutInterval == 9)
    }

    @Test(.needsStubbedWritesOrErrors) func encodesMultipartBodies() async throws {
        let host = StubURLProtocol.register { _, _ in (204, [:], Data()) }
        let form = MultipartFormData(
            fields: [("title", "Lunch")],
            media: [Media(key: "photo", fileName: "a.jpg", data: Data("JPEG".utf8), mimeType: "image/jpeg")],
            boundary: "XYZ"
        )
        _ = try await client(host: host).send(Endpoint<EmptyResponse>.post("/upload", body: .multipart(form)))
        let request = try #require(StubURLProtocol.requests(for: host).first)
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "multipart/form-data; boundary=XYZ")
        let body = String(bytes: try #require(request.httpBody), encoding: .utf8)
        #expect(body == "--XYZ\r\nContent-Disposition: form-data; name=\"title\"\r\n\r\nLunch\r\n--XYZ\r\nContent-Disposition: form-data; name=\"photo\"; filename=\"a.jpg\"\r\nContent-Type: image/jpeg\r\n\r\nJPEG\r\n--XYZ--\r\n")
    }

    @Test func encodesFormBodies() throws {
        let body = RequestBody.form([("a", "1 2"), ("b", "x+y")])
        #expect(body.contentType == "application/x-www-form-urlencoded")
        #expect(String(bytes: try body.encode(JSONEncoder()), encoding: .utf8) == "a=1%202&b=x%2By")
    }

    @Test func protocolIsFakeable() async throws {
        struct Fake: HTTPClient {
            func send<Response>(_ endpoint: Endpoint<Response>) async throws(NetworkError) -> Response {
                throw .http(HTTPError(statusCode: 404))
            }
            func data<Response>(for endpoint: Endpoint<Response>) async throws(NetworkError) -> (Data, HTTPURLResponse) {
                throw .cancelled
            }
        }
        let api: any HTTPClient = Fake()
        await #expect(throws: NetworkError.self) { try await api.send(Endpoint<EmptyResponse>.get("/x")) }
    }
}
