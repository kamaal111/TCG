import TCGClient

package struct BinderPageCache<Scope: Hashable> {
    private var pages: [Scope: BinderPageCards] = [:]
    private var recent: [Scope] = []
    private let capacity = 24

    package init() {}

    package subscript(scope: Scope) -> BinderPageCards? { pages[scope] }

    package mutating func store(_ page: BinderPageCards, for scope: Scope) {
        pages[scope] = page
        recent.removeAll { $0 == scope }
        recent.append(scope)
        if recent.count > capacity { pages.removeValue(forKey: recent.removeFirst()) }
    }

    package mutating func removeAll() {
        pages.removeAll()
        recent.removeAll()
    }
}
