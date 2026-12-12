import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGFeatureUI
import TCGListSupport
import TCGModels
import TCGSearchHelp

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
            model.resetLanguages(for: game)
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
            search: TCGCollectionSearch(
                query: $model.query,
                prompt: Text("Set name or code", bundle: .module),
                focus: nil,
                help: TCGCollectionSearchHelp { TCGSearchHelpView(.sets) },
                onSubmit: nil,
                overlayAboveField: EmptyView()
            ),
            usesGridLayout: false,
            hidesScrollBackground: false,
            onRefresh: refresh
        ) {
            TCGSortFilterControls(
                summary: [TCGSortFilterControls.gameLabel(gameBinding.wrappedValue)],
                controls: [.game(selection: gameBinding)],
                options: listOptions
            )
        } content: {
            if let flatSection = request.flatSection {
                section(flatSection, grouped: false)
            } else {
                if model.showsMySets {
                    section(.inProgress, grouped: true)
                }
                if model.showsOtherSets {
                    section(.all, grouped: true)
                }
            }
        }
    }

    private var listOptions: [TCGSortFilterControls.ListOption] {
        [
            .sort(
                [
                    .init(
                        key: CatalogSetListOptions.ownedCount,
                        ascending: Text("Cards owned, low to high", bundle: .module),
                        descending: Text("Cards owned, high to low", bundle: .module)
                    )
                ],
                title: Text("Sort", bundle: .module),
                defaultLabel: Text("Catalog order", bundle: .module),
                selection: $model.options
            ),
            .flag(
                CatalogSetListOptions.ownedOnly,
                title: Text("Ownership", bundle: .module),
                enabled: Text("My sets only", bundle: .module),
                disabled: Text("All sets", bundle: .module),
                selection: $model.options
            ),
        ]
            + [
                .languages(
                    for: gameSelection.game,
                    selection: Binding(
                        get: { model.languages(for: gameSelection.game) },
                        set: { model.setLanguages($0, for: gameSelection.game) }
                    )
                )
            ].compactMap { $0 }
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

    private func section(_ section: TCGSetsScreenModel.Section, grouped: Bool) -> some View {
        let page = model.page(for: section)
        return TCGCollectionListSection(
            data: model.listData(
                for: section,
                using: sets,
                request: { request },
                isVisible: { isVisible && path.isEmpty }
            )
        ) { items in
            let entries = items.map { (id: "\(section.rawValue):\($0.id)", summary: $0) }
            TCGCollectionRows(
                items: entries,
                id: \.id,
                loadingTitle: page.showsInitialLoading ? Text("Loading sets…", bundle: .module) : nil
            ) { entry in
                NavigationLink(value: CatalogSetDestination(game: gameSelection.game, set: entry.summary.set)) {
                    CatalogSetRow(summary: entry.summary)
                        .contentShape(Rectangle())
                }
                #if os(macOS)
                    .buttonStyle(.plain)
                #endif
            }
            if model.showsEmptyState(for: section, grouped: grouped) {
                Text("No sets found", bundle: .module)
                    .foregroundStyle(.secondary)
            }
        } header: {
            if grouped { sectionTitle(section) }
        }
    }

    @ViewBuilder
    private func sectionTitle(_ section: TCGSetsScreenModel.Section) -> some View {
        switch section {
        case .inProgress: Text("My sets", bundle: .module)
        case .all: Text("Other sets", bundle: .module)
        case .allSets: EmptyView()
        }
    }

}
