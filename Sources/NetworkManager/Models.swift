import Foundation

/// The response type for calls whose body is ignored, such as `204 No Content`.
public struct EmptyResponse: Codable, Sendable, Equatable {
    public init() {}
}

/// The error body most JSON APIs send: `{"message": "..."}`. The default for ``ClientConfiguration/errorBody``.
public struct ErrorResponse: Decodable, Sendable, Equatable {
    /// The server's message.
    public let message: String?
    /// The server's error code, when it sends one as `code` or `error`.
    public let code: String?

    public init(message: String?, code: String? = nil) {
        self.message = message
        self.code = code
    }

    private enum CodingKeys: String, CodingKey { case message, code, error }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        message = try container.decodeIfPresent(String.self, forKey: .message)
        code = try container.decodeIfPresent(String.self, forKey: .code)
            ?? (try? container.decodeIfPresent(String.self, forKey: .error))
    }
}

extension Encodable {
    /// The value as JSON with a default encoder, or `nil` when it cannot be encoded.
    @available(*, deprecated, message: "Use RequestBody.json(_:) so the client's encoder applies.")
    public func toData() -> Data? {
        try? JSONEncoder().encode(self)
    }
}
