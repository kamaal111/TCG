import Foundation
import HTTPTypes
import KamaalLogger
import OpenAPIRuntime

struct RequestDiagnosticsMiddleware: ClientMiddleware {
    struct Context: Sendable {
        let operation: String
        let fields: [LogField]

        init(operation: String, fields: [LogField]) {
            self.operation = operation
            self.fields =
                fields + [
                    .init("operation", operation, privacy: .public),
                    .init("attempt_id", UUID().uuidString, privacy: .public),
                ]
        }
    }

    @TaskLocal static var context: Context?

    private let logger: KamaalLogger
    private let waitForSlowRequest: @Sendable () async throws -> Void

    init(logger: KamaalLogger) {
        self.init(logger: logger, waitForSlowRequest: { try await Task.sleep(for: .seconds(5)) })
    }

    init(logger: KamaalLogger, waitForSlowRequest: @escaping @Sendable () async throws -> Void) {
        self.logger = logger
        self.waitForSlowRequest = waitForSlowRequest
    }

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @concurrent @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let operation = Self.operation(operationID)
        let started = ContinuousClock.now
        let context = Self.context(for: operation) ?? Context(operation: operation, fields: []).fields
        logger.info("api.request.started", fields: context)
        do {
            let result = try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    guard (try? await waitForSlowRequest()) != nil, !Task.isCancelled else { return }
                    logger.warning("api.request.waiting", fields: context + [Self.durationField(since: started)])
                }
                defer { group.cancelAll() }
                return try await next(request, body, baseURL)
            }
            let status = result.0.status.code
            let fields =
                context + [
                    .init("status", object: status, privacy: .public),
                    Self.durationField(since: started),
                ] + Self.requestIDFields(from: result.0)
            switch status {
            case 500...: logger.error("api.request.failed", fields: fields)
            case 400...: logger.warning("api.request.failed", fields: fields)
            default: logger.info("api.request.response", fields: fields)
            }
            return result
        } catch {
            let cause = (error as? ClientError)?.underlyingError ?? error
            let code = (cause as? URLError)?.code
            let cancelled = Task.isCancelled || cause is CancellationError || code == .cancelled
            let reason: String
            switch code {
            case .notConnectedToInternet: reason = "offline"
            case .timedOut: reason = "timeout"
            case .networkConnectionLost: reason = "connection_lost"
            default: reason = "transport_failed"
            }
            let fields =
                context + [
                    .init("reason", cancelled ? "cancelled" : reason, privacy: .public),
                    .init("status", "none", privacy: .public),
                    Self.durationField(since: started),
                ]
            if cancelled {
                logger.info("api.request.cancelled", fields: fields)
            } else {
                logger.warning("api.request.failed", fields: fields)
            }
            throw error
        }
    }

    static func processingFailure(
        _ error: any Error,
        operation: String,
        logger: KamaalLogger
    ) {
        let wrapped = error as? OpenAPIRuntime.ClientError
        let cause = wrapped?.underlyingError ?? error
        guard wrapped?.response != nil || cause is DecodingError else { return }
        let reason = cause is DecodingError ? "decoding_failed" : "response_processing_failed"
        let response = wrapped?.response
        let status = response?.status.code
        logger.error(
            "api.request.failed",
            fields: (context(for: operation) ?? [.init("operation", operation, privacy: .public)]) + [
                .init("reason", reason, privacy: .public),
                .init("status", status.map(String.init) ?? "none", privacy: .public),
            ] + requestIDFields(from: response)
        )
    }

    static func mappingFailure(
        operation: String,
        logger: KamaalLogger
    ) {
        logger.error(
            "api.request.failed",
            fields: [
                .init("operation", operation, privacy: .public),
                .init("reason", "model_mapping_failed", privacy: .public),
                .init("status", "200", privacy: .public),
            ]
        )
    }

    private static func context(for operation: String) -> [LogField]? {
        guard let context, context.operation == operation else { return nil }
        return context.fields
    }

    private static func operation(_ id: String) -> String {
        switch id {
        case "get/app-api/cards": "cards.list"
        case "get/app-api/pricing/search": "pricing.search"
        case "get/app-api/collections/{collectionId}/pages/{pageId}": "collections.page"
        case "getAppApiSets": "sets.list"
        case "getAppApiSetChecklist": "sets.checklist"
        case "getAppApiSetCardDetail": "sets.card_detail"
        default: id
        }
    }

    private static func requestIDFields(from response: HTTPResponse?) -> [LogField] {
        guard let header = HTTPField.Name("tcg-request-id"),
            let value = response?.headerFields[header], !value.isEmpty, value.count <= 255,
            value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_=".contains($0)) })
        else { return [] }
        return [.init("request_id", value, privacy: .public)]
    }

    private static func durationField(since started: ContinuousClock.Instant) -> LogField {
        let elapsed = started.duration(to: .now).components
        return .init(
            "duration_ms",
            object: elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000,
            privacy: .public
        )
    }
}
