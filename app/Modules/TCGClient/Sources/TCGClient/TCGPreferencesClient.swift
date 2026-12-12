import Foundation
import KamaalLogger
import OpenAPIRuntime
import TCGDomain

public protocol TCGPreferencesClient: Sendable {
    func initialize(_ payload: CurrencyPreferencePayload) async -> Result<AccountPreferences, PreferencesClientError>

    func update(_ payload: CurrencyPreferencePayload) async -> Result<AccountPreferences, PreferencesClientError>

    func latestRates() async -> Result<ExchangeRates, PreferencesClientError>
}

public enum PreferencesClientError: Error, Equatable, Sendable {
    case badRequest(validations: [TCGClientValidationIssue])
    case unauthorized
    case unavailable
    case unknown
}

struct TCGPreferencesClientImpl: TCGPreferencesClient {
    private let client: Client
    private let logger: KamaalLogger

    init(client: Client, logger: KamaalLogger) {
        self.client = client
        self.logger = logger
    }

    func initialize(_ payload: CurrencyPreferencePayload) async -> Result<
        AccountPreferences, PreferencesClientError
    > {
        let operation = "initialize"
        let output: Operations.PostAppApiAuthPreferences.Output
        do {
            output = try await client.postAppApiAuthPreferences(
                body: .json(
                    .init(
                        preferredCurrency: PricedCardMapper.generatedCurrency(payload.preferredCurrency)
                    )
                )
            )
        } catch { return .failure(diagnose(error, operation: operation)) }

        switch output {
        case .ok(let response):
            do {
                let payload = try response.body.json
                return .success(
                    Self.accountPreferences(
                        preferredCurrency: payload.value2.user.preferredCurrency,
                        maximumImportCardCount: payload.value2.user.maximumImportCardCount
                    )
                )
            } catch {
                return .failure(diagnose(error, operation: operation))
            }
        case .badRequest(let response):
            return .failure(
                diagnose(
                    .badRequest(
                        validations: TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)
                    ),
                    operation: operation,
                    reason: .validation,
                    status: 400
                )
            )
        case .unauthorized:
            return .failure(diagnose(.unauthorized, operation: operation, reason: .unauthorized, status: 401))
        case .undocumented(let status, _):
            return .failure(diagnose(.unknown, operation: operation, reason: .unexpectedStatus, status: status))
        }
    }

    func update(_ payload: CurrencyPreferencePayload) async -> Result<
        AccountPreferences, PreferencesClientError
    > {
        let operation = "update"
        let output: Operations.PatchAppApiAuthPreferences.Output
        do {
            output = try await client.patchAppApiAuthPreferences(
                body: .json(
                    .init(
                        preferredCurrency: PricedCardMapper.generatedCurrency(payload.preferredCurrency)
                    )
                )
            )
        } catch { return .failure(diagnose(error, operation: operation)) }

        switch output {
        case .ok(let response):
            do {
                let payload = try response.body.json
                return .success(
                    Self.accountPreferences(
                        preferredCurrency: payload.value2.user.preferredCurrency,
                        maximumImportCardCount: payload.value2.user.maximumImportCardCount
                    )
                )
            } catch {
                return .failure(diagnose(error, operation: operation))
            }
        case .badRequest(let response):
            return .failure(
                diagnose(
                    .badRequest(
                        validations: TCGClientValidationErrorParser.parseIssues(from: try? response.body.json)
                    ),
                    operation: operation,
                    reason: .validation,
                    status: 400
                )
            )
        case .unauthorized:
            return .failure(diagnose(.unauthorized, operation: operation, reason: .unauthorized, status: 401))
        case .undocumented(let status, _):
            return .failure(diagnose(.unknown, operation: operation, reason: .unexpectedStatus, status: status))
        }
    }

    func latestRates() async -> Result<ExchangeRates, PreferencesClientError> {
        let operation = "latest_rates"
        let output: Operations.GetAppApiForexLatest.Output
        do {
            output = try await client.getAppApiForexLatest()
        } catch { return .failure(diagnose(error, operation: operation)) }

        switch output {
        case .ok(let response):
            do {
                let snapshot = try response.body.json
                let rates = snapshot.rates.additionalProperties
                guard rates["EUR"] == 1 else {
                    return .failure(diagnose(.unknown, operation: operation, reason: .invalidBase, status: 200))
                }
                guard rates.values.allSatisfy({ $0.isFinite && $0 > 0 }) else {
                    return .failure(diagnose(.unknown, operation: operation, reason: .invalidRates, status: 200))
                }
                return .success(.init(date: snapshot.date, rates: rates.mapValues { Decimal($0) }))
            } catch {
                return .failure(diagnose(error, operation: operation))
            }
        case .unauthorized:
            return .failure(diagnose(.unauthorized, operation: operation, reason: .unauthorized, status: 401))
        case .serviceUnavailable:
            return .failure(diagnose(.unavailable, operation: operation, reason: .unavailable, status: 503))
        case .undocumented(let status, _):
            return .failure(diagnose(.unknown, operation: operation, reason: .unexpectedStatus, status: status))
        }
    }

    private enum FailureReason: String {
        case validation
        case unauthorized
        case unavailable
        case unexpectedStatus = "unexpected_status"
        case invalidBase = "invalid_base_rate"
        case invalidRates = "invalid_rate"
        case decoding = "decoding_failed"
        case transport = "transport_failed"
        case response = "response_processing_failed"
    }

    private func diagnose(
        _ failure: PreferencesClientError,
        operation: String,
        reason: FailureReason,
        status: Int?
    ) -> PreferencesClientError {
        let fields: [LogField] = [
            .init("operation", operation, privacy: .public),
            .init("reason", reason.rawValue, privacy: .public),
            .init("status", status.map(String.init) ?? "none", privacy: .public),
        ]
        switch reason {
        case .unexpectedStatus, .invalidBase, .invalidRates, .decoding, .response:
            logger.error("currency.request.failed", fields: fields)
        case .validation, .unauthorized, .unavailable, .transport:
            logger.warning("currency.request.failed", fields: fields)
        }
        return failure
    }

    private func diagnose(_ error: any Error, operation: String) -> PreferencesClientError {
        let clientError = error as? OpenAPIRuntime.ClientError
        let cause = clientError?.underlyingError ?? error
        if cause is CancellationError || (cause as? URLError)?.code == .cancelled {
            logger.debug(
                "currency.request.cancelled",
                fields: [
                    .init("operation", operation, privacy: .public)
                ]
            )
            return .unknown
        }
        let reason: FailureReason
        if cause is DecodingError {
            reason = .decoding
        } else if clientError?.response != nil {
            reason = .response
        } else {
            reason = .transport
        }
        let status = clientError?.response?.status.code ?? (cause is DecodingError ? 200 : nil)
        return diagnose(.unknown, operation: operation, reason: reason, status: status)
    }

    private static func accountPreferences(
        preferredCurrency: Components.Schemas.Currency,
        maximumImportCardCount: Int?
    ) -> AccountPreferences {
        .init(
            preferredCurrency: PricedCardMapper.makeCurrency(preferredCurrency),
            maximumImportCardCount: maximumImportCardCount
        )
    }
}
