import Foundation

/// A request and the type its response decodes to.
///
/// ```swift
/// let profile = try await client.send(Endpoint<Profile>.get("/v1/profile"))
/// let saved = try await client.send(Endpoint<Meal>.post("/v1/meals", body: meal))
/// ```
public struct Endpoint<Response: Decodable & Sendable>: Sendable {
    /// The HTTP method.
    public var method: HTTPMethod
    /// A path resolved against ``ClientConfiguration/baseURL``, or an absolute `https://` URL used as is.
    public var path: String
    /// Query items appended to the URL.
    public var query: [URLQueryItem]
    /// Headers for this request; they win over ``ClientConfiguration/headers``.
    public var headers: [String: String]
    /// The body, if any.
    public var body: RequestBody?
    /// Seconds before the request times out; `nil` uses ``ClientConfiguration/timeout``.
    public var timeout: TimeInterval?
    /// Whether the client's ``AuthProvider`` signs this request.
    public var requiresAuthentication: Bool
    /// Whether a failed attempt may be retried for transport errors and 5xx responses. Defaults to the method's
    /// ``HTTPMethod/isIdempotent``; set it for a POST that carries an idempotency key.
    public var isIdempotent: Bool

    /// An endpoint with every field spelled out.
    public init(
        method: HTTPMethod = .get,
        path: String,
        query: [URLQueryItem] = [],
        headers: [String: String] = [:],
        body: RequestBody? = nil,
        timeout: TimeInterval? = nil,
        requiresAuthentication: Bool = true,
        isIdempotent: Bool? = nil
    ) {
        self.method = method
        self.path = path
        self.query = query
        self.headers = headers
        self.body = body
        self.timeout = timeout
        self.requiresAuthentication = requiresAuthentication
        self.isIdempotent = isIdempotent ?? method.isIdempotent
    }

    /// A GET.
    public static func get(_ path: String, query: [URLQueryItem] = []) -> Endpoint {
        Endpoint(method: .get, path: path, query: query)
    }

    /// A POST with a JSON body.
    public static func post(_ path: String, body: some Encodable & Sendable) -> Endpoint {
        Endpoint(method: .post, path: path, body: .json(body))
    }

    /// A POST with any body, or none.
    public static func post(_ path: String, body: RequestBody? = nil) -> Endpoint {
        Endpoint(method: .post, path: path, body: body)
    }

    /// A PUT with a JSON body.
    public static func put(_ path: String, body: some Encodable & Sendable) -> Endpoint {
        Endpoint(method: .put, path: path, body: .json(body))
    }

    /// A PATCH with a JSON body.
    public static func patch(_ path: String, body: some Encodable & Sendable) -> Endpoint {
        Endpoint(method: .patch, path: path, body: .json(body))
    }

    /// A DELETE.
    public static func delete(_ path: String, query: [URLQueryItem] = []) -> Endpoint {
        Endpoint(method: .delete, path: path, query: query)
    }

    /// The same request with one more header.
    public func header(_ name: String, _ value: String) -> Endpoint {
        var copy = self
        copy.headers[name] = value
        return copy
    }
}

/// What a request carries.
public struct RequestBody: Sendable {
    /// The `Content-Type` header the body needs, if any.
    public let contentType: String?
    let encode: @Sendable (JSONEncoder) throws -> Data

    /// `value` as JSON, with the client's encoder.
    public static func json(_ value: some Encodable & Sendable) -> RequestBody {
        RequestBody(contentType: "application/json") { try $0.encode(value) }
    }

    /// Raw bytes.
    public static func data(_ data: Data, contentType: String) -> RequestBody {
        RequestBody(contentType: contentType) { _ in data }
    }

    /// A `multipart/form-data` body.
    public static func multipart(_ form: MultipartFormData) -> RequestBody {
        RequestBody(contentType: form.contentType) { _ in form.encoded() }
    }

    /// An `application/x-www-form-urlencoded` body.
    public static func form(_ fields: [(String, String)]) -> RequestBody {
        var components = URLComponents()
        components.queryItems = fields.map { URLQueryItem(name: $0.0, value: $0.1) }
        let encoded = (components.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
        return .data(Data(encoded.utf8), contentType: "application/x-www-form-urlencoded")
    }
}
