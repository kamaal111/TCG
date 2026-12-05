import KamaalUI
import SwiftUI

public struct TCGCollectionPaginationFooter: View {
    fileprivate nonisolated static var defaultLoadingTitle: Text { Text("Loading more cards…", bundle: .module) }

    let loadingTitle: Text?
    let isLoading: Bool
    let errorDescription: String?
    let failureTitle: Text?
    let retry: () -> Void

    public init(
        isLoading: Bool,
        errorDescription: String?,
        failureTitle: Text?,
        retry: @escaping () -> Void
    ) {
        self.init(
            loadingTitle: Self.defaultLoadingTitle,
            isLoading: isLoading,
            errorDescription: errorDescription,
            failureTitle: failureTitle,
            retry: retry
        )
    }

    public init(
        loadingTitle: Text?,
        isLoading: Bool,
        errorDescription: String?,
        failureTitle: Text?,
        retry: @escaping () -> Void
    ) {
        self.loadingTitle = loadingTitle
        self.isLoading = isLoading
        self.errorDescription = errorDescription
        self.failureTitle = failureTitle
        self.retry = retry
    }

    public var body: some View {
        if isLoading {
            ProgressView {
                if let loadingTitle { loadingTitle }
            }
            .ktakeWidthEagerly()
            .padding()
        } else if failureTitle != nil || errorDescription != nil {
            VStack(spacing: 8) {
                (failureTitle ?? Text("Couldn't load more cards", bundle: .module))
                    .font(.headline)
                if let errorDescription {
                    Text(verbatim: errorDescription)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Button(action: retry) {
                    Text("Try again", bundle: .module)
                }
                .buttonStyle(.bordered)
            }
            .ktakeWidthEagerly()
            .padding()
        }
    }
}

/// Describes the next page of a list or section and the actions that load it.
public struct TCGCollectionPagination<PageID: Hashable> {
    public struct Status {
        let hasContinuation: Bool
        let isLoading: Bool
        let errorDescription: String?
        let loadingTitle: Text?
        let failureTitle: Text?

        public init(hasContinuation: Bool, isLoading: Bool, errorDescription: String?, failureTitle: Text?) {
            self.init(
                hasContinuation: hasContinuation,
                isLoading: isLoading,
                errorDescription: errorDescription,
                loadingTitle: TCGCollectionPaginationFooter.defaultLoadingTitle,
                failureTitle: failureTitle
            )
        }

        public init(
            hasContinuation: Bool,
            isLoading: Bool,
            errorDescription: String?,
            loadingTitle: Text?,
            failureTitle: Text?
        ) {
            self.hasContinuation = hasContinuation
            self.isLoading = isLoading
            self.errorDescription = errorDescription
            self.loadingTitle = loadingTitle
            self.failureTitle = failureTitle
        }
    }

    let status: Status
    let nextPage: () -> PageID?
    let load: (PageID) async -> Void
    let retry: () async -> Void

    var hasContinuation: Bool { status.hasContinuation }

    public init(
        status: Status,
        nextPage: @escaping () -> PageID?,
        load: @escaping (PageID) async -> Void,
        retry: @escaping () async -> Void
    ) {
        self.status = status
        self.nextPage = nextPage
        self.load = load
        self.retry = retry
    }

    public init(
        status: Status,
        nextPage: @escaping () -> PageID?,
        loadMore: @escaping () async -> Void
    ) {
        self.init(status: status, nextPage: nextPage, load: { _ in await loadMore() }, retry: loadMore)
    }
}
