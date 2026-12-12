import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGFeatureUI
import TCGModels
import TCGSearchCore

struct TCGSearchHistoryScreen: View {
    let history: TCGSearchHistoryStore
    let game: ClientCardGame?
    let onSelect: (TCGSearchHistoryEntry) -> Void
    let onRemove: (TCGSearchHistoryEntry) -> Void
    let onClear: () -> Void

    @State private var isConfirmingClear = false

    var body: some View {
        content
            .navigationTitle(Text("Search history", bundle: .module))
            .confirmationDialog(
                Text("Clear search history?", bundle: .module),
                isPresented: $isConfirmingClear,
                titleVisibility: .visible
            ) {
                Button(role: .destructive, action: onClear) {
                    Text("Clear history", bundle: .module)
                }
                Button(role: .cancel) {
                } label: {
                    Text("Cancel", bundle: .module)
                }
            } message: {
                Self.clearMessage(for: game)
            }
    }

    static func clearMessage(for game: ClientCardGame?) -> Text {
        if game == nil {
            Text("This removes your All games searches from this device.", bundle: .module)
        } else {
            Text("This removes searches for the selected game from this device.", bundle: .module)
        }
    }

    @ViewBuilder
    private var content: some View {
        #if os(macOS)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if history.entries(for: game).isEmpty {
                        emptyHistory
                            .frame(maxWidth: .infinity, minHeight: 480)
                    } else {
                        historyHeader
                        historyRows
                    }
                }
                .padding(24)
            }
        #else
            List {
                if history.entries(for: game).isEmpty {
                    emptyHistory
                        .listRowSeparator(.hidden)
                } else {
                    Section {
                        historyRows
                    } header: {
                        historyHeader
                    }
                }
            }
        #endif
    }

    private var historyHeader: some View {
        HStack {
            TCGSortFilterControls.gameLabel(game.map(CardGame.init(client:)))
                .font(.headline)
            Spacer()
            Button {
                isConfirmingClear = true
            } label: {
                Text("Clear history", bundle: .module)
            }
            .buttonStyle(.borderless)
            .textCase(nil)
        }
    }

    private var historyRows: some View {
        TCGSearchHistoryRows(entries: history.entries(for: game), onSelect: onSelect, onRemove: onRemove)
    }

    private var emptyHistory: some View {
        ContentUnavailableView {
            Label {
                Text("No search history", bundle: .module)
            } icon: {
                Image(systemName: "clock")
            }
        } description: {
            Text("Searches that find cards will appear here.", bundle: .module)
        }
    }
}
