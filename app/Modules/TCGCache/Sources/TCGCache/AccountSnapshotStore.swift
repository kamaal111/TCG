import CryptoKit
import Foundation

@MainActor
public final class AccountSnapshotStore<Snapshot: Codable> {
    public enum Change {
        case unchanged
        case changed(Snapshot?)
    }

    private let root: URL
    private let namespace: String
    private let files = FileCacheContainer.protectedFiles(excludesFromBackup: true)
    private var account: String?
    private var file: URL?

    public init(root: URL, namespace: String) {
        self.root = root
        self.namespace = namespace
    }

    public var hasActiveAccount: Bool { account != nil }

    public func switchAccount(to account: String?) -> Change {
        guard account != self.account else { return .unchanged }
        self.account = account
        file = nil
        guard let account, (try? files.prepareDirectory(root)) != nil else { return .changed(nil) }

        let file = snapshotFile(for: account)
        self.file = file
        return .changed(try? files.readValue(file))
    }

    public func containsSnapshot(for account: String) -> Bool {
        files.contains(snapshotFile(for: account))
    }

    public func read(account: String) async -> Snapshot? where Snapshot: Sendable {
        let file = snapshotFile(for: account)
        return await Task.detached(priority: .userInitiated) { [files] in try? files.readValue(file) }.value
    }

    public func write(_ snapshot: Snapshot) {
        guard let file else { return }
        try? files.writeValue(snapshot, for: file)
    }

    private func snapshotFile(for account: String) -> URL {
        let identity = "\(namespace)|\(account)"
        let key = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appending(path: "\(key).json")
    }
}
