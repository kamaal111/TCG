import Foundation
import HTTPTypes
import KamaalAuth
import KamaalLogger
import OpenAPIRuntime
import TCGClient
import Testing

@testable import TCGPreferences

@Suite("Preferred currency")
@MainActor
struct TCGPreferencesTests {
    @Test
    func `Display identity changes with saved preferences and session resets`() async {
        let state = makeState(PreferenceTransport(explicit: true), defaults: nil, holder: LogHolder(max: nil))
        await state.refresh(locale: .current)
        let initial = state.displayIdentity
        #expect(await state.save(.gbp))
        let saved = state.displayIdentity
        #expect(saved != initial)
        #expect(saved.currency == .gbp)
        await state.refresh(locale: .current)
        #expect(state.displayIdentity == saved)
        state.clearSession()
        #expect(state.displayIdentity != initial)
        #expect(state.displayIdentity != saved)
    }

    @Test
    func `Logs applied preferences and retained state after failed saves`() async throws {
        let holder = LogHolder(max: nil)
        let transport = PreferenceTransport(explicit: true)
        let state = makeState(transport, defaults: nil, holder: holder)
        await state.refresh(locale: .current)
        #expect(await state.save(.gbp))
        await transport.rejectUpdates()
        #expect(await state.save(.eur) == false)
        let logs = await holder.logs
        #expect(
            logs.contains {
                $0.message == "currency.preference.applied"
                    && $0.hasLogFields(["source": "initialize", "currency": "USD"])
            }
        )
        #expect(
            logs.contains {
                $0.message == "currency.preference.applied" && $0.hasLogFields(["source": "save", "currency": "GBP"])
            }
        )
        #expect(
            logs.contains {
                $0.message == "currency.rates.applied"
                    && $0.hasLogFields(["source": "network", "rate_date": "2026-10-16"])
            }
        )
        #expect(
            logs.contains { $0.level == .warning && $0.hasLogFields(["reason": "save_failed", "currency": "GBP"]) }
        )
        #expect(logs.allSatisfy { !$0.hasLogText("user@example.com") && !$0.hasLogText("authToken") })
        #expect(state.preferredCurrency == .gbp)
    }

    @Test
    func `Logs corrupt caches and rate failure without a fallback snapshot`() async throws {
        let namespace = "TCGCurrencyLogs.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: namespace))
        defer { defaults.removePersistentDomain(forName: namespace) }
        defaults.set(Data("private-invalid-cache".utf8), forKey: "TCG.currency.rates")
        let holder = LogHolder(max: nil)
        let transport = PreferenceTransport(explicit: true)
        await transport.rejectRates()
        let state = makeState(transport, defaults: defaults, holder: holder)
        await state.refresh(locale: .current)
        let logs = await holder.logs
        #expect(
            logs.contains {
                $0.message == "currency.cache.rejected"
                    && $0.hasLogFields(["cache": "rates", "reason": "decoding_failed"])
            }
        )
        #expect(
            logs.contains {
                $0.message == "currency.rates.retained"
                    && $0.hasLogFields(["reason": "refresh_failed", "cache_status": "missing"])
            }
        )
        #expect(logs.allSatisfy { !$0.hasLogText("private-invalid-cache") })
        #expect(state.rates == nil)
    }

    @Test
    func `Malformed rates dates are private diagnostics`() async throws {
        let namespace = "TCGCurrencyLogs.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: namespace))
        defer { defaults.removePersistentDomain(forName: namespace) }
        let date = "2026-10-16; private detail"
        let cached = ExchangeRates(date: date, rates: ["EUR": 1])
        defaults.set(try JSONEncoder().encode(cached), forKey: "TCG.currency.rates")
        let holder = LogHolder(max: nil)
        _ = makeState(PreferenceTransport(explicit: true), defaults: defaults, holder: holder)

        let entries = await holder.logs
        let event = try #require(entries.first { $0.message == "currency.rates.applied" })
        #expect(event.fields().allSatisfy { $0.name != "rate_date" })
        #expect(event.fields(includingPrivate: true).contains(.init("rate_date", date)))
    }

    @Test
    func `Cancelled initialization never logs application success`() async {
        let holder = LogHolder(max: nil)
        let transport = PreferenceTransport(explicit: false)
        let state = makeState(transport, defaults: nil, holder: holder)
        await transport.holdUpdates()
        let refresh = Task { await state.refresh(locale: Locale(identifier: "nl_NL")) }
        await transport.waitForUpdate()
        refresh.cancel()
        await transport.releaseUpdate()
        await refresh.value
        let logs = await holder.logs
        #expect(
            logs.contains {
                $0.level == .debug && $0.message == "currency.response.discarded"
                    && $0.hasLogFields(["reason": "cancelled"])
            }
        )
        #expect(logs.allSatisfy { $0.message != "currency.preference.applied" })
        #expect(state.preferenceLoaded == false)
    }

    @Test
    func `Converts using the same daily snapshot and preserves same currency without rates`() throws {
        let rates = ExchangeRates(date: "2026-10-16", rates: ["EUR": 1, "USD": 1.25, "JPY": 150])
        #expect(rates.convert(12.5, from: .usd, to: .eur) == 10)
        #expect(rates.convert(1500, from: .jpy, to: .eur) == 10)
        #expect(rates.convert(3000, from: .jpy, to: .eur) == 20)
        #expect(rates.convert(-12.5, from: .usd, to: .eur) == -10)
        #expect(rates.convert(0, from: .usd, to: .eur) == 0)
        #expect(rates.convert(10, from: .gbp, to: .eur) == nil)
        #expect(ExchangeRates(date: "2026-10-16", rates: [:]).convert(10, from: .eur, to: .eur) == 10)
    }

    @Test
    func `Seeds device currency once and saves an explicit preference`() async throws {
        let transport = PreferenceTransport(explicit: false)
        let state = makeState(transport, defaults: nil, holder: LogHolder(max: nil))
        await state.refresh(locale: Locale(identifier: "nl_NL"))
        #expect(state.preferredCurrency == .eur)
        #expect(state.rates?.convert(1500, from: .jpy, to: state.preferredCurrency) == 10)
        #expect(await transport.updates == [.eur])
        #expect(await state.save(.gbp))
        await state.refresh(locale: Locale(identifier: "ja_JP"))
        #expect(state.preferredCurrency == .gbp)
        #expect(await transport.updates == [.eur, .gbp])
        #expect(await transport.preferenceMethods == [.post, .patch, .post])
    }

    @Test
    func `Failed save retains the prior preference and sign out clears it`() async {
        let transport = PreferenceTransport(explicit: true)
        let state = makeState(transport, defaults: nil, holder: LogHolder(max: nil))
        await state.refresh(locale: .current)
        await transport.rejectUpdates()
        #expect(await state.save(.eur) == false)
        #expect(state.preferredCurrency == .usd)
        #expect(state.maximumImportCardCount == 37)
        #expect(state.saveFailed)
        state.clearSession()
        #expect(state.preferredCurrency == .fallback)
        #expect(state.maximumImportCardCount == nil)
        #expect(state.preferenceLoaded == false)
        #expect(state.saveFailed == false)
    }

    @Test
    func `A late preference save cannot restore a signed-out account`() async {
        let transport = PreferenceTransport(explicit: true)
        let state = makeState(transport, defaults: nil, holder: LogHolder(max: nil))
        await state.refresh(locale: .current)
        #expect(state.preferenceLoaded)
        await transport.holdUpdates()
        let saving = Task { await state.save(.eur) }
        await transport.waitForUpdate()
        state.clearSession()
        await transport.releaseUpdate()
        #expect(await saving.value == false)
        #expect(state.preferredCurrency == .fallback)
        #expect(state.preferenceLoaded == false)
    }

    @Test
    func `A late initialization cannot restore a signed-out account`() async {
        let holder = LogHolder(max: nil)
        let transport = PreferenceTransport(explicit: false)
        let state = makeState(transport, defaults: nil, holder: holder)
        await transport.holdUpdates()
        let refreshing = Task { await state.refresh(locale: Locale(identifier: "nl_NL")) }
        await transport.waitForUpdate()
        state.clearSession()
        await transport.releaseUpdate()
        await refreshing.value
        #expect(state.preferredCurrency == .fallback)
        #expect(state.preferenceLoaded == false)
        let logs = await holder.logs
        #expect(logs.allSatisfy { $0.message != "currency.preference.applied" })
    }

    @Test
    func `A failed refresh retains the persisted exchange-rate snapshot`() async throws {
        let namespace = "TCGPreferencesTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: namespace))
        defer { defaults.removePersistentDomain(forName: namespace) }
        let transport = PreferenceTransport(explicit: true)
        let first = makeState(transport, defaults: defaults, holder: LogHolder(max: nil))
        await first.refresh(locale: .current)
        #expect(await first.save(.eur))
        await transport.rejectRates()
        let holder = LogHolder(max: nil)
        let restored = makeState(transport, defaults: defaults, holder: holder)
        await restored.refresh(locale: .current)
        #expect(restored.preferredCurrency == .eur)
        #expect(restored.rates?.convert(1500, from: .jpy, to: restored.preferredCurrency) == 10)
        #expect(restored.rates?.date == "2026-10-16")
        let logs = await holder.logs
        #expect(
            logs.contains {
                $0.message == "currency.rates.applied"
                    && $0.hasLogFields(["source": "cache", "rate_date": "2026-10-16"])
            }
        )
        #expect(logs.contains { $0.hasLogFields(["cache_status": "available", "rate_date": "2026-10-16"]) })
    }

    private func makeState(
        _ transport: PreferenceTransport,
        defaults: UserDefaults?,
        holder: LogHolder
    ) -> TCGPreferences {
        let credentials = Credentials(
            authToken: "auth",
            authTokenExpiryDate: .distantFuture,
            sessionToken: "session",
            sessionUpdateAge: 1800,
            lastSessionUpdate: .now
        )
        let client = TCGClient.default(
            transport: transport,
            credentialsKeychainKey: "currency-tests",
            credentialsStore: InMemoryCredentialsStore(
                seed: try? JSONEncoder().encode(credentials),
                key: "currency-tests"
            )
        )
        return TCGPreferences(
            client: client,
            defaults: defaults,
            logger: KamaalLogger(from: TCGPreferences.self, holder: holder)
        )
    }

    @Test
    func `Defaults to supported device region and otherwise USD`() {
        #expect(Currency.initialPreference(locale: Locale(identifier: "nl_NL")) == .eur)
        #expect(Currency.initialPreference(locale: Locale(identifier: "ja_JP")) == .jpy)
        #expect(Currency.initialPreference(locale: Locale(identifier: "ar_AE")) == .fallback)
    }
}

extension HoldedLog {
    fileprivate func hasLogFields(_ expected: [String: String]) -> Bool {
        expected.allSatisfy { name, value in
            fields(includingPrivate: true).contains { $0.name == name && $0.value.displayText == value }
        }
    }

    fileprivate func hasLogText(_ marker: String) -> Bool {
        message.contains(marker) || fields(includingPrivate: true).contains { $0.value.displayText.contains(marker) }
    }
}

private actor PreferenceTransport: ClientTransport {
    private(set) var updates: [Currency] = []
    private(set) var preferenceMethods: [HTTPRequest.Method] = []
    private let initiallyExplicit: Bool
    private var selected: Currency = .usd
    private var failRates = false

    func rejectRates() { failRates = true }

    private var failUpdates = false
    private var holdsUpdates = false
    private var updateStarted = false
    private var updateGate: CheckedContinuation<Void, Never>?
    private var updateWaiter: CheckedContinuation<Void, Never>?

    func holdUpdates() { holdsUpdates = true }

    func waitForUpdate() async {
        if updateStarted { return }
        await withCheckedContinuation { updateWaiter = $0 }
    }

    func releaseUpdate() {
        updateGate?.resume()
        updateGate = nil
    }

    init(explicit: Bool) { initiallyExplicit = explicit }

    func rejectUpdates() { failUpdates = true }

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (
        HTTPResponse, HTTPBody?
    ) {
        if operationID == "get/app-api/forex/latest" {
            if failRates {
                return (
                    HTTPResponse(status: .serviceUnavailable, headerFields: [.contentType: "application/json"]),
                    HTTPBody(
                        """
                        {"message":"No exchange rates available","code":"EXCHANGE_RATES_UNAVAILABLE"}
                        """
                    )
                )
            }
            return (
                HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                HTTPBody(
                    """
                    {"base":"EUR","date":"2026-10-16","rates":{"EUR":1,"USD":1.25,"JPY":150}}
                    """
                )
            )
        }
        if request.method == .post || request.method == .patch {
            if holdsUpdates {
                updateStarted = true
                updateWaiter?.resume()
                updateWaiter = nil
                await withCheckedContinuation { updateGate = $0 }
            }
            if failUpdates {
                return (
                    HTTPResponse(status: .unauthorized, headerFields: [.contentType: "application/json"]),
                    HTTPBody(
                        """
                        {"message":"Unauthorized","code":"UNAUTHORIZED"}
                        """
                    )
                )
            }
            let data = try await Data(collecting: #require(body), upTo: 100_000)
            let payload = try JSONDecoder().decode(CurrencyPreferencePayload.self, from: data)
            if request.method == .patch || (!initiallyExplicit && updates.isEmpty) {
                selected = payload.preferredCurrency
                updates.append(selected)
            }
            preferenceMethods.append(request.method)
        }
        let json = """
            {"session":{"expires_at":"2030-01-01T00:00:00.000Z","created_at":"2026-10-16T00:00:00.000Z","updated_at":"2026-10-16T00:00:00.000Z"},"user":{"id":"currency-user","name":"User","email":"user@example.com","email_verified":false,"created_at":"2026-10-16T00:00:00.000Z","preferred_currency":"\(selected.rawValue)","maximum_import_card_count":37}}
            """
        return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(json))
    }
}
