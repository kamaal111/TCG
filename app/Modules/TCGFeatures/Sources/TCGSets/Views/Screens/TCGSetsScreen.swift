import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGListSupport
import TCGModels

public struct TCGSetsScreen<AddForm: View>: View {
    @Environment(TCGSets.self) private var sets
    @Binding private var path: [CatalogSetDestination]
    @Bindable private var gameSelection: TCGGameSelection
    @State private var model: TCGSetsScreenModel

    private let isVisible: Bool
    private let collectionRevision: Int
    private let onWishlistMembershipChange: (String, Bool) -> Void
    private let addForm: (PricedCard, @escaping () -> Void) -> AddForm

    public init(
        gameSelection: TCGGameSelection,
        path: Binding<[CatalogSetDestination]>,
        isVisible: Bool,
        collectionRevision: Int,
        onWishlistMembershipChange: @escaping (String, Bool) -> Void,
        @ViewBuilder addForm: @escaping (PricedCard, @escaping () -> Void) -> AddForm
    ) {
        self.init(
            gameSelection: gameSelection,
            path: path,
            isVisible: isVisible,
            collectionRevision: collectionRevision,
            model: TCGSetsScreenModel(debounce: CardQueryConfiguration.queryDebounce),
            onWishlistMembershipChange: onWishlistMembershipChange,
            addForm: addForm
        )
    }

    init(
        gameSelection: TCGGameSelection,
        path: Binding<[CatalogSetDestination]>,
        isVisible: Bool,
        collectionRevision: Int,
        model: TCGSetsScreenModel,
        onWishlistMembershipChange: @escaping (String, Bool) -> Void,
        @ViewBuilder addForm: @escaping (PricedCard, @escaping () -> Void) -> AddForm
    ) {
        _model = State(initialValue: model)
        self.gameSelection = gameSelection
        _path = path
        self.isVisible = isVisible
        self.collectionRevision = collectionRevision
        self.onWishlistMembershipChange = onWishlistMembershipChange
        self.addForm = addForm
    }

    public var body: some View {
        NavigationStack(path: $path) {
            setList
                .tcgRootSettingsButton()
                .navigationDestination(for: CatalogSetDestination.self) { destination in
                    SetChecklistScreen(
                        model: .init(
                            destination: destination,
                            sets: sets,
                            debounce: CardQueryConfiguration.queryDebounce
                        ),
                        isVisible: isVisible,
                        collectionRevision: collectionRevision,
                        onWishlistMembershipChange: onWishlistMembershipChange,
                        addForm: addForm
                    )
                }
        }
        .cardArtworkCachePolicy(.search)
        .onChange(of: gameSelection.game) { _, game in
            if path.last?.game != game { path.removeAll() }
        }
        .task(id: isVisible ? request : nil) {
            guard isVisible else { return }
            await model.search(request, using: sets)
        }
    }

    private var setList: some View {
        TCGCollectionList(
            title: Text("Sets", bundle: .module),
            search: TCGCollectionSearch<Text>(
                query: $model.query,
                prompt: Text("Set name or code", bundle: .module),
                focus: nil,
                help: nil,
                onSubmit: nil
            ),
            hidesScrollBackground: false,
            onRefresh: refresh
        ) {
            TCGSortFilterControls(
                summary: [TCGSortFilterControls.gameLabel(gameBinding.wrappedValue)],
                controls: [.game(selection: gameBinding)]
            )
            #if os(iOS)
                sectionHeading(model.firstSection)
            #endif
        } content: {
            if model.showsInProgress {
                section(.inProgress)
            }
            section(.all)
        }
        #if os(iOS)
            .environment(\.defaultMinListRowHeight, 0)
        #endif
    }

    private func refresh() async {
        await model.refresh(request, using: sets)
    }

    private var gameBinding: Binding<CardGame> {
        Binding(get: { CardGame(client: gameSelection.game) }, set: { gameSelection.game = $0.clientGame })
    }

    private var request: TCGSetsScreenModel.Request {
        model.request(game: gameSelection.game, collectionRevision: collectionRevision)
    }

    private func section(_ section: TCGSetsScreenModel.Section) -> some View {
        let page = model.page(for: section)
        return TCGCollectionListSection(
            data: model.listData(
                for: section,
                using: sets,
                request: { request },
                isVisible: { isVisible && path.isEmpty }
            )
        ) { items in
            #if os(iOS)
                if section != model.firstSection {
                    sectionHeading(section)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
                        .listRowSeparator(.hidden)
                }
            #endif
            let entries = items.map { (id: "\(section.rawValue):\($0.id)", summary: $0) }
            TCGCollectionRows(items: entries, id: \.id, onDelete: nil) { entry in
                NavigationLink(value: CatalogSetDestination(game: gameSelection.game, set: entry.summary.set)) {
                    CatalogSetRow(summary: entry.summary)
                        .contentShape(Rectangle())
                }
                #if os(macOS)
                    .buttonStyle(.plain)
                #endif
            }
            if section == .all && page.showsEmpty {
                if page.hasLoaded {
                    Text("No sets found", bundle: .module)
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
        } header: {
            #if os(macOS)
                sectionTitle(section)
            #endif
        }
    }

    private func sectionTitle(_ section: TCGSetsScreenModel.Section) -> Text {
        switch section {
        case .inProgress: Text("In progress", bundle: .module)
        case .all: Text("All sets", bundle: .module)
        }
    }

    #if os(iOS)
        private func sectionHeading(_ section: TCGSetsScreenModel.Section) -> some View {
            sectionTitle(section)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
        }
    #endif

}
