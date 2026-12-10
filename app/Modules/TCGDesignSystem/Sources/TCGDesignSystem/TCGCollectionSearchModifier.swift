import SwiftUI

extension View {
    public func tcgCollectionSearch<HelpContent: View>(_ search: TCGCollectionSearch<HelpContent>?) -> some View {
        modifier(TCGCollectionSearchModifier(search: search))
    }
}

private struct TCGCollectionSearchModifier<HelpContent: View>: ViewModifier {
    @FocusState private var defaultSearchFocus: Bool

    let search: TCGCollectionSearch<HelpContent>?

    func body(content: Content) -> some View {
        if let search {
            #if os(macOS)
                VStack(spacing: 0) {
                    searchField(search)
                        .padding(.horizontal, 24)
                        .padding(.top, 24)
                        .padding(.bottom, 8)
                    content
                }
            #else
                if #available(iOS 26, *) {
                    content.safeAreaBar(edge: .bottom, spacing: 0) {
                        bottomSearchBar(search)
                    }
                } else {
                    content.safeAreaInset(edge: .bottom, spacing: 0) {
                        bottomSearchBar(search)
                    }
                }
            #endif
        } else {
            content
        }
    }

    private func searchField(_ search: TCGCollectionSearch<HelpContent>) -> some View {
        let focus = search.focus ?? $defaultSearchFocus
        return TCGSearchKeyboardScope(focus: focus) {
            TCGCollectionSearchField(search: search, focus: focus)
        }
    }

    #if os(iOS)
        private func bottomSearchBar(_ search: TCGCollectionSearch<HelpContent>) -> some View {
            searchField(search)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
        }
    #endif
}
