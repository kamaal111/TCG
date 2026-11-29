import Foundation

@MainActor
package final class AccountSnapshotCache<Entry: Codable> {
    private let accountID: (() -> String?)?
    private let store: AccountSnapshotStore<[Entry]>?
    private var account: String?

    package var canLoad: Bool { accountID == nil || account != nil }
    package var isPersistent: Bool { store != nil }

    package init(accountID: (() -> String?)?, root: URL, namespace: String) {
        self.accountID = accountID
        store = accountID.map { _ in AccountSnapshotStore(root: root, namespace: namespace) }
    }

    /// Returns the entries for a changed account, or nil when the account stayed the same.
    package func updateAccount() -> [Entry]? {
        let current = accountID?()
        guard current != account else { return nil }
        account = current
        return store?.open(account: current) ?? []
    }

    package func write(_ entries: [Entry]) {
        store?.write(entries)
    }
}
