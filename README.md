# NetworkManager

An async/await HTTP client for JSON APIs and an image loader, in Swift 6 with strict concurrency.

- Typed `Endpoint<Response>`, JSON with configurable encoder and decoder strategies, multipart and form bodies
- Typed `NetworkError` that keeps the status code, headers, raw body and decoded error body
- Retries with exponential backoff for idempotent requests, `429 Retry-After`, timeouts, cancellation
- Auth hook: an async token provider, refreshed once on `401`
- Interceptors for logging (secrets redacted) and metrics
- `ImageLoader`: memory and disk cache, one download per URL in flight
- Protocol-based (`HTTPClient`) for fakes; tests stub `URLProtocol`

**Platforms:** iOS 16, watchOS 9, macOS 13.

## Install

```swift
.package(url: "https://github.com/FerFuentes/NetworkManager", from: "2.0.0")
```

## Use

```swift
import NetworkManager

let client = Client(configuration: ClientConfiguration(
    baseURL: URL(string: "https://api.example.com")!,
    auth: BearerTokenProvider { forceRefresh in try await tokens.token(forceRefresh: forceRefresh) },
    interceptors: [LoggingInterceptor()],
    decoder: { .snakeCaseISO8601() }
))

let meals = try await client.send(Endpoint<[Meal]>.get("/v1/meals"))

do {
    _ = try await client.send(Endpoint<Meal>.post("/v1/meals", body: meal))
} catch {
    print(error.statusCode, error.errorBody(as: ErrorResponse.self)?.message)
}

let image = await ImageLoader.shared.image(from: photoURL)
```

Full documentation: build the DocC catalog with `swift package generate-documentation`, or open the package in Xcode
and choose Product > Build Documentation. Start with *Getting started*.

## Migrating from 1.x

2.0 replaces the `Base` and `Client` protocols and `RequestError`. See
[CHANGELOG.md](CHANGELOG.md#migrating-from-1x).

## License

MIT. See [LICENSE](LICENSE).
