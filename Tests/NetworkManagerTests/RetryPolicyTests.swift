import Foundation
import Testing
@testable import NetworkManager

struct RetryPolicyTests {
    @Test func backoffDoublesAndCaps() {
        let policy = RetryPolicy(baseDelay: .seconds(1), maxDelay: .seconds(5), jitter: false)
        #expect(policy.delay(afterAttempt: 1) == .seconds(1))
        #expect(policy.delay(afterAttempt: 2) == .seconds(2))
        #expect(policy.delay(afterAttempt: 3) == .seconds(4))
        #expect(policy.delay(afterAttempt: 4) == .seconds(5))
        #expect(policy.delay(afterAttempt: 1, retryAfter: .seconds(60)) == .seconds(5))
    }

    @Test func jitterStaysWithinHalfToFull() {
        let policy = RetryPolicy(baseDelay: .seconds(2), jitter: true)
        for _ in 0..<50 {
            let delay = policy.delay(afterAttempt: 1)
            #expect(delay >= .seconds(1) && delay <= .seconds(2))
        }
    }

    @Test func readsRetryAfterInSecondsAndDates() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(RetryPolicy.retryAfter("7") == .seconds(7))
        #expect(RetryPolicy.retryAfter("Mon, 12 Jan 1970 13:47:00 GMT", now: now) == .seconds(20))
        #expect(RetryPolicy.retryAfter("soon") == nil)
        #expect(RetryPolicy.retryAfter(nil) == nil)
    }

    @Test func decidesWhatToRetry() {
        let policy = RetryPolicy.default
        #expect(policy.shouldRetry(statusCode: 503, isIdempotent: true, attempt: 1))
        #expect(!policy.shouldRetry(statusCode: 503, isIdempotent: false, attempt: 1))
        #expect(policy.shouldRetry(statusCode: 429, isIdempotent: false, attempt: 1))
        #expect(!policy.shouldRetry(statusCode: 404, isIdempotent: true, attempt: 1))
        #expect(!policy.shouldRetry(statusCode: 503, isIdempotent: true, attempt: 3))
        #expect(policy.shouldRetry(error: .timedOut, isIdempotent: true, attempt: 1))
        #expect(!policy.shouldRetry(error: .cancelled, isIdempotent: true, attempt: 1))
        #expect(!policy.shouldRetry(error: .transport(URLError(.badServerResponse)), isIdempotent: true, attempt: 1))
        #expect(!RetryPolicy.none.shouldRetry(statusCode: 503, isIdempotent: true, attempt: 1))
    }

    @Test func methodsKnowIdempotency() {
        #expect(HTTPMethod.get.isIdempotent && HTTPMethod.put.isIdempotent && HTTPMethod.delete.isIdempotent)
        #expect(!HTTPMethod.post.isIdempotent && !HTTPMethod.patch.isIdempotent)
        #expect(HTTPMethod(rawValue: "get") == .get)
    }
}
