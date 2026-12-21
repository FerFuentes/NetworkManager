# ``NetworkManager``

An async/await HTTP client for JSON APIs, and an image loader with memory and disk caches.

## Overview

``Client`` sends typed ``Endpoint``s, encodes and decodes JSON with the strategies you configure, retries with
backoff, signs requests through an ``AuthProvider`` and refreshes once on `401`, and reports each attempt to
``Interceptor``s. Failures are a typed ``NetworkError`` that keeps the status code and the decoded error body.
``ImageLoader`` downloads remote images once and caches them.

## Topics

### Essentials

- <doc:GettingStarted>
- ``Client``
- ``HTTPClient``
- ``ClientConfiguration``

### Requests

- ``Endpoint``
- ``HTTPMethod``
- ``RequestBody``
- ``MultipartFormData``
- ``Media``
- ``EmptyResponse``

### Errors

- ``NetworkError``
- ``HTTPError``
- ``ErrorResponse``

### Reliability

- ``RetryPolicy``
- ``AuthProvider``
- ``BearerTokenProvider``

### Observing

- ``Interceptor``
- ``Exchange``
- ``LoggingInterceptor``
- ``MetricsInterceptor``
- ``RequestMetric``
- ``Redactor``

### Images

- ``ImageLoader``
