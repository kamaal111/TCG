import SwiftUI
import TCGClient
import TCGDesignSystem

public struct TCGManageCardTagsScreen: View {
    public init() {}

    public var body: some View { CardTagPicker() }
}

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
    @State private var editedTag: CardTag?
    @State private var revision = 0
    @State private var needsFreshPage: Bool
    @State private var continuationTask: Task<Void, Never>?

    private let title: Text
    private let allowsClearing: Bool
    private let selectedID: UUID?
    private let onSelect: ((CardTag?) -> Void)?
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

    fileprivate init() {
        title = Text("Tags", bundle: .module)
        allowsClearing = false
        selectedID = nil
        onSelect = nil
        onCreate = nil
        _search = State(initialValue: "")
        _needsFreshPage = State(initialValue: true)
    }

    private struct Search: Equatable {
        let query: String
        let revision: Int
    }

    private static var emptyPages: TCGCollectionListSession<CardTag, UUID> {
        .init(rows: [], pagination: .init(nextCursor: nil, visitedCursors: [], pageCount: 0), identity: \.id)
    }

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var request: Search { .init(query: query, revision: revision) }
    private var isManaging: Bool { onSelect == nil }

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
                            if isManaging {
                                editedTag = tag
                            } else {
                                select(tag)
                            }
                        } label: {
                            HStack {
                                CardTagChip(name: tag.name, colorHex: tag.colorHex)
                                Spacer()
                                if selectedID == tag.id { Image(systemName: "checkmark") }
                                if isManaging {
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isManaging && cards.isReadOnly)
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
            CardTagEditor(mode: .create(String(query.prefix(60))) { createdTag = $0 })
        }
        .sheet(item: $editedTag) { tag in
            CardTagEditor(mode: .edit(tag) { await update(tag, with: $0) })
        }
        .onDisappear { continuationTask?.cancel() }
        .task(id: request) { [request] in
            continuationTask?.cancel()
            hasError = false
            isLoading = false
            if !request.query.isEmpty && !needsFreshPage {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
            await load(request: request, cursor: nil, force: needsFreshPage)
        }
    }

    private func addedDraft() {
        guard let createdTag else { return }
        onCreate?(createdTag)
        dismiss()
    }

    private func update(_ tag: CardTag, with values: NewCardTag) async -> Result<CardTag, UpdateCardTagError> {
        let result = await cards.updateTag(id: tag.id, with: values)
        if case .success = result {
            needsFreshPage = true
            revision += 1
        }
        return result
    }

    private func select(_ tag: CardTag?) {
        onSelect?(tag)
        dismiss()
    }

    private func loadContinuation(cursor: String?, force: Bool) {
        let request = request
        continuationTask = Task { await load(request: request, cursor: cursor, force: force) }
    }

    private func load(request: Search, cursor: String?, force: Bool) async {
        guard !isLoading, self.request == request else { return }
        isLoading = true
        hasError = false
        let session = completedSearch == request.query ? pages : Self.emptyPages
        let result = await session.read(
            cursor == nil ? .refresh : .nextPage,
            rows: \.entries,
            nextCursor: \.nextCursor,
            invalidCursor: ListCardTagsError.unavailable,
            isCurrent: { self.request == request },
            fetch: { cursor in
                await cards.listTags(query: request.query, cursor: cursor, force: force)
                    .map { page in
                        page.nextCursor == cursor ? .init(entries: page.entries, nextCursor: nil) : page
                    }
            }
        )
        guard !Task.isCancelled, self.request == request else { return }

        isLoading = false
        switch result {
        case .success(nil): break
        case .success(let loaded?):
            pages = loaded.pages
            completedSearch = request.query
            needsFreshPage = false
        case .failure:
            hasError = true
            failedCursor = cursor
        }
    }
}

private struct CardTagEditor: View {
    enum Mode {
        case create(String, (NewCardTag) -> Void)
        case edit(CardTag, (NewCardTag) async -> Result<CardTag, UpdateCardTagError>)
    }

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var hex: String
    @State private var isSaving = false
    @State private var error: UpdateCardTagError?
    private let mode: Mode

    init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .create(let name, _):
            _name = State(initialValue: name)
            _hex = State(initialValue: CardTagColor.presets[0].hex)
        case .edit(let tag, _):
            _name = State(initialValue: tag.name)
            _hex = State(initialValue: tag.colorHex)
        }
    }

    private var tagName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    }
    private var color: CardTagColor? { CardTagColor(hex: hex) }
    private var canSubmit: Bool {
        guard !isSaving, !tagName.isEmpty, tagName.unicodeScalars.count <= 60, !tagName.contains("\0"),
            let color
        else { return false }
        if case .edit(let tag, _) = mode { return tagName != tag.name || color.hex != tag.colorHex }
        return true
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var failureMessage: String? {
        switch error {
        case nil: nil
        case .badRequest(let issues):
            if issues.contains(where: { $0.code == "duplicate_tag_name" }) {
                String(localized: "A tag with this name already exists.", bundle: .module)
            } else {
                String(localized: "Check the tag name and color and try again.", bundle: .module)
            }
        case .unauthorized:
            String(localized: "Sign in again to edit this tag.", bundle: .module)
        case .notFound:
            String(localized: "This tag is no longer available.", bundle: .module)
        case .unavailable:
            String(localized: "Couldn’t save the tag. Try again.", bundle: .module)
        }
    }

    var body: some View {
        Form {
            TextField(text: $name) { Text("Tag name", bundle: .module) }
            if let failureMessage { TCGInlineError(failureMessage) }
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
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
        .onChange(of: name) { _, _ in error = nil }
        .onChange(of: hex) { _, _ in error = nil }
        #if os(macOS)
            .frame(width: 380, height: isEditing ? 310 : 280)
        #endif
        .tcgSheet(
            isEditing ? Text("Edit Tag", bundle: .module) : Text("New Tag", bundle: .module),
            closeLabel: Text("Cancel", bundle: .module),
            closeDisabled: isSaving,
            onClose: nil
        ) {
            Button {
                Task { await submit() }
            } label: {
                if isSaving {
                    ProgressView().controlSize(.small)
                } else {
                    isEditing ? Text("Save", bundle: .module) : Text("Add Tag", bundle: .module)
                }
            }
            .disabled(!canSubmit)
        }
    }

    private func submit() async {
        guard canSubmit, let color else { return }
        let values = NewCardTag(name: tagName, colorHex: color.hex)
        switch mode {
        case .create(_, let onCreate):
            onCreate(values)
            dismiss()
        case .edit(_, let onSave):
            isSaving = true
            error = nil
            defer { isSaving = false }
            switch await onSave(values) {
            case .success: dismiss()
            case .failure(let failure): error = failure
            }
        }
    }
}
