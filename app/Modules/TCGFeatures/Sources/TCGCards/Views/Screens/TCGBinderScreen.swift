import KamaalExtensions
import SwiftUI
import TCGClient
import TCGCollectionsCore
import TCGDesignSystem

struct TCGBinderScreen: View {
    @Environment(\.isEditingCollection) private var isEditingCollection
    @Environment(\.tcgCollections) private var collections
    @Environment(TCGCards.self) private var cards
    let collection: CardBinderCollection
    @State private var pageIndex = 0
    @State private var selection: BinderSlotSelection?
    @State private var isDeletingPage = false
    @State private var isSavingLayout = false

    var body: some View {
        VStack(spacing: 12) {
            if !collection.pages.isEmpty {
                BinderSpreadView(
                    content: .init(collection: collection, canArrange: canArrange),
                    pageIndex: $pageIndex,
                    actions: .init(
                        selectSlot: { selection = $0 },
                        deletePage: { isDeletingPage = true },
                        moveSlot: moveSlot
                    )
                )
            } else {
                ContentUnavailableView {
                    Label {
                        Text("No pages", bundle: .module)
                    } icon: {
                        Image(systemName: "rectangle.stack")
                    }
                } description: {
                    if !cards.isReadOnly { Text("Add an empty page to start arranging cards.", bundle: .module) }
                }
            }
            if !cards.isReadOnly {
                BinderPageActions(
                    addPage: { Task { await addPage() } },
                    selectedPageNumber: currentPage == nil ? nil : pageIndex + 1,
                    insertPage: { side in Task { await insertPage(side) } }
                )
                .disabled(!canArrange)
            }

        }
        .padding()
        .navigationTitle(collection.isUnfiled ? String(localized: "Unfiled", bundle: .module) : collection.name)
        .onChange(of: collection.pages.count) { pageIndex = min(pageIndex, max(0, collection.pages.count - 1)) }
        .sheet(item: $selection) { selection in
            if let collections, !cards.isReadOnly, isEditingCollection || selection.card == nil {
                CollectionSlotEditor(collection: collection, selection: selection, collections: collections)
            } else if let card = selection.card {
                TCGCardDetailScreen(model: .init(card: card))
            }
        }
        .confirmationDialog(
            Text("Delete this page? Its cards will become unplaced.", bundle: .module),
            isPresented: $isDeletingPage,
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                Task {
                    await deleteCurrentPage()
                }
            } label: {
                Text("Delete page", bundle: .module)
            }
        }
    }

    private var currentPage: BinderPage? {
        pageIndex >= 0 ? collection.pages.at(pageIndex) : nil
    }

    private var canArrange: Bool {
        !cards.isReadOnly && !isSavingLayout && collections?.isWorking != true
    }

    private var latestCollection: CardBinderCollection? {
        guard let selected = collections?.selected else { return nil }
        guard selected.id == collection.id else { return nil }
        return selected
    }

    private func addPage() async {
        guard canArrange else { return }
        guard var updated = latestCollection, updated.pages.isEmpty else { return }
        let pageID = UUID()
        updated.pages.append(BinderPage(id: pageID, slots: []))
        isSavingLayout = true
        await saveLayout(updated, selecting: pageID)
    }

    private func insertPage(_ side: BinderLayout.PageInsertion) async {
        guard canArrange else { return }
        guard let latest = await fullLayout() else { return }
        guard let page = currentPage else { return }
        let newPageID = UUID()
        guard let updated = BinderLayout.insertingEmptyPage(in: latest, beside: page.id, side: side, pageID: newPageID)
        else {
            return
        }
        isSavingLayout = true
        await saveLayout(updated, selecting: newPageID)
    }

    private func moveSlot(_ payload: BinderSlotDragPayload, to destination: BinderPosition) -> Bool {
        guard canArrange else { return false }
        isSavingLayout = true
        Task {
            guard let latest = await fullLayout(), payload.matches(latest),
                let updated = BinderLayout.movingSlot(in: latest, from: payload.source, to: destination)
            else {
                isSavingLayout = false
                return
            }
            await saveLayout(updated, selecting: nil)
        }
        return true
    }

    private func fullLayout() async -> CardBinderCollection? {
        guard let latest = latestCollection, let collections else { return nil }
        switch await collections.fullLayout(latest) {
        case .success(let layout): return layout
        case .failure(let failure):
            collections.error = failure
            return nil
        }
    }

    private func saveLayout(_ updated: CardBinderCollection, selecting pageID: UUID?) async {
        defer { isSavingLayout = false }
        guard await collections?.save(updated, using: cards) == true else { return }
        guard let saved = latestCollection else { return }
        if let pageID, let index = saved.pages.firstIndex(where: { $0.id == pageID }) {
            pageIndex = index
        }
    }

    private func deleteCurrentPage() async {
        guard isEditingCollection else { return }
        guard canArrange else { return }
        guard let page = currentPage else { return }
        guard var updated = await fullLayout() else { return }
        updated.pages.removeAll { $0.id == page.id }
        isSavingLayout = true
        await saveLayout(updated, selecting: nil)
    }

}
