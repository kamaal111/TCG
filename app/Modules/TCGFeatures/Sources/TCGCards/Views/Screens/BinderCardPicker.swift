import KamaalExtensions
import KamaalUI
import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGSearchHelp

struct BinderCardPicker: View {
    private enum Metrics {
        static let minimumWidth: CGFloat = 300
        static let minimumHeight: CGFloat = 400
    }

    struct Content {
        let data: TCGCollectionListData<CardWithPrice, TCGScrollPageID<Int>>
        let selection: UUID?
        var isLoading = false
        var error: String?
    }

    struct Actions {
        let choose: (CardWithPrice) -> Void
        var addMore: (() -> Void)?
        var search: (() async -> Void)?
    }

    struct EmptyMessage: View {
        let hasError: Bool
        let hasQuery: Bool

        var body: some View {
            ContentUnavailableView {
                Label {
                    if hasError {
                        Text("Couldn’t load cards", bundle: .module)
                    } else if hasQuery {
                        Text("No matching cards", bundle: .module)
                    } else {
                        Text("No cards", bundle: .module)
                    }
                } icon: {
                    Image(systemName: hasError ? "exclamationmark.triangle" : "rectangle.stack")
                }
            }
        }
    }

    let content: Content
    @Binding var query: String
    let unfiled: Bool
    let actions: Actions
    private var selection: UUID? { content.selection }

    var body: some View {
        pickerContent
            .toolbar {
                if let addMore = actions.addMore {
                    ToolbarItem(placement: .primaryAction) {
                        TCGNavigationButton(action: addMore) { Text("Add more", bundle: .module) }
                    }
                }
            }
            .task(id: query.trimmingByWhitespacesAndNewLines) {
                guard let search = actions.search else { return }
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                await search()
            }
    }

    private var pickerContent: some View {
        TCGCollectionList(
            title: nil,
            search: .init(
                query: $query,
                help: TCGCollectionSearchHelp { TCGSearchHelpView(.binderPicker(unfiled: unfiled)) }
            ),
            hidesScrollBackground: false,
            onRefresh: nil,
            data: content.data
        ) {
            EmptyView()
        } content: { items in
            TCGCollectionRows(
                items: items,
                id: \.card.id,
                loadingTitle: content.isLoading ? Text("Loading cards…", bundle: .module) : nil,
                row: cardRow
            )
        }
        .overlay {
            if content.data.items.isEmpty && !content.data.hasMoreItems && !content.isLoading {
                EmptyMessage(
                    hasError: content.error != nil,
                    hasQuery: !query.trimmingByWhitespacesAndNewLines.isEmpty
                )
            }
        }
        .frame(minWidth: Metrics.minimumWidth, minHeight: Metrics.minimumHeight)
    }

    private func cardRow(_ card: CardWithPrice) -> some View {
        Button {
            actions.choose(card)
        } label: {
            HStack {
                BinderCardLabel(card: card)
                Spacer()
                if selection == card.card.id {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .ktakeWidthEagerly(alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == card.card.id ? .isSelected : [])
        .help(Text("Choose \(card.card.name)", bundle: .module))
    }
}
