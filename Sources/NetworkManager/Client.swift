import Foundation

/// Sends requests. ``Client`` is the real one; tests pass a fake that conforms.
public protocol HTTPClient: Sendable {
    /// Sends `endpoint` and decodes its response.
    func send<Response>(_ endpoint: Endpoint<Response>) async throws(NetworkError) -> Response
    /// Sends `endpoint` and returns the raw 2xx body and response, for callers that decode themselves.
    func data<Response>(for endpoint: Endpoint<Response>) async throws(NetworkError) -> (Data, HTTPURLResponse)
}

/// An async/await HTTP client for JSON APIs: typed endpoints, retries with backoff, a token hook with one refresh on
/// `401`, interceptors, timeouts and cancellation.
///
/// ```swift
/// let client = Client(configuration: ClientConfiguration(
///     baseURL: URL(string: "https://api.example.com")!,
///     auth: BearerTokenProvider { _ in try await tokens.current() },
///     interceptors: [LoggingInterceptor()]
/// ))
/// let meals = try await client.send(Endpoint<[Meal]>.get("/v1/meals"))
/// ```
public final class Client: HTTPClient {
    /// The shared settings.
    public let configuration: ClientConfiguration
    private let session: URLSession

    /// A client; `session` defaults to an ephemeral one, and tests pass one with a stub `URLProtocol`.
    public init(configuration: ClientConfiguration, session: URLSession = URLSession(configuration: .ephemeral)) {
        self.configuration = configuration
        self.session = session
    }

    public func send<Response>(_ endpoint: Endpoint<Response>) async throws(NetworkError) -> Response {
        let (data, _) = try await data(for: endpoint)
        return try decode(Response.self, from: data)
    }

    public func data<Response>(for endpoint: Endpoint<Response>) async throws(NetworkError) -> (Data, HTTPURLResponse) {
        let request = try makeRequest(for: endpoint)
        let policy = configuration.retryPolicy
        var attempt = 1
        var refreshed = false
        while true {
            if Task.isCancelled { throw .cancelled }
            let prepared = try await prepare(request, endpoint: endpoint, refresh: refreshed)
            let outcome = await exchange(prepared, attempt: attempt)
            switch outcome {
            case .success(let data, let response) where (200..<300).contains(response.statusCode):
                return (data, response)
            case .success(_, let response) where response.statusCode == 401 && canRefresh(endpoint) && !refreshed:
                refreshed = true
            case .success(let data, let response):
                guard policy.shouldRetry(statusCode: response.statusCode, isIdempotent: endpoint.isIdempotent, attempt: attempt) else {
                    throw .http(httpError(response, data: data))
                }
                let retryAfter = RetryPolicy.retryAfter(response.value(forHTTPHeaderField: "Retry-After"))
                try await wait(policy.delay(afterAttempt: attempt, retryAfter: retryAfter))
                attempt += 1
            case .failure(let error):
                guard policy.shouldRetry(error: error, isIdempotent: endpoint.isIdempotent, attempt: attempt) else { throw error }
                try await wait(policy.delay(afterAttempt: attempt))
                attempt += 1
            }
        }
    }

    private enum Outcome {
        case success(Data, HTTPURLResponse)
        case failure(NetworkError)
    }

    func makeRequest<Response>(for endpoint: Endpoint<Response>) throws(NetworkError) -> URLRequest {
        let resolved: URL?
        if let absolute = URL(string: endpoint.path), absolute.scheme != nil {
            resolved = absolute
        } else {
            resolved = configuration.baseURL.appending(path: endpoint.path)
        }
        guard let resolved, var components = URLComponents(url: resolved, resolvingAgainstBaseURL: true) else {
            throw .invalidURL(endpoint.path)
        }
        if !endpoint.query.isEmpty {
            components.queryItems = (components.queryItems ?? []) + endpoint.query
        }
        guard let url = components.url else { throw .invalidURL(endpoint.path) }

        var request = URLRequest(url: url, timeoutInterval: endpoint.timeout ?? configuration.timeout)
        request.httpMethod = endpoint.method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body = endpoint.body {
            do {
                request.httpBody = try body.encode(configuration.makeEncoder())
            } catch {
                throw .encoding(String(describing: error))
            }
            if let contentType = body.contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        }
        for (name, value) in configuration.headers.merging(endpoint.headers, uniquingKeysWith: { $1 }) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }

    private func canRefresh<Response>(_ endpoint: Endpoint<Response>) -> Bool {
        configuration.auth != nil && endpoint.requiresAuthentication
    }

    private func prepare<Response>(
        _ request: URLRequest,
        endpoint: Endpoint<Response>,
        refresh: Bool
    ) async throws(NetworkError) -> URLRequest {
        var prepared = request
        if endpoint.requiresAuthentication, let auth = configuration.auth {
            do {
                prepared = try await auth.authorize(prepared, refresh: refresh)
            } catch {
                throw error is CancellationError ? .cancelled : .authentication(String(describing: error))
            }
        }
        for interceptor in configuration.interceptors {
            do {
                prepared = try await interceptor.prepare(prepared)
            } catch {
                throw NetworkError(error)
            }
        }
        return prepared
    }

    private func exchange(_ request: URLRequest, attempt: Int) async -> Outcome {
        let clock = ContinuousClock()
        let start = clock.now
        let outcome: Outcome
        var received: (Data, HTTPURLResponse)?
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse {
                received = (data, http)
                outcome = .success(data, http)
            } else {
                outcome = .failure(.nonHTTPResponse)
            }
        } catch {
            outcome = .failure(NetworkError(error))
        }
        var failure: NetworkError?
        if case .failure(let error) = outcome { failure = error }
        let record = Exchange(
            request: request,
            response: received?.1,
            data: received?.0,
            error: failure,
            attempt: attempt,
            duration: clock.now - start
        )
        for interceptor in configuration.interceptors {
            await interceptor.didFinish(record)
        }
        return outcome
    }

    private func wait(_ delay: Duration) async throws(NetworkError) {
        do {
            try await Task.sleep(for: delay)
        } catch {
            throw .cancelled
        }
    }

    func httpError(_ response: HTTPURLResponse, data: Data) -> HTTPError {
        let headers = Dictionary(
            response.allHeaderFields.compactMap { key, value in (key as? String).map { ($0, "\(value)") } },
            uniquingKeysWith: { $1 }
        )
        let body = try? configuration.makeDecoder().decode(configuration.errorBody, from: data)
        return HTTPError(statusCode: response.statusCode, headers: headers, data: data, body: body)
    }

    func decode<Response: Decodable>(_ type: Response.Type, from data: Data) throws(NetworkError) -> Response {
        if let empty = EmptyResponse() as? Response { return empty }
        if let raw = data as? Response { return raw }
        do {
            return try configuration.makeDecoder().decode(Response.self, from: data)
        } catch {
            throw .decoding(String(describing: error), body: data)
        }
    }
}
