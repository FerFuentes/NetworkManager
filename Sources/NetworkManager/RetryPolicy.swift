import Foundation

/// When and how long to wait before trying a failed request again.
///
/// Idempotent requests (see ``Endpoint/isIdempotent``) are retried after transport errors and the
/// ``retryableStatusCodes``, with exponential backoff. A `429 Too Many Requests` is retried for any method, since the
/// server did not process it, waiting as long as its `Retry-After` header says, up to ``maxDelay``.
public struct RetryPolicy: Sendable, Equatable {
    /// Tries in total, the first included. `1` never retries.
    public var maxAttempts: Int
    /// The wait before the first retry; each later retry waits twice as long as the previous one.
    public var baseDelay: Duration
    /// The longest wait, for backoff and `Retry-After` alike.
    public var maxDelay: Duration
    /// Status codes worth retrying for idempotent requests.
    public var retryableStatusCodes: Set<Int>
    /// Whether to spread backoff waits randomly between half and all of their length.
    public var jitter: Bool

    /// A policy.
    public init(
        maxAttempts: Int = 3,
        baseDelay: Duration = .milliseconds(500),
        maxDelay: Duration = .seconds(30),
        retryableStatusCodes: Set<Int> = [408, 429, 500, 502, 503, 504],
        jitter: Bool = true
    ) {
        self.maxAttempts = max(1, maxAttempts)
        self.baseDelay = baseDelay
        self.maxDelay = maxDelay
        self.retryableStatusCodes = retryableStatusCodes
        self.jitter = jitter
    }

    /// Three tries, 0.5 s then 1 s apart, with jitter.
    public static let `default` = RetryPolicy()
    /// One try, no retries.
    public static let none = RetryPolicy(maxAttempts: 1)

    /// Whether a response with `statusCode` on try number `attempt` should be tried again.
    public func shouldRetry(statusCode: Int, isIdempotent: Bool, attempt: Int) -> Bool {
        guard attempt < maxAttempts, retryableStatusCodes.contains(statusCode) else { return false }
        return isIdempotent || statusCode == 429
    }

    /// Whether a transport failure on try number `attempt` should be tried again.
    public func shouldRetry(error: NetworkError, isIdempotent: Bool, attempt: Int) -> Bool {
        guard attempt < maxAttempts, isIdempotent else { return false }
        switch error {
        case .timedOut: return true
        case .transport(let error):
            return [.networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost,
                    .dnsLookupFailed, .timedOut].contains(error.code)
        default: return false
        }
    }

    /// How long to wait after try number `attempt` failed. A server's `Retry-After` wins over backoff.
    public func delay(afterAttempt attempt: Int, retryAfter: Duration? = nil) -> Duration {
        if let retryAfter { return min(retryAfter, maxDelay) }
        let backoff = min(baseDelay * (1 << min(max(attempt - 1, 0), 30)), maxDelay)
        return jitter ? backoff * Double.random(in: 0.5...1) : backoff
    }

    /// The wait a `Retry-After` header asks for, in seconds or as an HTTP date; `nil` when absent or unreadable.
    public static func retryAfter(_ value: String?, now: Date = .now) -> Duration? {
        guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        if let seconds = Double(value) { return .seconds(max(0, seconds)) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: value) else { return nil }
        return .seconds(max(0, date.timeIntervalSince(now)))
    }
}
