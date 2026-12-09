//
//  TCGApp.swift
//  TCGApp
//
//  Created by Kamaal M Farah on 6/28/26.
//

import KamaalAuth
import SwiftUI
import TCGCards
import TCGClient
import TCGDesignSystem
import TCGPreferences
import TCGSearch
import TCGSets
import TCGUtils
import TCGWishlist

public struct TCGScene: Scene {
    @State private var auth: KamaalAuth
    @State private var didPromptForStartupUnlock = false
    @State private var preferences = TCGPreferences(
        client: .default(),
        defaults: .standard,
        logger: TCGLogging.logger(from: TCGPreferences.self)
    )
    @State private var pricePrivacy = TCGPricePrivacy(defaults: .standard)
    @State private var cards = TCGCards.default()
    @State private var collections = TCGCollections(
        client: .default(),
        defaults: .standard,
        logger: TCGLogging.logger(from: TCGCollections.self)
    )
    @State private var wishlist: TCGWishlist?
    @State private var search = TCGSearch.default()
    @State private var sets: TCGSets
    @State private var offline = OfflineCollection(
        client: .default(),
        defaults: .standard,
        store: .init(
            root: URL.applicationSupportDirectory.appending(path: "OfflineCollection")
        ),
        grant: OfflineCollectionGrant(namespace: "local"),
        hasFreshAuthToken: nil,
        logger: TCGLogging.logger(from: OfflineCollection.self),
        loadBrowsingCache: TCGCards.savedCollection
    )

    public init() {
        let client = TCGClient.default()
        let auth = KamaalAuth(
            client: client.auth,
            configuration: KamaalAuthConfiguration(
                appName: String(localized: "Mintomo", bundle: .module),
                storageNamespace: TCGClient.authenticationStorageNamespace,
                allowsResendingVerificationEmail: true
            )
        )
        _auth = State(initialValue: auth)
        let accountID = { auth.session?.email }
        _sets = State(
            initialValue: TCGSets(
                client: client.sets,
                accountID: accountID,
                cacheRoot: TCGSets.defaultCacheRoot,
                now: { .now },
                logger: TCGLogging.logger(from: TCGSets.self),
                preferences: .standard
            )
        )
        _wishlist = State(
            initialValue: client.wishlist.map { client in
                TCGWishlist(
                    client: client,
                    accountID: accountID,
                    cacheRoot: TCGWishlist.defaultCacheRoot,
                    now: { .now },
                    logger: TCGLogging.logger(from: TCGWishlist.self)
                )
            }
        )
        TCGNavigationAppearance.install()
    }

    public var body: some Scene {
        WindowGroup {
            OfflineCollectionHost(
                auth: auth,
                offline: offline,
                didPromptForStartupUnlock: $didPromptForStartupUnlock
            ) { startup, unlock in
                TCGAppTabs(
                    auth: auth,
                    cards: cards,
                    collections: collections,
                    preferences: preferences,
                    search: search,
                    sets: sets,
                    wishlist: wishlist,
                    offline: offline,
                    startup: startup,
                    unlockCachedCards: unlock
                )
            }
            .maintainCardArtworkCache()
            .environment(\.tcgPricePrivacy, pricePrivacy)
        }
        #if os(macOS)
            Settings {
                TCGAppSettings(cards: cards, offline: offline)
                    .tcgCards(cards)
                    .environment(\.tcgCollections, collections)
                    .environment(auth)
                    .environment(\.tcgPreferences, preferences)
                    .environment(\.tcgPricePrivacy, pricePrivacy)
                    .frame(width: 450)
            }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    SettingsLink { Text("Settings…") }
                        .keyboardShortcut(",", modifiers: .command)
                }
            }
        #endif
    }
}
