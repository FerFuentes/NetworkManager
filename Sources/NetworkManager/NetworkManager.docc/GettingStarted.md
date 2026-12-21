# Getting started

Configure a client, describe endpoints, handle errors, and load images.

## Add the package

```swift
.package(url: "https://github.com/FerFuentes/NetworkManager", from: "2.0.0")
```

## Configure a client

```swift
let client = Client(configuration: ClientConfiguration(
    baseURL: URL(string: "https://api.example.com")!,
    headers: ["X-Client": "ios"],
    timeout: 20,
    retryPolicy: .default,
    auth: BearerTokenProvider { forceRefresh in try await tokens.token(forceRefresh: forceRefresh) },
    interceptors: [LoggingInterceptor()],
    encoder: { .snakeCaseISO8601() },
    decoder: { .snakeCaseISO8601() }
))
```

## Describe endpoints

```swift
extension Endpoint where Response == [Meal] {
    static func meals(day: String) -> Self { .get("/v1/meals", query: [URLQueryItem(name: "day", value: day)]) }
}

let meals = try await client.send(.meals(day: "2026-12-21"))
let saved = try await client.send(Endpoint<Meal>.post("/v1/meals", body: newMeal))
_ = try await client.send(Endpoint<EmptyResponse>.delete("/v1/meals/42"))
```

A path starting with a scheme, such as `https://`, is used as is instead of being resolved against the base URL.

## Handle errors

```swift
do {
    let meal = try await client.send(Endpoint<Meal>.get("/v1/meals/42"))
} catch .http(let error) where error.statusCode == 404 {
    showMissing()
} catch {
    show(error.errorBody(as: ErrorResponse.self)?.message ?? error.localizedDescription)
}
```

Set ``ClientConfiguration/errorBody`` to your API's error type to read it back with ``HTTPError/body(as:)``.

## Retries, timeouts and cancellation

``RetryPolicy/default`` tries idempotent requests up to three times after transport errors and 408, 429, 500, 502,
503 and 504, waiting 0.5 s then 1 s with jitter. A 429 is retried for any method after its `Retry-After`. Mark a POST
that carries an idempotency key with ``Endpoint/isIdempotent``. Cancelling the calling task cancels the request and
any wait between retries.

## Authentication

``AuthProvider/authorize(_:refresh:)`` signs each request. After a `401` the client calls it once more with
`refresh: true` and retries; a second `401` is returned as ``NetworkError/http(_:)``. Set
``Endpoint/requiresAuthentication`` to `false` for public endpoints.

## Logging and metrics

``LoggingInterceptor`` writes to `os.Logger` with ``Redactor`` hiding auth headers, cookies, API keys and token or
password fields. ``MetricsInterceptor`` reports method, host, path, status, duration and attempt, never the query.

## Images

```swift
let image = await ImageLoader.shared.image(from: url)
```

Simultaneous requests for the same URL share one download; decoded images stay in memory and the bytes on disk.

## Test with fakes

Depend on ``HTTPClient`` and pass a fake, or give ``Client`` a `URLSession` whose configuration has a stub
`URLProtocol` in `protocolClasses`.
