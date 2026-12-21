import Foundation

/// Everything a ``Client`` shares across requests.
public struct ClientConfiguration: Sendable {
    /// The URL relative paths resolve against, such as `https://api.example.com`.
    public var baseURL: URL
    /// Headers sent with every request.
    public var headers: [String: String]
    /// Seconds before a request times out, unless its endpoint says otherwise.
    public var timeout: TimeInterval
    /// When to retry.
    public var retryPolicy: RetryPolicy
    /// Signs requests whose endpoint ``Endpoint/requiresAuthentication``.
    public var auth: (any AuthProvider)?
    /// Run in order for each attempt.
    public var interceptors: [any Interceptor]
    /// Builds the encoder for JSON bodies, so key and date strategies can be set.
    public var makeEncoder: @Sendable () -> JSONEncoder
    /// Builds the decoder for responses and error bodies.
    public var makeDecoder: @Sendable () -> JSONDecoder
    /// The type error bodies decode to; read it back with ``HTTPError/body(as:)``.
    public var errorBody: any (Decodable & Sendable).Type

    /// A configuration.
    public init(
        baseURL: URL,
        headers: [String: String] = [:],
        timeout: TimeInterval = 30,
        retryPolicy: RetryPolicy = .default,
        auth: (any AuthProvider)? = nil,
        interceptors: [any Interceptor] = [],
        encoder: @escaping @Sendable () -> JSONEncoder = { JSONEncoder() },
        decoder: @escaping @Sendable () -> JSONDecoder = { JSONDecoder() },
        errorBody: any (Decodable & Sendable).Type = ErrorResponse.self
    ) {
        self.baseURL = baseURL
        self.headers = headers
        self.timeout = timeout
        self.retryPolicy = retryPolicy
        self.auth = auth
        self.interceptors = interceptors
        self.makeEncoder = encoder
        self.makeDecoder = decoder
        self.errorBody = errorBody
    }
}

extension JSONEncoder {
    /// An encoder that writes `snake_case` keys and ISO 8601 dates.
    public static func snakeCaseISO8601() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension JSONDecoder {
    /// A decoder that reads `snake_case` keys and ISO 8601 dates.
    public static func snakeCaseISO8601() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
