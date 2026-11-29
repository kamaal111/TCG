import Foundation
import Synchronization

public final class BoundedMemoryCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    public struct Entry: Sendable {
        public let value: Value
        public let expiresAt: Date?
    }

    private let entries = Mutex<[Key: Entry]>([:])
    private let capacity: Int

    public init(capacity: Int) {
        self.capacity = capacity
    }

    public func read(_ key: Key, at now: Date) -> Entry? {
        entries.withLock { entries in
            guard let entry = entries[key] else { return nil }
            if let expiration = entry.expiresAt, !CacheFreshness.isUnexpired(expiration, at: now) {
                entries.removeValue(forKey: key)
                return nil
            }
            return entry
        }
    }

    public func write(_ value: Value, for key: Key, expiresAt: Date?) {
        guard capacity > 0 else { return }
        entries.withLock { entries in
            if entries[key] == nil, entries.count >= capacity, let firstKey = entries.keys.first {
                entries.removeValue(forKey: firstKey)
            }
            entries[key] = Entry(value: value, expiresAt: expiresAt)
        }
    }

    public func remove(_ key: Key) {
        entries.withLock { entries in
            _ = entries.removeValue(forKey: key)
        }
    }

    public func removeAll() {
        entries.withLock { $0.removeAll() }
    }
}
