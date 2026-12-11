import SwiftUI

struct TCGCollectionSearchField<HelpContent: View, SearchOverlay: View, Filters: View>: View {
    let search: TCGCollectionSearch<HelpContent, SearchOverlay>
    let focus: FocusState<Bool>.Binding

    @ViewBuilder let filters: () -> Filters

    var body: some View {
        HStack(spacing: 8) {
            filters()
            styledField
            if let help = search.help {
                TCGCollectionSearchHelpButton(help: help)
            }
        }
    }

    @ViewBuilder
    private var styledField: some View {
        #if os(iOS)
            if #available(iOS 26, *) {
                field
                    .glassEffect(.regular, in: Capsule())
            } else {
                field
                    .background(.regularMaterial, in: Capsule())
            }
        #else
            field
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(.quaternary)
                        .allowsHitTesting(false)
                }
        #endif
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField(text: search.query) { search.prompt }
                .textFieldStyle(.plain)
                .focused(focus)
                .autocorrectionDisabled()
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                #endif
                .onSubmit {
                    if let onSubmit = search.onSubmit {
                        Task { await onSubmit() }
                    }
                }

            if !search.query.wrappedValue.isEmpty {
                Button {
                    search.query.wrappedValue = ""
                    focus.wrappedValue = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Clear search", bundle: .module))
            }
        }
        #if os(iOS)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
        #else
            .padding(10)
        #endif
    }
}
