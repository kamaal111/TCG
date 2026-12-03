import Foundation
import KamaalExtensions
import TCGCache

package enum CachedListLoad {
    package static func isFresh(_ checkedAt: Date?, at now: Date) -> Bool {
        CacheFreshness.isFresh(checkedAt, at: now, lifetime: 15 * 60)
    }

    package static func restoreWithoutFetching(checkedAt: Date?, now: Date, force: Bool) -> Bool {
        !force && isFresh(checkedAt, at: now)
    }

    package static func store<Entry, Scope: Equatable>(
        _ entry: Entry,
        in entries: inout [Entry],
        keyedBy scope: KeyPath<Entry, Scope>,
        keeping pinned: Scope
    ) {
        entries.removeAll { $0[keyPath: scope] == entry[keyPath: scope] }
        entries.prepend(entry)
        let limit = entries.contains { $0[keyPath: scope] == pinned } ? 9 : 8
        if entries.count > limit, let last = entries.lastIndex(where: { $0[keyPath: scope] != pinned }) {
            entries.remove(at: last)
        }
    }
}
