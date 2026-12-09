//
//  TCGAuthRequestHooks.swift
//  TCGClient
//

import Foundation
import HTTPTypes
import KamaalAuth
import KamaalLogger
import OpenAPIRuntime
import TCGUtils

private let logger = TCGLogging.logger(from: TCGAuthRequestHooks.self)

/// Performs the auth requests on `KamaalAuthClient`'s behalf, using this module's generated OpenAPI client.
///
/// The generated `Client` is `internal` to `TCGClient`, so this is the only place that can reach it — which is
/// exactly the seam the package's hook contract expects. Everything worth sharing (credential storage, the refresh
/// policy, expiry rules, error semantics) stays in the package.
struct TCGAuthRequestHooks: AuthRequestHooks {
    /// Carries the authorization middleware, so the session lookup is signed.
    let client: Client
    /// Carries the session credential for token minting and session revocation.
    let tokenClient: Client

    func signUp(_ payload: SignUpPayload) async -> AuthRequestOutcome<AuthCredentialHeaders> {
        switch await signUpOutcome(payload) {
        case .success(.authenticated(let headers)): .success(headers)
        case .success(.verificationRequired):
            .failure(AuthRequestFailure(status: HTTPResponse.Status.forbidden.code, code: "EMAIL_NOT_VERIFIED"))
        case .failure(let failure): .failure(failure)
        }
    }

    func signUpOutcome(_ payload: SignUpPayload) async -> AuthRequestOutcome<SignUpRequestSuccess> {
        let response: Operations.PostAppApiAuthSignUpEmail.Output
        do {
            response = try await client.postAppApiAuthSignUpEmail(
                body: .json(.init(email: payload.email, password: payload.password, name: payload.name))
            )
        } catch {
            return .failure(unreachable(operation: "Account creation", error: error))
        }

        switch response {
        case .created(let created):
            switch AuthTokenHeadersMapper.credentials(from: created.headers) {
            case .success(let headers): return .success(.authenticated(headers))
            case .failure(let failure): return .failure(failure)
            }
        case .accepted(let accepted):
            do {
                _ = try accepted.body.json
                return .success(.verificationRequired)
            } catch {
                return .failure(AuthRequestFailure(status: HTTPResponse.Status.serviceUnavailable.code, cause: error))
            }
        case .badRequest(let badRequest): return .failure(failure(status: .badRequest, body: try? badRequest.body.json))
        case .conflict(let conflict): return .failure(failure(status: .conflict, body: try? conflict.body.json))
        case .unauthorized(let unauthorized):
            return .failure(failure(status: .unauthorized, body: try? unauthorized.body.json))
        case .tooManyRequests(let response):
            return .failure(failure(status: .tooManyRequests, body: try? response.body.json))
        case .serviceUnavailable(let response):
            return .failure(failure(status: .serviceUnavailable, body: try? response.body.json))
        case .internalServerError:
            return .failure(AuthRequestFailure(status: HTTPResponse.Status.internalServerError.code))
        case .undocumented(let statusCode, _): return .failure(AuthRequestFailure(status: statusCode))
        }
    }

    func signIn(_ payload: SignInPayload) async -> AuthRequestOutcome<AuthCredentialHeaders> {
        let response: Operations.PostAppApiAuthSignInEmail.Output
        do {
            response = try await client.postAppApiAuthSignInEmail(
                body: .json(.init(email: payload.email, password: payload.password))
            )
        } catch {
            return .failure(unreachable(operation: "Sign in", error: error))
        }

        switch response {
        case .ok(let ok): return AuthTokenHeadersMapper.credentials(from: ok.headers)
        case .badRequest(let badRequest): return .failure(failure(status: .badRequest, body: try? badRequest.body.json))
        case .unauthorized(let unauthorized):
            return .failure(failure(status: .unauthorized, body: try? unauthorized.body.json))
        case .forbidden(let forbidden): return .failure(failure(status: .forbidden, body: try? forbidden.body.json))
        case .tooManyRequests(let response):
            return .failure(failure(status: .tooManyRequests, body: try? response.body.json))
        case .internalServerError:
            return .failure(AuthRequestFailure(status: HTTPResponse.Status.internalServerError.code))
        case .undocumented(let statusCode, _): return .failure(AuthRequestFailure(status: statusCode))
        }
    }

    func resendVerificationEmail(_ email: String) async -> AuthRequestOutcome<Void> {
        let response: Operations.PostAppApiAuthSendVerificationEmail.Output
        do {
            response = try await client.postAppApiAuthSendVerificationEmail(body: .json(.init(email: email)))
        } catch {
            return .failure(unreachable(operation: "Verification email request", error: error))
        }

        switch response {
        case .accepted(let accepted):
            do {
                _ = try accepted.body.json
                return .success(())
            } catch {
                return .failure(AuthRequestFailure(status: HTTPResponse.Status.serviceUnavailable.code, cause: error))
            }
        case .badRequest(let response): return .failure(failure(status: .badRequest, body: try? response.body.json))
        case .tooManyRequests(let response):
            return .failure(failure(status: .tooManyRequests, body: try? response.body.json))
        case .serviceUnavailable(let response):
            return .failure(failure(status: .serviceUnavailable, body: try? response.body.json))
        case .undocumented(let statusCode, _): return .failure(AuthRequestFailure(status: statusCode))
        }
    }

    func signOut() async -> AuthRequestOutcome<Void> {
        let response: Operations.PostAppApiAuthSignOut.Output
        do {
            response = try await tokenClient.postAppApiAuthSignOut()
        } catch {
            return .failure(unreachable(operation: "Sign out", error: error))
        }

        switch response {
        case .ok: return .success(())
        case .unauthorized(let unauthorized):
            return .failure(failure(status: .unauthorized, body: try? unauthorized.body.json))
        case .internalServerError:
            return .failure(AuthRequestFailure(status: HTTPResponse.Status.internalServerError.code))
        case .undocumented(let statusCode, _): return .failure(AuthRequestFailure(status: statusCode))
        }
    }

    func session() async -> AuthRequestOutcome<AuthSession> {
        let response: Operations.GetAppApiAuthSession.Output
        do {
            response = try await client.getAppApiAuthSession()
        } catch {
            return .failure(unreachable(operation: "Session", error: error))
        }

        switch response {
        case .ok(let ok):
            let payload: Components.Schemas.SessionResponse
            do {
                payload = try ok.body.json.value1
            } catch {
                return .failure(AuthRequestFailure(status: HTTPResponse.Status.serviceUnavailable.code, cause: error))
            }

            return .success(
                AuthSession(
                    id: payload.user.id,
                    name: payload.user.name,
                    email: payload.user.email,
                    emailVerified: payload.user.emailVerified,
                    createdAt: payload.user.createdAt,
                    expiresAt: payload.session.expiresAt,
                )
            )
        case .unauthorized(let unauthorized):
            NotificationCenter.default.post(name: TCGClient.sessionRejected, object: nil)
            return .failure(failure(status: .unauthorized, body: try? unauthorized.body.json))
        case .internalServerError:
            return .failure(AuthRequestFailure(status: HTTPResponse.Status.internalServerError.code))
        case .undocumented(let statusCode, _):
            if statusCode == HTTPResponse.Status.notFound.code {
                NotificationCenter.default.post(name: TCGClient.sessionRejected, object: nil)
            }
            return .failure(AuthRequestFailure(status: statusCode))
        }
    }

    func issueToken() async -> AuthRequestOutcome<AuthCredentialHeaders> {
        await AuthTokenIssuer.issue(using: tokenClient)
    }

    private func failure(status: HTTPResponse.Status, body: (some Encodable)?) -> AuthRequestFailure {
        AuthErrorBody.failure(status: status.code, body: body.flatMap { try? JSONEncoder().encode($0) })
    }

    private func unreachable(operation: String, error: any Error) -> AuthRequestFailure {
        if let clientError = error as? ClientError, let response = clientError.response {
            logger.error("\(operation) response could not be decoded (status \(response.status.code)).")
        } else {
            logger.error("\(operation) request failed before receiving a server response.")
        }

        return AuthRequestFailure.unreachable(error)
    }
}
