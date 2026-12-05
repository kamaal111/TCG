import KamaalUI
import SwiftUI

struct TCGCollectionPaginationContent<PageID: Hashable>: View {
    let pagination: TCGCollectionPagination<PageID>

    var body: some View {
        if pagination.status.hasContinuation {
            TCGScrollPaginationTrigger(pageID: pagination.nextPage(), load: loadCurrentPage)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets())
        }
        TCGCollectionPaginationFooter(
            loadingTitle: pagination.status.loadingTitle,
            isLoading: pagination.status.isLoading,
            errorDescription: pagination.status.errorDescription,
            failureTitle: pagination.status.failureTitle
        ) {
            Task { await pagination.retry() }
        }
        .listRowSeparator(.hidden)
    }

    private func loadCurrentPage(_ page: PageID) {
        Task {
            guard pagination.nextPage() == page else { return }
            await pagination.load(page)
        }
    }
}
