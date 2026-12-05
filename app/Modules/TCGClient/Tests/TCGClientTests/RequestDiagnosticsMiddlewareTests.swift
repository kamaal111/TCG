import Foundation
import HTTPTypes
import KamaalLogger
import OpenAPIRuntime
import Testing

@testable import TCGClient

@Suite("API request diagnostics")
struct RequestDiagnosticsMiddlewareTests {
    @Test(arguments: [
        ("/app-api/cards?query=private-search", "get/app-api/cards", "cards.list", 500),
        (
            "/app-api/collections/private-owner/pages/private-page",
            "get/app-api/collections/{collectionId}/pages/{pageId}",
            "collections.page",
            503
        ),
        ("/app-api/pricing/search?query=private-search", "get/app-api/pricing/search", "pricing.search", 429),
        ("/app-api/sets?query=private-search", "getAppApiSets", "sets.list", 503),
    ])
    func `Logs HTTP failures without reading the body or logging private request values`(
        path: String,
        operationID: String,
        operation: String,
        status: Int
    ) async throws {
        let holder = LogHolder(max: nil)
        let middleware = RequestDiagnosticsMiddleware(
            logger: KamaalLogger(from: Self.self, holder: holder),
            waitForSlowRequest: { try await Task.sleep(for: RequestDiagnosticsMiddleware.slowRequestThreshold) }
        )
        let baseURL = try #require(URL(string: "https://example.com"))
        let header = try #require(HTTPField.Name("tcg-request-id"))
        let result = try await middleware.intercept(
            HTTPRequest(method: .get, scheme: "https", authority: "example.com", path: path),
            body: nil,
            baseURL: baseURL,
            operationID: operationID
        ) { _, _, _ in
            (
                HTTPResponse(status: .init(code: status), headerFields: [header: "pricing-test-123"]),
                HTTPBody("private-body")
            )
        }
        let body = try await String(collecting: #require(result.1), upTo: 1000)
        let logs = await holder.logs
        let entry = try #require(logs.last)
        #expect(result.0.status.code == status)
        #expect(body == "private-body")
        #expect(entry.message == "api.request.failed")
        #expect(entry.hasLogFields(["operation": operation, "status": String(status)]))
        #expect(entry.fields().contains { $0.name == "duration_ms" })
        #expect(entry.hasLogFields(["request_id": "pricing-test-123"]))
        #expect(logs.first?.fields().contains { $0.name == "request_id" } == false)
        #expect(logs.allSatisfy { !$0.hasLogText("private") })
    }

    @Test(arguments: [
        (URLError.Code.notConnectedToInternet, "offline", "api.request.failed"),
        (.networkConnectionLost, "connection_lost", "api.request.failed"),
        (.cannotFindHost, "transport_failed", "api.request.failed"),
        (.cancelled, "cancelled", "api.request.cancelled"),
    ])
    func `Transport outcomes preserve their error and have no fabricated HTTP status`(
        code: URLError.Code,
        reason: String,
        event: String
    ) async throws {
        let holder = LogHolder(max: nil)
        let middleware = RequestDiagnosticsMiddleware(
            logger: KamaalLogger(from: Self.self, holder: holder),
            waitForSlowRequest: { try await Task.sleep(for: RequestDiagnosticsMiddleware.slowRequestThreshold) }
        )
        let baseURL = try #require(URL(string: "https://example.com"))
        await #expect(throws: URLError.self) {
            _ = try await middleware.intercept(
                HTTPRequest(method: .get, scheme: "https", authority: "example.com", path: "/app-api/cards"),
                body: nil,
                baseURL: baseURL,
                operationID: "read"
            ) { _, _, _ in
                throw URLError(code, userInfo: [NSLocalizedDescriptionKey: "private-error"])
            }
        }
        let logs = await holder.logs
        #expect(logs.map(\.message) == ["api.request.started", event])
        #expect(logs.last?.hasLogFields(["reason": reason, "status": "none"]) == true)
        #expect(logs.allSatisfy { !$0.hasLogText("private-error") })
        #expect(logs.allSatisfy { !$0.fields(includingPrivate: true).contains { $0.name == "request_id" } })
    }

    @Test
    func `Decoding failures include the response request ID and omit the decoding description`() async throws {
        let holder = LogHolder(max: nil)
        let header = try #require(HTTPField.Name("tcg-request-id"))
        let error = ClientError(
            operationID: "getAppApiSets",
            operationInput: (),
            response: HTTPResponse(status: .ok, headerFields: [header: "sets_test-123"]),
            causeDescription: "private-description",
            underlyingError: DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "private-payload"))
        )
        RequestDiagnosticsMiddleware.processingFailure(
            error,
            operation: "sets.list",
            logger: KamaalLogger(from: Self.self, holder: holder)
        )
        let logs = await holder.logs
        #expect(logs.contains { $0.hasLogFields(["reason": "decoding_failed", "request_id": "sets_test-123"]) })
        #expect(logs.allSatisfy { !$0.hasLogText("private-") })
    }

    @Test(arguments: [200, 304])
    func `Successful responses preserve the status and report receipt`(status: Int) async throws {
        let holder = LogHolder(max: nil)
        let middleware = RequestDiagnosticsMiddleware(
            logger: KamaalLogger(from: Self.self, holder: holder),
            waitForSlowRequest: { try await Task.sleep(for: RequestDiagnosticsMiddleware.slowRequestThreshold) }
        )
        let baseURL = try #require(URL(string: "https://example.com"))
        let header = try #require(HTTPField.Name("tcg-request-id"))
        let result = try await middleware.intercept(
            HTTPRequest(method: .get, scheme: "https", authority: "example.com", path: "/app-api/cards"),
            body: nil,
            baseURL: baseURL,
            operationID: "read"
        ) { _, _, _ in
            (HTTPResponse(status: .init(code: status), headerFields: [header: "cards_test-123"]), nil)
        }
        #expect(result.0.status.code == status)
        let logs = await holder.logs
        #expect(logs.map(\.message) == ["api.request.started", "api.request.response"])
        #expect(logs.last?.hasLogFields(["request_id": "cards_test-123"]) == true)
    }

    @Test(arguments: [nil, "", "Bearer secret", "duplicate, header", String(repeating: "a", count: 256)] as [String?])
    func `Missing or invalid server request IDs are omitted`(identifier: String?) async throws {
        let holder = LogHolder(max: nil)
        let middleware = RequestDiagnosticsMiddleware(
            logger: KamaalLogger(from: Self.self, holder: holder),
            waitForSlowRequest: { try await Task.sleep(for: RequestDiagnosticsMiddleware.slowRequestThreshold) }
        )
        let baseURL = try #require(URL(string: "https://example.com"))
        let header = try #require(HTTPField.Name("tcg-request-id"))
        _ = try await middleware.intercept(
            HTTPRequest(method: .get, scheme: "https", authority: "example.com", path: "/app-api/sets"),
            body: nil,
            baseURL: baseURL,
            operationID: "getAppApiSets"
        ) { _, _, _ in
            var response = HTTPResponse(status: .ok)
            response.headerFields[header] = identifier
            return (response, nil)
        }
        let logs = await holder.logs
        #expect(logs.map(\.message) == ["api.request.started", "api.request.response"])
        #expect(logs.allSatisfy { !$0.fields(includingPrivate: true).contains { $0.name == "request_id" } })
    }

    @Test
    func `Slow Sets request logs one waiting warning before the timeout with a matching attempt`() async throws {
        let holder = LogHolder(max: nil)
        let middleware = RequestDiagnosticsMiddleware(
            logger: KamaalLogger(from: Self.self, holder: holder),
            waitForSlowRequest: {}
        )
        let baseURL = try #require(URL(string: "https://example.com"))
        let context = RequestDiagnosticsMiddleware.Context(
            operation: "sets.list",
            fields: [.init("section", "in_progress", privacy: .public)]
        )
        await #expect(throws: URLError.self) {
            _ = try await RequestDiagnosticsMiddleware.$context.withValue(context) {
                try await middleware.intercept(
                    HTTPRequest(method: .get, scheme: "https", authority: "example.com", path: "/app-api/sets"),
                    body: nil,
                    baseURL: baseURL,
                    operationID: "getAppApiSets"
                ) { _, _, _ in
                    let clock = ContinuousClock()
                    let deadline = clock.now.advanced(by: .seconds(2))
                    while await holder.logs.count < 2 && clock.now < deadline {
                        await Task.yield()
                    }
                    throw URLError(.timedOut)
                }
            }
        }

        let logs = await holder.logs
        #expect(logs.map(\.message) == ["api.request.started", "api.request.waiting", "api.request.failed"])
        let start = try #require(logs.first)
        let id = try #require(start.fields().first { $0.name == "attempt_id" }?.value.displayText)
        #expect(
            logs.allSatisfy {
                $0.hasLogFields(["operation": "sets.list", "section": "in_progress", "attempt_id": id])
            }
        )
        #expect(logs.last?.hasLogFields(["reason": "timeout"]) == true)
    }
}
