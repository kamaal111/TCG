import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGListSupport

struct CardTagPicker: View {
    @Environment(TCGCards.self) private var cards
    @Environment(\.dismiss) private var dismiss
    @State private var search: String
    @State private var pages = CardTagPicker.emptyPages
    @State private var completedSearch: String?
    @State private var isLoading = false
    @State private var failedCursor: String?
    @State private var hasError = false
    @State private var showsCreateForm = false
    @State private var createdTag: NewCardTag?
    @State private var needsFreshPage: Bool
    @State private var continuationTask: Task<Void, Never>?

    private let title: Text
    private let allowsClearing: Bool
    private let selectedID: UUID?
    private let onSelect: (CardTag?) -> Void
    private let onCreate: ((NewCardTag) -> Void)?

    init(
        title: Text,
        allowsClearing: Bool,
        selectedID: UUID?,
        initialSearch: String,
        needsFreshPage: Bool,
        onSelect: @escaping (CardTag?) -> Void,
        onCreate: ((NewCardTag) -> Void)?
    ) {
        self.title = title
        self.allowsClearing = allowsClearing
        self.selectedID = selectedID
        self.onSelect = onSelect
        self.onCreate = onCreate
        _search = State(initialValue: initialSearch)
        _needsFreshPage = State(initialValue: needsFreshPage)
    }

    private static var emptyPages: CursorPages<CardTag, UUID> {
        .init(rows: [], pagination: .init(nextCursor: nil, visitedCursors: [], pageCount: 0), identity: \.id)
    }

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            TextField(text: $search) { Text("Search tags", bundle: .module) }
                .textFieldStyle(.roundedBorder)
                .padding()
            List {
                if allowsClearing {
                    Button {
                        select(nil)
                    } label: {
                        Text("All tags", bundle: .module)
                    }
                }
                if completedSearch == query {
                    ForEach(pages.rows) { tag in
                        Button {
                            select(tag)
                        } label: {
                            HStack {
                                CardTagChip(name: tag.name, colorHex: tag.colorHex)
                                Spacer()
                                if selectedID == tag.id { Image(systemName: "checkmark") }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if pages.rows.isEmpty && !isLoading && !hasError {
                        Text("No tags found", bundle: .module).foregroundStyle(.secondary)
                    }
                }
                if hasError {
                    Text("Couldn’t load tags.", bundle: .module).foregroundStyle(.secondary)
                    Button {
                        loadContinuation(cursor: failedCursor, force: true)
                    } label: {
                        Text("Try Again", bundle: .module)
                    }
                } else if let nextCursor = pages.pagination.nextCursor, completedSearch == query {
                    Button {
                        loadContinuation(cursor: nextCursor, force: false)
                    } label: {
                        Text("Load More", bundle: .module)
                    }
                    .disabled(isLoading)
                }
                if isLoading { ProgressView().controlSize(.small) }
            }
        }
        #if os(macOS)
            .frame(width: 380, height: 420)
        #endif
        .tcgSheet(title, closeLabel: Text("Close", bundle: .module), closeDisabled: false, onClose: nil) {
            if onCreate != nil {
                Button {
                    showsCreateForm = true
                } label: {
                    Text("New Tag", bundle: .module)
                }
            }
        }
        .sheet(isPresented: $showsCreateForm, onDismiss: addedDraft) {
            CardTagEditor(initialName: String(query.prefix(60))) { createdTag = $0 }
        }
        .onDisappear { continuationTask?.cancel() }
        .task(id: query) { [query] in
            continuationTask?.cancel()
            hasError = false
            isLoading = false
            if !query.isEmpty && !needsFreshPage {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
            await load(query: query, cursor: nil, force: needsFreshPage)
        }
    }

    private func addedDraft() {
        guard let createdTag else { return }
        onCreate?(createdTag)
        dismiss()
    }

    private func select(_ tag: CardTag?) {
        onSelect(tag)
        dismiss()
    }

    private func loadContinuation(cursor: String?, force: Bool) {
        let query = query
        continuationTask = Task { await load(query: query, cursor: cursor, force: force) }
    }

    private func load(query: String, cursor: String?, force: Bool) async {
        guard !isLoading, self.query == query else { return }
        isLoading = true
        hasError = false
        let result = await cards.listTags(query: query, cursor: cursor, force: force)
        guard !Task.isCancelled, self.query == query else { return }

        isLoading = false
        switch result {
        case .success(let page):
            var updated = cursor == nil ? Self.emptyPages : pages
            let nextCursor = page.nextCursor == cursor ? nil : page.nextCursor
            guard updated.append(page.entries, nextCursor: nextCursor) else {
                hasError = true
                failedCursor = cursor
                return
            }
            pages = updated
            completedSearch = query
            needsFreshPage = false
        case .failure:
            hasError = true
            failedCursor = cursor
        }
    }
}

private struct CardTagEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var hex = CardTagColor.presets[0].hex
    let onCreate: (NewCardTag) -> Void

    init(initialName: String, onCreate: @escaping (NewCardTag) -> Void) {
        _name = State(initialValue: initialName)
        self.onCreate = onCreate
    }

    private var tagName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    }
    private var color: CardTagColor? { CardTagColor(hex: hex) }
    private var canCreate: Bool { !tagName.isEmpty && tagName.unicodeScalars.count <= 60 && color != nil }

    var body: some View {
        Form {
            TextField(text: $name) { Text("Tag name", bundle: .module) }
            HStack {
                ForEach(CardTagColor.presets, id: \.hex) { preset in
                    Button {
                        hex = preset.hex
                    } label: {
                        Circle()
                            .fill(Color(cgColor: preset.cgColor))
                            .overlay { Circle().strokeBorder(.primary.opacity(0.35), lineWidth: 1) }
                            .overlay {
                                if preset == color {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(preset.prefersBlackText ? Color.black : Color.white)
                                }
                            }
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: preset.hex))
                }
            }
            ColorPicker(
                selection: Binding(
                    get: { (color ?? .presets[0]).cgColor },
                    set: { if let selected = CardTagColor(color: $0) { hex = selected.hex } }
                ),
                supportsOpacity: false
            ) { Text("Custom color", bundle: .module) }
            TextField(text: $hex) { Text("Hex color", bundle: .module) }
            if let color, !tagName.isEmpty {
                CardTagChip(name: tagName, colorHex: color.hex)
            } else if color == nil {
                Text("Enter a six-digit hex color.", bundle: .module).foregroundStyle(.secondary)
            }
        }
        .padding()
        #if os(macOS)
            .frame(width: 380, height: 280)
        #endif
        .tcgSheet(
            Text("New Tag", bundle: .module),
            closeLabel: Text("Cancel", bundle: .module),
            closeDisabled: false,
            onClose: nil
        ) {
            Button {
                guard canCreate, let color else { return }
                onCreate(NewCardTag(name: tagName, colorHex: color.hex))
                dismiss()
            } label: {
                Text("Add Tag", bundle: .module)
            }
            .disabled(!canCreate)
        }
    }
}
