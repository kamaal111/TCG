import Foundation
import ImageIO
import TCGCache
import TCGClient

package struct OfflineCollectionSnapshot: Codable, Sendable {
    package let owner: String
    package let accountID: String
    package var etag: String
    package var entries: [OfflineCollectionEntry]
    package var cards: [CardWithPrice]
    package var collections: [CardBinderCollection]
    package var unavailableImages: Set<String>
    package var checkedAt: Date?

    package init(
        owner: String,
        accountID: String,
        etag: String,
        entries: [OfflineCollectionEntry],
        cards: [CardWithPrice],
        collections: [CardBinderCollection],
        unavailableImages: Set<String>,
        checkedAt: Date?
    ) {
        self.owner = owner
        self.accountID = accountID
        self.etag = etag
        self.entries = entries
        self.cards = cards
        self.collections = collections
        self.unavailableImages = unavailableImages
        self.checkedAt = checkedAt
    }

    package var grantIdentity: String { "\(owner)|\(accountID)" }

    package var wishlistImageURLs: [URL] {
        collections.flatMap { $0.wishlistPreviews?.compactMap(\.imageURL) ?? [] }
    }

    package var imageURLs: [URL] { cards.compactMap(\.imageURL) + wishlistImageURLs }

    package var imageKeys: Set<String> { Set(imageURLs.compactMap(OfflineCollectionStore.imageKey)) }
}

package struct OfflineCollectionStore {
    package enum Failure: Error {
        case unavailable
    }

    package let root: URL

    package init(root: URL) { self.root = root }

    private var snapshots: SQLiteSnapshotContainer {
        SQLiteSnapshotContainer(database: root.appending(path: "collection.sqlite"))
    }

    private let files = FileCacheContainer.protectedFiles(excludesFromBackup: false)
    private var images: URL { root.appending(path: "images", directoryHint: .isDirectory) }

    package enum Slot: Int32 {
        case downloaded = 1
        case pending = 2
    }

    package func read(_ slot: Slot) throws -> OfflineCollectionSnapshot? {
        do {
            return try snapshots.readValue(slot.rawValue)
        } catch is DecodingError {
            return nil
        }
    }

    package func save(_ snapshot: OfflineCollectionSnapshot, in slot: Slot) throws {
        try snapshots.writeValue(snapshot, for: slot.rawValue)
    }

    package func clearPending() throws {
        try snapshots.remove(Slot.pending.rawValue)
    }

    package func remove() throws {
        try files.remove(root)
    }

    package func removeUnusedImages(keeping keys: Set<String>) throws {
        guard FileManager.default.fileExists(atPath: images.path) else { return }
        for url in try FileManager.default.contentsOfDirectory(at: images, includingPropertiesForKeys: nil) {
            if !keys.contains(url.lastPathComponent) { try files.remove(url) }
        }
    }

    package func imageFile(for key: String) -> URL { images.appending(path: key, directoryHint: .notDirectory) }

    package func hasImage(_ key: String) -> Bool {
        files.contains(imageFile(for: key))
    }

    package func missingImageCount(for snapshot: OfflineCollectionSnapshot) -> Int {
        let missingOwned = snapshot.cards.count { card in
            guard let url = card.imageURL, let key = Self.imageKey(url) else { return true }
            return !hasImage(key)
        }
        let wishlistOnly = Set(snapshot.wishlistImageURLs).subtracting(snapshot.cards.compactMap(\.imageURL))
        return missingOwned
            + wishlistOnly.count { url in
                guard let key = Self.imageKey(url) else { return true }
                return !hasImage(key)
            }
    }

    package func imagesToDownload(_ urls: [URL], excluding unavailable: Set<String>) -> [String: URL] {
        var missing: [String: URL] = [:]
        for url in urls {
            guard let key = Self.imageKey(url), !unavailable.contains(key), !hasImage(key) else { continue }
            missing[key] = url
        }
        return missing
    }

    package func removeImage(_ key: String) throws {
        try files.remove(imageFile(for: key))
    }

    package func saveImage(_ data: Data, key: String) throws {
        try files.write(data, for: imageFile(for: key))
    }

    package nonisolated static func imageKey(_ url: URL) -> String? {
        let key = url.lastPathComponent
        guard key.utf8.count == 64, key.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            return nil
        }
        return key
    }

    package nonisolated static func fetchImage(_ url: URL, session: URLSession) async throws -> Data? {
        let (data, response) = try await session.data(from: url)
        guard let response = response as? HTTPURLResponse else { throw Failure.unavailable }
        if response.statusCode == 404 { return nil }
        guard response.statusCode == 200 else { throw Failure.unavailable }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceCreateImageAtIndex(source, 0, nil) != nil
        else { return nil }
        return data
    }
}
