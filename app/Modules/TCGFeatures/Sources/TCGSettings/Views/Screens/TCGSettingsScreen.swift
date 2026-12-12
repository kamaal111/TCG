//
//  TCGSettingsScreen.swift
//  TCGFeatures
//

import KamaalAuth
import SwiftUI
import TCGClient
import TCGPreferences
import TCGUtils
import UniformTypeIdentifiers

public struct TCGSettingsScreen<Artwork: View, Offline: View, Transfer: View, Tags: View>: View {
    private let collectionTransfer: Transfer?
    @Environment(\.tcgPreferences) private var preferences
    @Environment(\.tcgPricePrivacy) private var pricePrivacy
    @Environment(KamaalAuth.self) private var auth
    #if os(macOS)
        @Environment(\.dismiss) private var dismiss
    #endif

    private let artworkCacheSettings: Artwork?
    private let offlineSettings: Offline?
    private let onSignOut: (@MainActor () -> Void)?

    @State private var isSigningOut = false

    @State private var isWorking = false
    @State private var isChoosingFile = false
    @State private var isExportingFile = false
    @State private var document: CSVFileDocument?
    @State private var exportFilename = "mintomo-cards"
    @State private var feedback: String?
    @State private var isShowingFeedback = false
    private let exportAction: (@MainActor () async -> Result<URL, any Error>)?
    private let templateAction: (@MainActor () -> Result<URL, any Error>)?
    private let importAction: (@MainActor (URL) -> Void)?
    private let version: AppVersion
    private let showsSignOut: Bool
    private let tagDestination: (@MainActor () -> Tags)?

    public init(
        showsSignOut: Bool,
        artwork: Artwork?,
        offline: Offline?,
        onSignOut: (@MainActor () -> Void)?,
        collectionTransfer: Transfer?,
        tagDestination: (@MainActor () -> Tags)?,
        onExport: (@MainActor () async -> Result<URL, any Error>)?,
        onDownloadTemplate: (@MainActor () -> Result<URL, any Error>)?,
        onImport: (@MainActor (URL) -> Void)?
    ) {
        version = .main
        self.showsSignOut = showsSignOut
        artworkCacheSettings = artwork
        offlineSettings = offline
        self.onSignOut = onSignOut
        self.collectionTransfer = collectionTransfer
        self.tagDestination = tagDestination
        exportAction = onExport
        templateAction = onDownloadTemplate
        importAction = onImport
    }

    init(
        version: AppVersion,
        artwork: Artwork?,
        offline: Offline?,
        onSignOut: (@MainActor () -> Void)?,
        collectionTransfer: Transfer?,
        tagDestination: (@MainActor () -> Tags)?,
        onExport: (@MainActor () async -> Result<URL, any Error>)?,
        onDownloadTemplate: (@MainActor () -> Result<URL, any Error>)?,
        onImport: (@MainActor (URL) -> Void)?
    ) {
        self.version = version
        showsSignOut = true
        artworkCacheSettings = artwork
        offlineSettings = offline
        self.onSignOut = onSignOut
        self.collectionTransfer = collectionTransfer
        self.tagDestination = tagDestination
        exportAction = onExport
        templateAction = onDownloadTemplate
        importAction = onImport
    }

    public var body: some View {
        SettingsLayout.form(
            auth: auth,
            pricePrivacy: pricePrivacy,
            artworkCache: artworkCacheSettings,
            offlineCollection: offlineSettings,
            preferences: preferences,
            collectionTransfer: collectionTransfer,
            tagDestination: auth.isLoggedIn ? tagDestination : nil,
            cardTransfer: cardTransfer,
            versionText: version.displayText,
            sessionEnd: showsSignOut ? .init(isDisabled: isSigningOut || isWorking, action: signOut) : nil
        )
        .navigationTitle(Text("Settings", bundle: .module))
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            switch result {
            case .success(let url):
                Task { @MainActor in
                    await Task.yield()
                    importAction?(url)
                }
            case .failure:
                showFeedback(
                    String(
                        localized:
                            "The file couldn’t be opened. Choose a CSV file saved on your device or in Files and try again.",
                        bundle: .module
                    )
                )
            }
        }
        .fileExporter(
            isPresented: $isExportingFile,
            document: document,
            contentType: .commaSeparatedText,
            defaultFilename: exportFilename
        ) { result in
            document = nil
            switch result {
            case .success:
                showFeedback(String(localized: "Your CSV was saved successfully.", bundle: .module))
            case .failure:
                showFeedback(
                    String(
                        localized: "The CSV couldn’t be saved. Check the destination’s available space and try again.",
                        bundle: .module
                    )
                )
            }
        }
        .alert(Text("CSV Transfer", bundle: .module), isPresented: $isShowingFeedback) {
            Button {
                feedback = nil
            } label: {
                Text("OK", bundle: .module)
            }
        } message: {
            Text(feedback ?? "")
        }
    }

    private var cardTransfer: SettingsLayout.CardTransfer? {
        guard exportAction != nil, let templateAction, importAction != nil else { return nil }
        return SettingsLayout.CardTransfer(
            isWorking: isWorking,
            export: exportCards,
            downloadTemplate: {
                Task { @MainActor in
                    await Task.yield()
                    do {
                        switch templateAction() {
                        case .success(let url): try prepareExport(url, filename: "mintomo-cards-template")
                        case .failure(let error): showFeedback(error.localizedDescription)
                        }
                    } catch {
                        showFeedback(
                            String(localized: "The template couldn’t be created. Please try again.", bundle: .module)
                        )
                    }
                }
            },
            chooseFile: {
                Task { @MainActor in
                    await Task.yield()
                    isChoosingFile = true
                }
            }
        )
    }

    private func prepareExport(_ url: URL, filename: String) throws {
        document = try CSVFileDocument(temporaryURL: url)
        exportFilename = filename
        isExportingFile = true
    }

    private func exportCards() {
        guard let exportAction else { return }
        isWorking = true
        Task { @MainActor in
            defer { isWorking = false }
            do {
                switch await exportAction() {
                case .success(let url): try prepareExport(url, filename: "mintomo-cards")
                case .failure(let error): showFeedback(error.localizedDescription)
                }
            } catch {
                showFeedback(
                    String(
                        localized:
                            "Your collection couldn’t be exported. Check your connection and signed-in account, then try again.",
                        bundle: .module
                    )
                )
            }
        }
    }

    private func showFeedback(_ message: String) {
        feedback = message
        isShowingFeedback = true
    }

    private func signOut() {
        Task {
            isSigningOut = true
            onSignOut?()
            preferences?.clearSession()
            await auth.signOut()
            isSigningOut = false
            #if os(macOS)
                dismiss()
            #endif
        }
    }
}
