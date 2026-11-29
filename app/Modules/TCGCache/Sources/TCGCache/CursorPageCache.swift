import Foundation

public enum CursorPageSource: String, Sendable {
    case cache, network
    case sharedRequest = "shared_request"
}

public struct CachedCursorPage<Value: Sendable>: Sendable {
    public let id: UUID
    public let value: Value
    public let source: CursorPageSource

    public func map<Mapped: Sendable>(_ transform: (Value) -> Mapped) -> CachedCursorPage<Mapped> {
        .init(id: id, value: transform(value), source: source)
    }
}

/// Caches successful pages by scope and cursor, coalescing concurrent reads of the same page.
/// A successful fetch with a nil cursor replaces the cached page chain for that scope.
@MainActor
public final class CursorPageCache<Scope: Codable & Hashable & Sendable, Page: Codable & Sendable, Failure: Error> {
    public struct Storage {
        fileprivate let accountID: (() -> String?)?
        fileprivate let root: URL
        fileprivate let namespace: String

        public init(accountID: (() -> String?)?, root: URL, namespace: String) {
            self.accountID = accountID
            self.root = root
            self.namespace = namespace
        }
    }

    public struct Policy {
        fileprivate let lifetime: TimeInterval
        fileprivate let capacity: Int
        fileprivate let failures: (signedOut: Failure, invalidated: Failure)

        public init(lifetime: TimeInterval, capacity: UInt, failures: (signedOut: Failure, invalidated: Failure)) {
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

    private let snapshots: AccountSnapshotCache<Entry>
    private let policy: Policy
    private let now: () -> Date
    private var generation = UUID()
    private var entries: [Entry] = []
    private let requests = InFlightRequests<Key, Result<Entry, Failure>>()

    public init(storage: Storage, policy: Policy, now: @escaping () -> Date) {
        self.policy = policy
        self.now = now
        snapshots = AccountSnapshotCache(accountID: storage.accountID, root: storage.root, namespace: storage.namespace)
    }

    public func updateAccount() {
        guard let entries = snapshots.updateAccount() else { return }
        generation = UUID()
        requests.clear()
        self.entries = entries
    }

    public func invalidate() {
        updateAccount()
        generation = UUID()
        requests.clear()
        entries.removeAll()
        snapshots.write(entries)
    }

    public func freshFirstPageID(for scope: Scope) -> UUID? {
        updateAccount()
        return freshEntry(for: Key(scope: scope, cursor: nil))?.id
    }

    public func load(
        scope: Scope,
        cursor: String?,
        force: Bool,
        fetch: @MainActor @escaping () async -> Result<Page, Failure>
    ) async -> Result<CachedCursorPage<Page>, Failure> {
        updateAccount()
        guard snapshots.canLoad else { return .failure(policy.failures.signedOut) }

        let key = Key(scope: scope, cursor: cursor)
        let result: Result<Entry, Failure>
        let source: CursorPageSource
        let generation = self.generation
        if !force, let cached = freshEntry(for: key) {
            source = .cache
            result = .success(cached)
        } else {
            let task: Task<Result<Entry, Failure>, Never>
            if !force, let existing = requests.request(for: key) {
                source = .sharedRequest
                task = existing.task
            } else {
                source = .network
                task = start(key, fetch: fetch)
            }
            result = await task.value
        }
        updateAccount()
        guard generation == self.generation else { return .failure(policy.failures.invalidated) }
        return result.map { entry in .init(id: entry.id, value: entry.page, source: source) }
    }

    private func start(
        _ key: Key,
        fetch: @MainActor @escaping () async -> Result<Page, Failure>
    ) -> Task<Result<Entry, Failure>, Never> {
        if key.cursor == nil { requests.cancel { $0.scope == key.scope } }
        return requests.start(key) { id in
            guard !Task.isCancelled else { return .failure(self.policy.failures.invalidated) }
            let result = await fetch()
            self.updateAccount()
            guard self.requests.isCurrent(id, for: key) else { return .failure(self.policy.failures.invalidated) }
            return result.map { value in
                let entry = Entry(id: id, key: key, page: value, fetchedAt: self.now())
                self.storeEntry(entry)
                return entry
            }
        }.task
    }

    private func storeEntry(_ entry: Entry) {
        if entry.key.cursor == nil {
            requests.cancel { $0.scope == entry.key.scope && $0.cursor != nil }
            entries.removeAll { $0.key.scope == entry.key.scope }
        } else {
            entries.removeAll { $0.key == entry.key }
        }
        entries.removeAll { !isFresh($0, at: entry.fetchedAt) }
        entries.insert(entry, at: 0)
        if entries.count > policy.capacity { entries.removeLast(entries.count - policy.capacity) }
        snapshots.write(entries)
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
        CacheFreshness.isFresh(entry.fetchedAt, at: time, lifetime: policy.lifetime)
    }
}
