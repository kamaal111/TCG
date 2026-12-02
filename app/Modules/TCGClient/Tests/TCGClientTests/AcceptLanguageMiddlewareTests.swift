import Foundation
import HTTPTypes
import OpenAPIRuntime
import Synchronization
import Testing

@testable import TCGClient

struct AcceptLanguageMiddlewareTests {
    @Test
    func `Sends the current locale as a language tag on each request`() async throws {
        let locale = Mutex("nl_NL")
        let middleware = AcceptLanguageMiddleware { locale.withLock { $0 } }
        let dutch = try await requestLanguage(using: middleware, header: nil)

        locale.withLock { $0 = "en_NL" }
        let english = try await requestLanguage(using: middleware, header: nil)

        #expect(dutch == "nl-NL")
        #expect(english == "en-NL")
    }

    @Test
    func `Preserves an explicitly supplied language header`() async throws {
        let middleware = AcceptLanguageMiddleware { "en_US" }
        let language = try await requestLanguage(using: middleware, header: "de-DE,nl-NL;q=0.5")
        #expect(language == "de-DE,nl-NL;q=0.5")
    }

    private func requestLanguage(using middleware: AcceptLanguageMiddleware, header: String?) async throws -> String? {
        let baseURL = try #require(URL(string: "https://example.com"))
        var request = HTTPRequest(
            method: .get,
            scheme: "https",
            authority: "example.com",
            path: "/app-api/pricing/search"
        )
        request.headerFields[.acceptLanguage] = header
        let (response, _) = try await middleware.intercept(
            request,
            body: nil,
            baseURL: baseURL,
            operationID: "get/app-api/pricing/search"
        ) { request, _, _ in
            (HTTPResponse(status: .ok, headerFields: request.headerFields), nil)
        }
        return response.headerFields[.acceptLanguage]
    }
}
