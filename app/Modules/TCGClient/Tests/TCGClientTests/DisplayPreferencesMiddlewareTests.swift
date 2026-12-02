import Foundation
import HTTPTypes
import OpenAPIRuntime
import Synchronization
import Testing

@testable import TCGClient

struct DisplayPreferencesMiddlewareTests {
    @Test
    func `Sends the current locale as a language tag on each request`() async throws {
        let current = Mutex((locale: "nl_NL", timeZone: "Europe/Amsterdam"))
        let middleware = DisplayPreferencesMiddleware { current.withLock { $0 } }
        let dutch = try await requestHeaders(using: middleware, supplied: [:])

        current.withLock { $0 = ("en_NL", "America/New_York") }
        let english = try await requestHeaders(using: middleware, supplied: [:])

        let timeZone = try #require(HTTPField.Name("TCG-Time-Zone"))
        #expect(dutch[.acceptLanguage] == "nl-NL")
        #expect(dutch[timeZone] == "Europe/Amsterdam")
        #expect(english[.acceptLanguage] == "en-NL")
        #expect(english[timeZone] == "America/New_York")
    }

    @Test
    func `Preserves an explicitly supplied language header`() async throws {
        let middleware = DisplayPreferencesMiddleware { ("en_US", "America/New_York") }
        let timeZone = try #require(HTTPField.Name("TCG-Time-Zone"))
        let headers = try await requestHeaders(
            using: middleware,
            supplied: [.acceptLanguage: "de-DE,nl-NL;q=0.5", timeZone: "Europe/Amsterdam"]
        )
        #expect(headers[.acceptLanguage] == "de-DE,nl-NL;q=0.5")
        #expect(headers[timeZone] == "Europe/Amsterdam")
    }

    private func requestHeaders(
        using middleware: DisplayPreferencesMiddleware,
        supplied: HTTPFields
    ) async throws -> HTTPFields {
        let baseURL = try #require(URL(string: "https://example.com"))
        let request = HTTPRequest(
            method: .get,
            scheme: "https",
            authority: "example.com",
            path: "/app-api/pricing/search",
            headerFields: supplied
        )
        let (response, _) = try await middleware.intercept(
            request,
            body: nil,
            baseURL: baseURL,
            operationID: "get/app-api/pricing/search"
        ) { request, _, _ in
            (HTTPResponse(status: .ok, headerFields: request.headerFields), nil)
        }
        return response.headerFields
    }
}
