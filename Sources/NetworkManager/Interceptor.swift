import Foundation
import os

/// Sees every attempt: may change a request before it is sent, and hears how it went. Use it for logging, metrics
/// or extra headers.
public protocol Interceptor: Sendable {
    /// The request to send, after authentication. The default sends it unchanged.
    func prepare(_ request: URLRequest) async throws -> URLRequest
    /// Called once per attempt, retries included.
    func didFinish(_ exchange: Exchange) async
}

extension Interceptor {
    public func prepare(_ request: URLRequest) async throws -> URLRequest { request }
    public func didFinish(_ exchange: Exchange) async {}
}

/// One attempt at a request and its outcome.
public struct Exchange: Sendable {
    /// The request as sent.
    public let request: URLRequest
    /// The response, when one came.
    public let response: HTTPURLResponse?
    /// The body, when one came.
    public let data: Data?
    /// The failure, when the attempt did not get a response.
    public let error: NetworkError?
    /// The try number, from 1.
    public let attempt: Int
    /// How long the attempt took.
    public let duration: Duration
}

/// Logs each attempt to `os.Logger` with secrets redacted: one line for the request, one for the outcome. Bodies are
/// logged only when ``logsBodies`` is on, with sensitive JSON keys redacted.
public struct LoggingInterceptor: Interceptor {
    private let logger: Logger
    private let redactor: Redactor
    /// Whether request and response bodies are logged.
    public let logsBodies: Bool

    /// A logger under `subsystem` and `category`.
    public init(
        subsystem: String = "NetworkManager",
        category: String = "http",
        redactor: Redactor = Redactor(),
        logsBodies: Bool = false
    ) {
        self.logger = Logger(subsystem: subsystem, category: category)
        self.redactor = redactor
        self.logsBodies = logsBodies
    }

    public func prepare(_ request: URLRequest) async throws -> URLRequest {
        let line = redactor.describe(request, includeBody: logsBodies)
        logger.debug("→ \(line, privacy: .public)")
        return request
    }

    public func didFinish(_ exchange: Exchange) async {
        let line = redactor.describe(exchange, includeBody: logsBodies)
        if exchange.error != nil || (exchange.response?.statusCode ?? 0) >= 400 {
            logger.error("← \(line, privacy: .public)")
        } else {
            logger.debug("← \(line, privacy: .public)")
        }
    }
}

/// Reports one ``RequestMetric`` per attempt, with the path but never the query string, headers or body.
public struct MetricsInterceptor: Interceptor {
    private let record: @Sendable (RequestMetric) -> Void

    /// Calls `record` once per attempt.
    public init(_ record: @escaping @Sendable (RequestMetric) -> Void) {
        self.record = record
    }

    public func didFinish(_ exchange: Exchange) async {
        record(RequestMetric(
            method: exchange.request.httpMethod ?? "GET",
            host: exchange.request.url?.host ?? "",
            path: exchange.request.url?.path ?? "",
            statusCode: exchange.response?.statusCode,
            duration: exchange.duration,
            attempt: exchange.attempt,
            bytesReceived: exchange.data?.count ?? 0,
            failed: exchange.error != nil || (exchange.response?.statusCode ?? 0) >= 400
        ))
    }
}

/// What ``MetricsInterceptor`` reports.
public struct RequestMetric: Sendable, Equatable {
    public let method: String
    public let host: String
    public let path: String
    public let statusCode: Int?
    public let duration: Duration
    public let attempt: Int
    public let bytesReceived: Int
    public let failed: Bool
}
