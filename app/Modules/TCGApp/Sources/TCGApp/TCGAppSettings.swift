import KamaalAuth
import SwiftUI
import TCGCards
import TCGDesignSystem
import TCGPreferences
import TCGSettings

#if os(iOS)
    struct TCGAppSettingsSheet: ViewModifier {
        @Binding var isPresented: Bool
        let auth: KamaalAuth
        let cards: TCGCards
        let collections: TCGCollections
        let preferences: TCGPreferences
        let offline: OfflineCollection

        func body(content: Content) -> some View {
            content
                .overlay(alignment: .topTrailing) {
                    if !auth.isLoggedIn {
                        TCGSettingsButton()
                            .labelStyle(.iconOnly)
                            .buttonStyle(SignedOutSettingsButtonStyle())
                            .padding(.trailing)
                    }
                }
                .environment(\.tcgSettingsPresentation, $isPresented)
                .sheet(isPresented: $isPresented) {
                    NavigationStack {
                        TCGAppSettings(cards: cards, offline: offline)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button {
                                        isPresented = false
                                    } label: {
                                        Text("Done", bundle: .module)
                                    }
                                }
                            }
                    }
                }
                .environment(auth)
                .tcgCards(cards)
                .environment(\.tcgCollections, collections)
                .environment(\.tcgPreferences, preferences)
        }

        private struct SignedOutSettingsButtonStyle: ButtonStyle {
            func makeBody(configuration: Configuration) -> some View {
                configuration.label
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                    .foregroundStyle(.tint)
                    .opacity(configuration.isPressed ? 0.65 : 1)
            }
        }
    }
#endif

struct TCGAppSettings: View {
    let cards: TCGCards
    let offline: OfflineCollection
    @Environment(KamaalAuth.self) private var auth
    @Environment(\.tcgCollections) private var collections
    @Environment(\.tcgPreferences) private var preferences
    @State private var importFile: ImportFile?

    var body: some View {
        Group {
            if auth.isLoggedIn {
                TCGSettingsScreen(
                    showsSignOut: true,
                    artwork: CardArtworkCacheSettings(),
                    offline: OfflineCollectionSettings(download: offline),
                    onSignOut: { offline.remove() },
                    collectionTransfer: collections == nil ? nil : CollectionTransferControls(),
                    tagDestination: { CardTagPicker().tcgCards(cards) },
                    onExport: { await cards.exportCards().mapError { $0 as any Error } },
                    onDownloadTemplate: { cards.downloadCardsTemplate().mapError { $0 as any Error } },
                    onImport: { importFile = .init(url: $0) }
                )
            } else {
                TCGSettingsScreen<CardArtworkCacheSettings, EmptyView, EmptyView, EmptyView>(
                    showsSignOut: false,
                    artwork: CardArtworkCacheSettings(),
                    offline: nil,
                    onSignOut: nil,
                    collectionTransfer: nil,
                    tagDestination: nil,
                    onExport: nil,
                    onDownloadTemplate: nil,
                    onImport: nil
                )
            }
        }
        .environment(\.tcgCollections, auth.isLoggedIn ? collections : nil)
        .environment(\.tcgPreferences, auth.isLoggedIn ? preferences : nil)
        .onChange(of: auth.isLoggedIn) { _, loggedIn in
            if !loggedIn { importFile = nil }
        }
        .sheet(item: $importFile) { file in
            TCGCardsImportReviewScreen(url: file.url, preferences: preferences).tcgCards(cards)
        }
    }

    private struct ImportFile: Identifiable {
        let id = UUID()
        let url: URL
    }
}
