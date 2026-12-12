import Combine
import KamaalAuth
import KamaalLogger
import LocalAuthentication
import Network
import SwiftUI
import TCGCards
import TCGClient
import TCGOfflineStorage
import TCGUtils

enum OfflineCollectionRoute: Equatable {
    case checkingConnection, live, unlock, noDownload, downloaded

    init(isConnected: Bool?, hasDownload: Bool, isOpen: Bool) {
        if isOpen {
            self = .downloaded
        } else {
            self =
                switch isConnected {
                case nil: .checkingConnection
                case true?: .live
                case false?: hasDownload ? .unlock : .noDownload
                }
        }
    }
}

struct OfflineCollectionHost<Content: View>: View {
    private static var logger: KamaalLogger { TCGLogging.logger(label: "OfflineCollectionHost") }

    private let auth: KamaalAuth
    private let offline: OfflineCollection
    private let content: (StartupCollection, @escaping () -> Void) -> Content
    private let client = TCGClient.default()
    @State private var startup = StartupCollection(
        logger: TCGLogging.logger(from: StartupCollection.self)
    )
    @Binding private var didPromptForStartupUnlock: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var connection: OfflineConnection?
    @State private var hasRestorableSession = false
    @State private var didRejectSession = false

    init(
        auth: KamaalAuth,
        offline: OfflineCollection,
        didPromptForStartupUnlock: Binding<Bool>,
        @ViewBuilder content: @escaping (StartupCollection, @escaping () -> Void) -> Content
    ) {
        self.auth = auth
        self.offline = offline
        _didPromptForStartupUnlock = didPromptForStartupUnlock
        self.content = content
    }

    var body: some View {
        Group {
            switch OfflineCollectionRoute(
                isConnected: connection?.isConnected,
                hasDownload: offline.hasLocalDownload || offlineCacheAccount != nil,
                isOpen: offline.opened != nil || offlinePreview != nil
            ) {
            case .checkingConnection:
                TCGCollectionLoadingView()
            case .live:
                content(startup, { Task { await unlockStartupCollection() } })
            case .unlock:
                VStack(spacing: 12) {
                    Text("Offline collection", bundle: .module).font(.headline)
                    if let account = offlineCacheAccount {
                        Button {
                            Task {
                                startup.prepareOffline(for: account)
                                await unlockStartupCollection()
                            }
                        } label: {
                            Text("Open offline collection", bundle: .module)
                        }
                        .disabled(startup.isUnlocking)
                        if startup.needsUnlockHelp {
                            Text("Couldn’t unlock the offline collection.", bundle: .module)
                                .foregroundStyle(.red)
                        }
                    } else {
                        OfflineCollectionOpenButton(download: offline)
                    }
                }
                .padding()
            case .noDownload:
                ContentUnavailableView {
                    Label {
                        Text("Offline collection", bundle: .module)
                    } icon: {
                        Image(systemName: "wifi.slash")
                    }
                } description: {
                    Text(
                        "When you’re back online, use Download now in Settings to save your collections.",
                        bundle: .module
                    )
                }
            case .downloaded:
                if let preview = offlinePreview {
                    OfflineCollectionBrowser(
                        download: offline,
                        saved: preview.saved,
                        isPartial: preview.isPartial,
                        canClose: false
                    )
                } else if let snapshot = offline.opened {
                    OfflineCollectionBrowser(
                        download: offline,
                        snapshot: snapshot,
                        canClose: connection?.isConnected == true
                    )
                }
            }
        }
        .task { await trackOfflineNetwork() }
        .task { await trackStartupSession() }
        .task(id: freshOfflineCacheAccount) {
            guard let account = freshOfflineCacheAccount else { return }

            startup.prepareOffline(for: account)
            offline.openWithFreshToken()
            if let preview = await loadSavedCollection(for: account, download: offline.opened),
                !Task.isCancelled, freshOfflineCacheAccount == account
            {
                startup.show(preview)
            }
        }
        .task(id: canScheduleStartupUnlock) {
            guard canScheduleStartupUnlock else { return }
            guard (try? await Task.sleep(for: .seconds(1))) != nil, !Task.isCancelled else { return }
            guard canScheduleStartupUnlock, let account = client.startupCacheAccount else { return }
            guard
                TCGCards.hasStartupCache(for: account)
                    || offline.hasStartupDownload(for: account)
            else { return }
            if !startup.offer(for: account) { startup.prepareOffline(for: account) }
            guard !didPromptForStartupUnlock else { return }

            didPromptForStartupUnlock = true
            Task { await unlockStartupCollection() }
        }
        .onDisappear { startup.dismiss() }
        .onChange(of: auth.initiallyValidatingToken) { _, validating in
            if !validating, !canOfferStartupUnlock, offlineCacheAccount == nil { startup.cancelUnlock() }
        }
        .onReceive(NotificationCenter.default.publisher(for: TCGClient.sessionRejected).receive(on: RunLoop.main)) {
            _ in
            didRejectSession = true
            startup.dismiss()
            offline.remove()
        }
        .onChange(of: auth.session?.email, initial: true) { _, account in
            if let account, account != startup.account { startup.dismiss() }
            offline.setAccount(account)
            if connection?.isConnected == false { offline.openWithFreshToken() }
            refreshOfflineDownload()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                if connection?.isConnected == false { offline.openWithFreshToken() }
                refreshOfflineDownload()
            }
            if phase == .background {
                startup.dismiss()
                offline.close()
            }
        }
    }

    private var offlinePreview: StartupCollection.Preview? {
        guard let preview = startup.preview, offlineCacheAccount == preview.account else { return nil }
        return preview
    }

    private var freshOfflineCacheAccount: String? {
        guard let account = offlineCacheAccount, auth.session?.email == account, client.hasFreshAuthToken else {
            return nil
        }
        return account
    }

    private var offlineCacheAccount: String? {
        guard connection?.isConnected == false, scenePhase == .active, !didRejectSession,
            let account = client.startupCacheAccount,
            auth.session?.email == nil || auth.session?.email == account,
            TCGCards.hasStartupCache(for: account)
        else { return nil }

        return account
    }

    private var canScheduleStartupUnlock: Bool {
        canOfferStartupUnlock && scenePhase == .active
    }

    private var canOfferStartupUnlock: Bool {
        connection?.isConnected == true && scenePhase != .background && !auth.isLoggedIn && !didRejectSession
            && (auth.initiallyValidatingToken || hasRestorableSession) && startup.isCollectionsTabSelected
    }

    private func trackStartupSession() async {
        for await state in auth.sessionStates() {
            switch state {
            case .validatingCredentials:
                hasRestorableSession = true
            case .authenticated:
                hasRestorableSession = false
                didRejectSession = false
                startup.cancelUnlock()
            case .unauthenticated:
                hasRestorableSession = false
                Self.logger.info(
                    "startup.session.resolved",
                    fields: [.init("state", "signed_out", privacy: .public)]
                )
                startup.dismiss()
            }
        }
    }

    private func unlockStartupCollection() async {
        await startup.unlock(load: loadStartupCollection) { account in
            canRevealSavedCollection(for: account)
        }
    }

    private func loadStartupCollection(using context: LAContext, account: String) async throws
        -> StartupCollection.Preview?
    {
        let reason = String(localized: "Unlock your saved cards", bundle: .module)
        guard try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) else {
            return nil
        }
        guard !Task.isCancelled, canRevealSavedCollection(for: account) else { return nil }
        context.interactionNotAllowed = true
        let download = try? await offline.startupDownload(for: account, using: context)
        guard !Task.isCancelled, canRevealSavedCollection(for: account) else { return nil }

        return await loadSavedCollection(for: account, download: download)
    }

    private func canRevealSavedCollection(for account: String) -> Bool {
        guard !didRejectSession, client.startupCacheAccount == account else { return false }
        return canOfferStartupUnlock || offlineCacheAccount == account
    }

    private func loadSavedCollection(for account: String, download: OfflineCollectionSnapshot?) async
        -> StartupCollection.Preview?
    {
        let cached = await TCGCards.savedCollection(for: account) ?? SavedCollection(cards: [], layouts: [])
        let matchingDownload = offline.hasStartupDownload(for: account) ? download : nil
        let saved = matchingDownload.map { cached.including(cards: $0.cards, layouts: $0.collections) } ?? cached
        guard !saved.isEmpty || matchingDownload != nil else { return nil }

        return .init(
            account: account,
            saved: saved,
            source: matchingDownload == nil ? .cache : .download,
            isPartial: matchingDownload == nil || offline.hasPendingDownload
        )
    }

    private func refreshOfflineDownload() {
        guard scenePhase == .active, auth.isLoggedIn, let connection, connection.isConnected else { return }
        offline.automaticSync(wifi: connection.isWiFi)
    }

    private func trackOfflineNetwork() async {
        for await update in OfflineConnection.updates() {
            if connection != update {
                let path = update.isConnected ? (update.isWiFi ? "wifi_or_wired" : "other") : "unavailable"
                Self.logger.info("network.path.changed", fields: [.init("path", path, privacy: .public)])
            }
            if connection?.isConnected == false, update.isConnected {
                startup.dismiss()
                offline.close()
            }
            connection = update
            if !update.isConnected {
                startup.dismiss()
                if scenePhase == .active { offline.openWithFreshToken() }
            }
            refreshOfflineDownload()
        }
    }
}

private struct OfflineConnection: Equatable, Sendable {
    let isConnected: Bool
    let isWiFi: Bool

    static func updates() -> AsyncStream<Self> {
        let monitor = NWPathMonitor()
        return AsyncStream { continuation in
            monitor.pathUpdateHandler = { path in
                continuation.yield(
                    Self(
                        isConnected: path.status == .satisfied,
                        isWiFi: path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
                    )
                )
            }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "OfflineCollectionNetwork"))
        }
    }
}
