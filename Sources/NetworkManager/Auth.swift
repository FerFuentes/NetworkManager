import Foundation

/// Adds credentials to requests. The client asks again with `refresh: true` once after a `401`, then retries.
public protocol AuthProvider: Sendable {
    /// `request` with credentials added. When `refresh` is true the last credentials were rejected: get new ones.
    func authorize(_ request: URLRequest, refresh: Bool) async throws -> URLRequest
}

/// Puts a token in a header, `Authorization: Bearer <token>` by default.
///
/// ```swift
/// let auth = BearerTokenProvider { forceRefresh in try await session.idToken(forceRefresh: forceRefresh) }
/// ```
///
/// Concurrent requests that all get a `401` each ask for a refresh; a token source that refreshes over the network
/// should share one refresh between them.
public struct BearerTokenProvider: AuthProvider {
    private let header: String
    private let prefix: String
    private let token: @Sendable (_ forceRefresh: Bool) async throws -> String

    /// A provider that reads the token from `token`, which gets `true` when the last token was rejected.
    public init(
        header: String = "Authorization",
        prefix: String = "Bearer ",
        token: @escaping @Sendable (_ forceRefresh: Bool) async throws -> String
    ) {
        self.header = header
        self.prefix = prefix
        self.token = token
    }

    public func authorize(_ request: URLRequest, refresh: Bool) async throws -> URLRequest {
        var signed = request
        signed.setValue(prefix + (try await token(refresh)), forHTTPHeaderField: header)
        return signed
    }
}
