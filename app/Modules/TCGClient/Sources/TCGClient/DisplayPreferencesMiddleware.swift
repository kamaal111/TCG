import Foundation
import HTTPTypes
import OpenAPIRuntime

struct DisplayPreferencesMiddleware: ClientMiddleware {
    private static let timeZoneHeader = HTTPField.Name("TCG-Time-Zone")
    let preferences: @Sendable () -> (locale: String, timeZone: String)

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID _: String,
        next: @concurrent @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var request = request
        let current = preferences()
        if request.headerFields[.acceptLanguage] == nil {
            request.headerFields[.acceptLanguage] = Locale(identifier: current.locale).identifier(.bcp47)
        }
        if let header = Self.timeZoneHeader, request.headerFields[header] == nil {
            request.headerFields[header] = current.timeZone
        }
        return try await next(request, body, baseURL)
    }
}
