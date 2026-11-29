import Foundation

@MainActor
public final class AccountSnapshotCache<Entry: Codable> {
    private let accountID: (() -> String?)?
    private let store: AccountSnapshotStore<[Entry]>?

    public var canLoad: Bool { store?.hasActiveAccount ?? true }
    public var isPersistent: Bool { store != nil }

    public init(accountID: (() -> String?)?, root: URL, namespace: String) {
        self.accountID = accountID
        store = accountID.map { _ in AccountSnapshotStore(root: root, namespace: namespace) }
    }

    /// Returns the entries for a changed account, or nil when the account stayed the same.
    public func updateAccount() -> [Entry]? {
        guard let store, case .changed(let entries) = store.switchAccount(to: accountID?()) else { return nil }
        return entries ?? []
    }

    public func write(_ entries: [Entry]) {
        store?.write(entries)
    }
}
