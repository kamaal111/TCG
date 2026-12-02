import Foundation
import HTTPTypes
import OpenAPIRuntime

struct AcceptLanguageMiddleware: ClientMiddleware {
    let localeIdentifier: @Sendable () -> String

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID _: String,
        next: @concurrent @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var request = request
        if request.headerFields[.acceptLanguage] == nil {
            request.headerFields[.acceptLanguage] = Locale(identifier: localeIdentifier()).identifier(.bcp47)
        }
        return try await next(request, body, baseURL)
    }
}
