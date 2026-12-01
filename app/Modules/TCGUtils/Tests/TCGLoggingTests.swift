import Foundation
import KamaalLogger
import Testing

@testable import TCGUtils

@Suite("App log persistence")
struct TCGLoggingTests {
    @Test
    func `Restores the newest 100 approved logs across launches`() async throws {
        let file = Self.historyFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

        let first = TCGLogging.makeHolder(file: file)
        Self.logResponses(0..<80, to: first)
        try await first.flush()

        let second = TCGLogging.makeHolder(file: file)
        #expect(await second.logs.count == 80)
        Self.logResponses(80..<120, to: second)
        try await second.flush()

        let restored = await TCGLogging.makeHolder(file: file).logs
        let statuses = restored.compactMap { $0.fields(includingPrivate: false).first?.value.displayText }
        #expect(statuses == (20..<120).map(String.init))
    }

    @Test
    func `Keeps private fields and unapproved messages off disk`() async throws {
        let file = Self.historyFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

        let holder = TCGLogging.makeHolder(file: file)
        let artwork = KamaalLogger(label: "URLSessionCardImageLoader", holder: holder)
        artwork.warning(
            "artwork.download.waiting",
            fields: [
                .init("duration_ms", object: 5_000, privacy: .public),
                .init("url", "https://example.test/field-secret"),
            ]
        )
        artwork.warning("Unapproved artwork message-secret")
        try await holder.flush()

        let live = await holder.logs
        #expect(live.count == 2)
        #expect(
            live.first?.fields(includingPrivate: true).last?.value.displayText == "https://example.test/field-secret"
        )
        let bytes = try Data(contentsOf: file)
        #expect(!String(decoding: bytes, as: UTF8.self).contains("secret"))

        let restored = await TCGLogging.makeHolder(file: file).logs
        #expect(restored.map(\.message) == ["artwork.download.waiting"])
        #expect(restored.first?.fields(includingPrivate: true).map(\.name) == ["duration_ms"])
    }

    private static func historyFile() -> URL {
        URL.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "history.json")
    }

    private static func logResponses(_ statuses: Range<Int>, to holder: LogHolder) {
        let logger = KamaalLogger(label: "RequestDiagnosticsMiddleware", holder: holder)
        for status in statuses {
            logger.info("api.request.response", fields: [.init("status", object: status, privacy: .public)])
        }
    }
}
