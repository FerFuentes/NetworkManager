import Foundation

/// Hides secrets in what gets logged: header values, query items and JSON body keys whose names look sensitive.
public struct Redactor: Sendable {
    /// Lowercased header names whose values are hidden.
    public var headers: Set<String>
    /// Lowercased query item and JSON key names whose values are hidden.
    public var keys: Set<String>
    /// What replaces a hidden value.
    public var mask: String

    /// A redactor; the defaults cover auth headers, cookies, API keys, tokens and passwords.
    public init(
        headers: Set<String> = ["authorization", "proxy-authorization", "cookie", "set-cookie", "x-api-key", "apikey", "api-key"],
        keys: Set<String> = ["token", "access_token", "refresh_token", "id_token", "key", "api_key", "apikey", "password", "secret", "client_secret"],
        mask: String = "<redacted>"
    ) {
        self.headers = Set(headers.map { $0.lowercased() })
        self.keys = Set(keys.map { $0.lowercased() })
        self.mask = mask
    }

    /// `url` with sensitive query values hidden.
    public func redact(_ url: URL?) -> String {
        guard let url else { return "<no url>" }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false), let items = components.queryItems else {
            return url.absoluteString
        }
        components.queryItems = items.map { keys.contains($0.name.lowercased()) ? URLQueryItem(name: $0.name, value: mask) : $0 }
        return components.string ?? url.absoluteString
    }

    /// `headers` with sensitive values hidden.
    public func redact(_ headers: [String: String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: headers.map { ($0.key, self.headers.contains($0.key.lowercased()) ? mask : $0.value) })
    }

    /// A JSON body with sensitive keys hidden at any depth; a body that is not JSON is summarised by its size.
    public func redact(body: Data) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: body, options: [.fragmentsAllowed]) else {
            return "<\(body.count) bytes>"
        }
        let cleaned = scrub(object)
        guard let data = try? JSONSerialization.data(withJSONObject: cleaned, options: [.sortedKeys, .fragmentsAllowed]) else {
            return "<\(body.count) bytes>"
        }
        return String(bytes: data, encoding: .utf8) ?? "<\(body.count) bytes>"
    }

    func describe(_ request: URLRequest, includeBody: Bool) -> String {
        var line = "\(request.httpMethod ?? "GET") \(redact(request.url))"
        let headers = redact(request.allHTTPHeaderFields ?? [:])
        if !headers.isEmpty {
            line += " " + headers.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", ")
        }
        if includeBody, let body = request.httpBody { line += " body: \(redact(body: body))" }
        return line
    }

    func describe(_ exchange: Exchange, includeBody: Bool) -> String {
        let milliseconds = Int(exchange.duration / .milliseconds(1))
        let outcome = exchange.response.map { "\($0.statusCode)" } ?? "failed: \(exchange.error?.localizedDescription ?? "unknown")"
        var line = "\(outcome) \(exchange.request.httpMethod ?? "GET") \(redact(exchange.request.url)) \(milliseconds) ms"
        line += " try \(exchange.attempt)"
        if let data = exchange.data {
            line += includeBody ? " body: \(redact(body: data))" : " \(data.count) bytes"
        }
        return line
    }

    private func scrub(_ value: Any) -> Any {
        if let dictionary = value as? [String: Any] {
            return Dictionary(uniqueKeysWithValues: dictionary.map { key, value in
                (key, keys.contains(key.lowercased()) ? mask : scrub(value))
            })
        }
        if let array = value as? [Any] { return array.map(scrub) }
        return value
    }
}
