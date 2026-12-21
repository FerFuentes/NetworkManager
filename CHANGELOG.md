# Changelog

All notable changes follow [Semantic Versioning](https://semver.org).

## 2.0.0

Rewritten for Swift 6 strict concurrency and typed throws. **Breaking.**

### Added
- `Client` (final class) and the `HTTPClient` protocol for fakes; `send(_:)` decodes, `data(for:)` returns raw bytes.
- `Endpoint<Response>` with `get`, `post`, `put`, `patch`, `delete` builders, per-request headers, timeout,
  authentication and idempotency flags; absolute URLs pass through.
- `RequestBody`: `.json`, `.data`, `.multipart`, `.form`.
- `ClientConfiguration`: base URL, headers, timeout, retry policy, auth, interceptors, encoder and decoder factories,
  error body type; `JSONEncoder.snakeCaseISO8601()` and `JSONDecoder.snakeCaseISO8601()`.
- `NetworkError` and `HTTPError` with status code, headers, raw and decoded error body.
- `RetryPolicy`: exponential backoff with jitter, `Retry-After`, idempotency-aware.
- `AuthProvider` and `BearerTokenProvider`, with one refresh after `401`.
- `Interceptor`, `LoggingInterceptor` (os.Logger, `Redactor`), `MetricsInterceptor`.
- `ImageLoader` with in-flight de-duplication, memory and `URLCache` disk caches.
- `MultipartFormData`; `Media` now has a public initializer.
- Tests, DocC catalog, CI, MIT license.

### Changed
- Minimum platforms: iOS 16 (was 13), watchOS 9; macOS 13 added.
- `RequestMethod` is now `HTTPMethod`; the old name remains as a deprecated alias.
- `EmptyResponse` has a public initializer; `ErrorResponse.message` is public and `code` was added.

### Deprecated
- `Encodable.toData()`: use `RequestBody.json(_:)`.

### Removed
- `Base`, the `Client` protocol and its `sendRequest` extensions, `RequestError`.
- Background download helpers (`sendRequest(delegate:endpoint:responseModel:)`, `getModelFromLocation`): use a
  background `URLSession` directly.
- `DebugLogger`, `LogLevel` and `print` logging.

### Migrating from 1.x

| 1.x | 2.0 |
|---|---|
| A type conforming to `Base` | `Endpoint<Response>`; `scheme` + `host` + `version` become `ClientConfiguration.baseURL`, `path` stays |
| `parameters` | `Endpoint.query` |
| `header` | `Endpoint.headers`, or `ClientConfiguration.headers` for every request |
| `body: Data?` | `RequestBody.json(value)` or `.data(_:contentType:)` |
| `createDataBody(withParameters:media:)` + `boundry` | `RequestBody.multipart(MultipartFormData(fields:media:))` |
| `authenticationHeders` | `ClientConfiguration.auth` (`BearerTokenProvider` or your own `AuthProvider`) |
| `onAuthenticationChallenge` | `AuthProvider.authorize(_:refresh:)` with `refresh: true`, called once after a `401` |
| `debugMode` | `ClientConfiguration.interceptors: [LoggingInterceptor()]` |
| `sendRequest(endpoint:responseModel:) -> Result<T, RequestError>` | `try await client.send(endpoint)`; wrap in `Result { }` if needed |
| `RequestError.badRequest(message)` | `NetworkError.http(error)`, `error.message` |
| `RequestError.unauthorized` | `NetworkError.http` with `statusCode == 401` |
| `RequestError.internetConnection` | `NetworkError.transport(URLError)` or `.timedOut` |
| `RequestError.decode` / `.unexpectedError` | `NetworkError.decoding(_:body:)` |
