import SwiftUI

struct TCGCollectionSearchField<HelpContent: View>: View {
    let search: TCGCollectionSearch<HelpContent>
    let focus: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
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
            .padding(10)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(.quaternary)
                    .allowsHitTesting(false)
            }

            if let help = search.help {
                TCGCollectionSearchHelpButton(help: help)
            }
        }
    }
}
