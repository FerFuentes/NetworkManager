import Foundation
import Testing
@testable import NetworkManager

struct AuthTests {
    private func client(host: String, auth: any AuthProvider) -> Client {
        Client(
            configuration: ClientConfiguration(baseURL: URL(string: "https://\(host)")!, retryPolicy: .none, auth: auth),
            session: StubURLProtocol.session()
        )
    }

    @Test func signsRequestsWithTheToken() async throws {
        let host = StubURLProtocol.register { _, _ in (204, [:], Data()) }
        _ = try await client(host: host, auth: BearerTokenProvider { _ in "abc" }).send(Endpoint<EmptyResponse>.get("/me"))
        #expect(StubURLProtocol.requests(for: host).first?.value(forHTTPHeaderField: "Authorization") == "Bearer abc")
    }

    @Test func refreshesOnceAfter401() async throws {
        let refreshes = Recorder<Bool>()
        let host = StubURLProtocol.register { request, _ in
            request.value(forHTTPHeaderField: "Authorization") == "Bearer fresh" ? (204, [:], Data()) : (401, [:], Data())
        }
        let auth = BearerTokenProvider { force in
            refreshes.append(force)
            return force ? "fresh" : "stale"
        }
        _ = try await client(host: host, auth: auth).send(Endpoint<EmptyResponse>.get("/me"))
        #expect(refreshes.values == [false, true])
        #expect(StubURLProtocol.requests(for: host).count == 2)
    }

    @Test func secondUnauthorizedIsReturned() async throws {
        let host = StubURLProtocol.register { _, _ in (401, [:], json(#"{"message":"expired"}"#)) }
        do {
            _ = try await client(host: host, auth: BearerTokenProvider { _ in "t" }).send(Endpoint<EmptyResponse>.get("/me"))
            Issue.record("Expected 401")
        } catch {
            #expect(error.statusCode == 401)
            #expect(StubURLProtocol.requests(for: host).count == 2)
        }
    }

    @Test func publicEndpointsSkipAuth() async throws {
        let host = StubURLProtocol.register { _, _ in (401, [:], Data()) }
        var endpoint = Endpoint<EmptyResponse>.get("/public")
        endpoint.requiresAuthentication = false
        _ = try? await client(host: host, auth: BearerTokenProvider { _ in "t" }).send(endpoint)
        let requests = StubURLProtocol.requests(for: host)
        #expect(requests.count == 1)
        #expect(requests.first?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func tokenFailureIsAnAuthenticationError() async throws {
        struct NoSession: Error {}
        let host = StubURLProtocol.register { _, _ in (204, [:], Data()) }
        do {
            _ = try await client(host: host, auth: BearerTokenProvider { _ -> String in throw NoSession() }).send(Endpoint<EmptyResponse>.get("/me"))
            Issue.record("Expected an authentication error")
        } catch {
            guard case .authentication = error else {
                Issue.record("Got \(error)")
                return
            }
            #expect(StubURLProtocol.requests(for: host).isEmpty)
        }
    }
}
