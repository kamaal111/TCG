import SwiftUI
import TCGDesignSystem

struct CardTagEditorFields: View {
    @Binding var tags: [CardFormTag]
    let hasError: Bool
    @State private var showsTagPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Tags", bundle: .module).font(.headline)
                Spacer()
                Button {
                    showsTagPicker = true
                } label: {
                    Label {
                        Text("Add Tag", bundle: .module)
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
                .disabled(tags.count >= CardFormTag.maximumCount && !hasError)
            }
            ForEach(tags) { tag in
                HStack {
                    CardTagChip(name: tag.name, colorHex: tag.colorHex)
                    Spacer()
                    Button {
                        tags.removeAll { $0.id == tag.id }
                    } label: {
                        Image(systemName: "xmark.circle")
                            .accessibilityLabel(Text("Remove tag \(tag.name)", bundle: .module))
                    }
                    .buttonStyle(.borderless)
                }
            }
            if hasError {
                Text("Check your selected tags. If a name already exists, choose the saved tag.", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showsTagPicker) {
            CardTagPicker(
                title: Text("Tags", bundle: .module),
                allowsClearing: false,
                selectedID: nil,
                initialSearch: hasError ? firstDraftName ?? "" : "",
                needsFreshPage: hasError,
                onSelect: { tag in if let tag { selectTag(.existing(tag)) } },
                onCreate: { selectTag(.draft($0)) }
            )
        }
    }

    private var firstDraftName: String? {
        tags.first {
            if case .draft = $0 { return true }
            return false
        }?.name
    }

    private func selectTag(_ tag: CardFormTag) {
        if let index = tags.firstIndex(where: { $0.id == tag.id }) {
            if case .existing = tag { tags[index] = tag }
        } else if tags.count < CardFormTag.maximumCount {
            tags.append(tag)
        }
    }
}
