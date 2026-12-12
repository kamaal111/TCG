/// Loads a batch of cursor pages and publishes it as a single list update.
/// A failed or superseded read leaves the last committed presentation intact.
public enum TCGCollectionListLoader {
    /// Returns the complete batch, or `nil` if the read was cancelled or superseded.
    @MainActor
    public static func load<Pages, Failure: Error>(
        _ initial: Pages,
        through depth: Int,
        pagination: (Pages) -> TCGCollectionCursor,
        fetch: @MainActor (Pages) async -> Result<Pages?, Failure>
    ) async -> Result<Pages?, Failure> {
        var pages = initial
        while !Task.isCancelled {
            let result = await fetch(pages)
            guard !Task.isCancelled else { return .success(nil) }
            switch result {
            case .failure(let error): return .failure(error)
            case .success(nil): return .success(nil)
            case .success(let updated?):
                let state = pagination(updated)
                if state.nextCursor == nil || state.pageCount >= depth { return .success(updated) }
                pages = updated
            }
        }
        return .success(nil)
    }
}
