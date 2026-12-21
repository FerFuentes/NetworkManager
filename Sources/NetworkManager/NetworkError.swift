import Foundation

/// Why a request failed.
public enum NetworkError: Error, Sendable {
    /// The endpoint's path and the base URL do not make a valid URL.
    case invalidURL(String)
    /// The body could not be encoded.
    case encoding(String)
    /// The request never got a response: no connection, DNS, TLS and the like.
    case transport(URLError)
    /// The request took longer than its timeout.
    case timedOut
    /// The calling task was cancelled.
    case cancelled
    /// The server answered outside 2xx.
    case http(HTTPError)
    /// A 2xx body did not decode to the expected type.
    case decoding(String, body: Data)
    /// The ``AuthProvider`` could not supply credentials.
    case authentication(String)
    /// The response was not HTTP.
    case nonHTTPResponse

    /// The HTTP status code, when the server answered.
    public var statusCode: Int? {
        if case .http(let error) = self { return error.statusCode }
        return nil
    }

    /// The decoded error body, when the server answered and it decoded as ``ClientConfiguration/errorBody``.
    public func errorBody<T>(as type: T.Type) -> T? {
        if case .http(let error) = self { return error.body(as: type) }
        return nil
    }

    init(_ error: any Error) {
        if let error = error as? NetworkError {
            self = error
        } else if error is CancellationError {
            self = .cancelled
        } else if let error = error as? URLError {
            switch error.code {
            case .cancelled: self = .cancelled
            case .timedOut: self = .timedOut
            default: self = .transport(error)
            }
        } else {
            self = .transport(URLError(.unknown, userInfo: [NSUnderlyingErrorKey: error]))
        }
    }
}

extension NetworkError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url): "Invalid URL: \(url)"
        case .encoding(let reason): "The request body could not be encoded: \(reason)"
        case .transport(let error): error.localizedDescription
        case .timedOut: "The request timed out."
        case .cancelled: "The request was cancelled."
        case .http(let error): error.message ?? "The server answered \(error.statusCode)."
        case .decoding(let reason, _): "The response could not be decoded: \(reason)"
        case .authentication(let reason): "Credentials could not be obtained: \(reason)"
        case .nonHTTPResponse: "The response was not HTTP."
        }
    }
}

/// A response outside 2xx, with everything the server sent.
public struct HTTPError: Error, Sendable {
    /// The status code.
    public let statusCode: Int
    /// The response headers.
    public let headers: [String: String]
    /// The raw body.
    public let data: Data
    /// The body decoded as ``ClientConfiguration/errorBody``, or `nil` when it did not decode.
    public let body: (any Sendable)?

    /// An error, mostly useful for tests and fakes.
    public init(statusCode: Int, headers: [String: String] = [:], data: Data = Data(), body: (any Sendable)? = nil) {
        self.statusCode = statusCode
        self.headers = headers
        self.data = data
        self.body = body
    }

    /// The decoded body as `type`, or `nil`.
    public func body<T>(as type: T.Type) -> T? { body as? T }

    /// The server's message, when the body decoded as ``ErrorResponse``.
    public var message: String? { body(as: ErrorResponse.self)?.message }
}
