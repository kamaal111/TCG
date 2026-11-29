import Foundation
import TCGCache
import Testing

struct CacheContainerTests {
    @MainActor
    @Test func `Reads and updates an account snapshot at its existing hashed path`() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let filename = "677048a05e5c7c71b7138b0a4fef02b5713e25ca924b2f716934f26d72197cca.json"
        let file = directory.appending(path: filename)
        let files = FileCacheContainer(writeOptions: .atomic, excludesFromBackup: false)
        try files.write(Data("[23]".utf8), for: file)
        let snapshots = AccountSnapshotStore<[Int]>(root: directory, namespace: "tcg-test")

        #expect(await snapshots.read(account: "alice@example.test") == [23])
        #expect(!snapshots.hasActiveAccount)
        _ = snapshots.switchAccount(to: "alice@example.test")
        snapshots.write([42])
        #expect(try files.read(file) == Data("[42]".utf8))
    }

    @Test func `Reads existing JSON and handles missing and corrupt files`() throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "snapshot.json")
        let files = FileCacheContainer(writeOptions: .atomic, excludesFromBackup: false)

        #expect(try files.read(file) == nil)
        try files.remove(file)
        try files.write(Data("[23,42]".utf8), for: file)
        let existing: [Int]? = try files.readValue(file)
        #expect(existing == [23, 42])
        try files.write(Data("corrupt".utf8), for: file)
        #expect(throws: DecodingError.self) {
            let _: [Int]? = try files.readValue(file)
        }
        try files.remove(file)
        #expect(try files.read(file) == nil)
    }

    @Test func `Restores a defaults value then updates and removes it`() throws {
        let suite = "TCGCacheTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let cache = DefaultsCacheContainer(defaults: defaults)

        defaults.set(Data("42".utf8), forKey: "rates")
        let existing: Int? = try cache.readValue("rates")
        #expect(existing == 42)
        try cache.writeValue(23, for: "rates")
        #expect(defaults.data(forKey: "rates") == Data("23".utf8))
        cache.remove("rates")
        #expect(cache.read("rates") == nil)
    }

    @Test func `Memory cache expires entries at their deadline and evicts at capacity`() {
        let cache = BoundedMemoryCache<String, Int>(capacity: 1)
        let deadline = Date(timeIntervalSince1970: 100)
        cache.write(23, for: "temporary", expiresAt: deadline)
        #expect(cache.read("temporary", at: deadline.addingTimeInterval(-1))?.value == 23)
        #expect(cache.read("temporary", at: deadline) == nil)
        cache.write(23, for: "temporary", expiresAt: deadline)
        cache.write(42, for: "persistent", expiresAt: nil)
        #expect(cache.read("temporary", at: deadline.addingTimeInterval(-1)) == nil)
        #expect(cache.read("persistent", at: deadline)?.value == 42)
    }
}
