//
//  TCGSettingsScreenSnapshotTests.swift
//  TCGFeatures
//

import Foundation
import KamaalAuth
import KamaalLogger
import SwiftUI
import TCGPreferences
import TCGSnapshotTesting
import TCGTestUtils
import TCGUtils
import Testing

@testable import TCGCards
@testable import TCGClient
@testable import TCGSettings

@Suite("TCGSettings Screen Snapshot Tests", .tags(.snapshot))
@MainActor
struct TCGSettingsScreenSnapshotTests {
    @Test
    func `Renders App Logs in signed-in settings`() async throws {
        let auth = KamaalAuth(
            client: PreviewKamaalAuthClient(),
            configuration: .init(appName: "Mintomo", storageNamespace: "settings-snapshot-\(UUID())")
        )
        try await auth.signIn(email: "john.doe@example.com", password: "Example-password1").get()
        #expect(auth.isLoggedIn)
        let cards = TCGCards(
            client: .preview(hasValidCredentials: true),
            snapshot: CollectionSnapshotCache(root: CollectionSnapshotCache.defaultRoot),
            now: { .now },
            logger: TCGLogging.logger(from: TCGCards.self)
        )
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            NavigationStack {
                TCGSettingsScreen(
                    version: AppVersion(marketing: "1.0", build: "1"),
                    artwork: EmptyView?.none,
                    offline: EmptyView?.none,
                    onSignOut: nil,
                    collectionTransfer: EmptyView?.none,
                    tagDestination: { CardTagPicker().tcgCards(cards) },
                    onExport: nil,
                    onDownloadTemplate: nil,
                    onImport: nil
                )
            }
            .environment(auth)
        }
        await auth.signOut()
    }

    @Test
    func `Renders recent App Logs`() async {
        let holder = LogHolder(max: 4)
        AppLogFixture.currencyPreference(into: holder)
        AppLogFixture.requestFailure(into: holder, requestID: nil)
        let logger = KamaalLogger(label: "RequestDiagnosticsMiddleware", holder: holder)
        logger.warning(
            "api.request.waiting",
            fields: [
                .init("operation", "sets.list", privacy: .public),
                .init("section", "in_progress", privacy: .public),
                .init("duration_ms", object: 5000, privacy: .public),
            ]
        )
        let artworkLogger = KamaalLogger(label: "URLSessionCardImageLoader", holder: holder)
        artworkLogger.warning(
            "artwork.download.waiting",
            fields: [.init("duration_ms", object: 5_000, privacy: .public)]
        )
        let logs = TCGAppLog.recent(in: await holder.logs, disclosure: .redacted)
        let entries = logs.map { entry in
            TCGAppLog(
                id: entry.id,
                source: entry.source,
                level: entry.level,
                message: entry.message,
                timestamp: Date(timeIntervalSince1970: 1_700_000_000),
                fields: entry.fields
            )
        }
        #expect(entries.count == 4)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            TCGAppLogsContent(entries: entries).environment(\.timeZone, .gmt)
        }
    }

    @Test
    func `Renders structured App Log details`() async throws {
        let holder = LogHolder(max: 1)
        AppLogFixture.requestFailure(into: holder, requestID: nil)
        let captured = try #require(TCGAppLog.recent(in: await holder.logs, disclosure: .redacted).first)
        let entry = TCGAppLog(
            id: captured.id,
            source: captured.source,
            level: captured.level,
            message: captured.message,
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            fields: captured.fields
        )
        #expect(entry.fields.map(\.value) == ["api.request.failed", "cards.list", "503", "45"])
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            NavigationStack {
                TCGAppLogDetail(entry: entry)
            }
            .environment(\.timeZone, .gmt)
        }
    }

    @Test(arguments: [false, true])
    func `Renders price privacy settings`(hidden: Bool) async {
        let privacy = TCGPricePrivacy(defaults: nil)
        privacy.hidePrices = hidden
        let auth = KamaalAuth(client: PreviewKamaalAuthClient(), configuration: .init(appName: "Mintomo"))
        #expect(privacy.hidePrices == hidden)
        await assertScreenSnapshot(
            testName: "Price privacy settings \(hidden)",
            fileID: #fileID,
            file: #filePath,
            line: #line,
            column: #column
        ) {
            NavigationStack {
                TCGSettingsScreen<EmptyView, EmptyView, EmptyView, EmptyView>(
                    version: AppVersion(marketing: "1.0", build: "1"),
                    artwork: nil,
                    offline: nil,
                    onSignOut: nil,
                    collectionTransfer: nil,
                    tagDestination: nil,
                    onExport: nil,
                    onDownloadTemplate: nil,
                    onImport: nil
                )
            }
            .environment(auth)
            .environment(\.tcgPricePrivacy, privacy)
        }
    }

    @Test
    func `Renders preferred currency settings`() async {
        let auth = KamaalAuth(client: PreviewKamaalAuthClient(), configuration: .init(appName: "Mintomo"))
        let preferences = TCGPreferences(
            client: .preview(hasValidCredentials: false),
            defaults: nil,
            logger: TCGLogging.logger(from: TCGPreferences.self)
        )
        await preferences.refresh(locale: .current)
        #expect(await preferences.save(.eur))
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            NavigationStack {
                TCGSettingsScreen<EmptyView, EmptyView, EmptyView, EmptyView>(
                    version: AppVersion(marketing: "1.0", build: "1"),
                    artwork: nil,
                    offline: nil,
                    onSignOut: nil,
                    collectionTransfer: nil,
                    tagDestination: nil,
                    onExport: nil,
                    onDownloadTemplate: nil,
                    onImport: nil
                )
            }
            .environment(auth)
            .environment(\.tcgPreferences, preferences)
        }
    }

    @Test
    func `Renders card data actions`() async {
        let auth = KamaalAuth(client: PreviewKamaalAuthClient(), configuration: .init(appName: "Mintomo"))
        #expect(!auth.isLoggedIn)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            NavigationStack {
                TCGSettingsScreen<EmptyView, EmptyView, EmptyView, EmptyView>(
                    version: AppVersion(marketing: "1.0", build: "1"),
                    artwork: nil,
                    offline: nil,
                    onSignOut: nil,
                    collectionTransfer: nil,
                    tagDestination: nil,
                    onExport: { .success(URL(fileURLWithPath: "/tmp/cards.csv")) },
                    onDownloadTemplate: { .success(URL(fileURLWithPath: "/tmp/cards-template.csv")) },
                    onImport: { _ in }
                )
            }
            .environment(auth)
        }
    }

    @Test
    func `Renders template download before file selection`() async {
        let screen = TCGCSVImportIntroduction(onDownloadTemplate: {}, onChooseFile: {}, onClose: {})
        #expect(AppVersion(marketing: "1.0", build: "1").displayText != nil)
        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        { screen }
    }

    @Test
    func `Renders sign out and version`() async {
        let auth = KamaalAuth(client: PreviewKamaalAuthClient(), configuration: .init(appName: "Mintomo"))

        await assertScreenSnapshot(testName: #function, fileID: #fileID, file: #filePath, line: #line, column: #column)
        {
            NavigationStack {
                TCGSettingsScreen<EmptyView, EmptyView, EmptyView, EmptyView>(
                    version: AppVersion(marketing: "1.0", build: "1"),
                    artwork: nil,
                    offline: nil,
                    onSignOut: nil,
                    collectionTransfer: nil,
                    tagDestination: nil,
                    onExport: nil,
                    onDownloadTemplate: nil,
                    onImport: nil
                )
            }
            .environment(auth)
        }
    }
}
