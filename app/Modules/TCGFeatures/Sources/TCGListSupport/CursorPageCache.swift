import Foundation

package struct CachedCursorPage<Value: Sendable>: Sendable {
    package let id: UUID
    package let value: Value

    package func map<Mapped: Sendable>(_ transform: (Value) -> Mapped) -> CachedCursorPage<Mapped> {
        .init(id: id, value: transform(value))
    }
}

/// Caches successful pages by scope and cursor, coalescing concurrent reads of the same page.
/// A successful fetch with a nil cursor replaces the cached page chain for that scope.
@MainActor
package final class CursorPageCache<Scope: Codable & Hashable & Sendable, Page: Codable & Sendable, Failure: Error> {
    package struct Storage {
        fileprivate let accountID: (() -> String?)?
        fileprivate let root: URL
        fileprivate let namespace: String

        package init(accountID: (() -> String?)?, root: URL, namespace: String) {
            self.accountID = accountID
            self.root = root
            self.namespace = namespace
        }
    }

    package struct Policy {
        fileprivate let lifetime: TimeInterval
        fileprivate let capacity: Int
        fileprivate let failures: (signedOut: Failure, invalidated: Failure)

        package init(lifetime: TimeInterval, capacity: UInt, failures: (signedOut: Failure, invalidated: Failure)) {
            self.lifetime = lifetime
            self.capacity = Int(clamping: capacity)
            self.failures = failures
        }
    }

    private struct Key: Codable, Hashable, Sendable {
        let scope: Scope
        let cursor: String?
    }

    private struct Entry: Codable, Sendable {
        let id: UUID
        let key: Key
        let page: Page
        let fetchedAt: Date
    }

    private struct Pending {
        let id: UUID
        let task: Task<Result<Entry, Failure>, Never>
    }

    private let snapshots: AccountSnapshotCache<Entry>
    private let policy: Policy
    private let now: () -> Date
    private var generation = UUID()
    private var entries: [Entry] = []
    private var pending: [Key: Pending] = [:]

    package init(storage: Storage, policy: Policy, now: @escaping () -> Date) {
        self.policy = policy
        self.now = now
        snapshots = AccountSnapshotCache(accountID: storage.accountID, root: storage.root, namespace: storage.namespace)
    }

    package func updateAccount() {
        guard let entries = snapshots.updateAccount() else { return }
        generation = UUID()
        cancelPending()
        self.entries = entries
    }

    package func invalidate() {
        updateAccount()
        generation = UUID()
        cancelPending()
        entries.removeAll()
        snapshots.write(entries)
    }

    package func freshFirstPageID(for scope: Scope) -> UUID? {
        updateAccount()
        return freshEntry(for: Key(scope: scope, cursor: nil))?.id
    }

    package func load(
        scope: Scope,
        cursor: String?,
        force: Bool,
        fetch: @MainActor @escaping () async -> Result<Page, Failure>
    ) async -> Result<CachedCursorPage<Page>, Failure> {
        updateAccount()
        guard snapshots.canLoad else { return .failure(policy.failures.signedOut) }

        let key = Key(scope: scope, cursor: cursor)
        let result: Result<Entry, Failure>
        let generation = self.generation
        if !force, let cached = freshEntry(for: key) {
            result = .success(cached)
        } else {
            let task: Task<Result<Entry, Failure>, Never>
            if !force, let existing = pending[key] {
                task = existing.task
            } else {
                task = start(key, fetch: fetch)
            }
            result = await task.value
        }
        updateAccount()
        guard generation == self.generation else { return .failure(policy.failures.invalidated) }
        return result.map { entry in .init(id: entry.id, value: entry.page) }
    }

    private func start(
        _ key: Key,
        fetch: @MainActor @escaping () async -> Result<Page, Failure>
    ) -> Task<Result<Entry, Failure>, Never> {
        if key.cursor == nil { cancelPending(in: key.scope) }
        pending[key]?.task.cancel()
        let id = UUID()
        let task = Task<Result<Entry, Failure>, Never> {
            guard !Task.isCancelled else { return .failure(policy.failures.invalidated) }
            let result = await fetch()
            updateAccount()
            guard pending[key]?.id == id else { return .failure(policy.failures.invalidated) }
            pending[key] = nil
            return result.map { value in
                let entry = Entry(id: id, key: key, page: value, fetchedAt: now())
                storeEntry(entry)
                return entry
            }
        }
        pending[key] = Pending(id: id, task: task)
        return task
    }

    private func storeEntry(_ entry: Entry) {
        if entry.key.cursor == nil {
            cancelPending(in: entry.key.scope)
            entries.removeAll { $0.key.scope == entry.key.scope }
        } else {
            entries.removeAll { $0.key == entry.key }
        }
        entries.removeAll { !isFresh($0, at: entry.fetchedAt) }
        entries.insert(entry, at: 0)
        if entries.count > policy.capacity { entries.removeLast(entries.count - policy.capacity) }
        snapshots.write(entries)
    }

    private func cancelPending(in scope: Scope) {
        for key in pending.keys.filter({ $0.scope == scope }) {
            pending.removeValue(forKey: key)?.task.cancel()
        }
    }

    private func cancelPending() {
        for request in pending.values { request.task.cancel() }
        pending.removeAll()
    }

    private func freshEntry(for key: Key) -> Entry? {
        guard let index = entries.firstIndex(where: { $0.key == key }), isFresh(entries[index], at: now())
        else { return nil }
        let entry = entries[index]
        if index > 0 {
            entries.remove(at: index)
            entries.insert(entry, at: 0)
        }
        return entry
    }

    private func isFresh(_ entry: Entry, at time: Date) -> Bool {
        CachedListLoad.isFresh(entry.fetchedAt, at: time, lifetime: policy.lifetime)
    }
}
