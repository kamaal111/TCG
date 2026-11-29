import Foundation

/// Stores bytes under a backend-specific key. Missing reads return nil and missing removals succeed.
public protocol CacheContainer<Key> {
    associatedtype Key

    func read(_ key: Key) throws -> Data?

    func write(_ data: Data, for key: Key) throws

    func remove(_ key: Key) throws
}

extension CacheContainer {
    public func readValue<Value: Decodable>(_ key: Key) throws -> Value? {
        guard let data = try read(key) else { return nil }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    public func writeValue(_ value: some Encodable, for key: Key) throws {
        try write(JSONEncoder().encode(value), for: key)
    }
}

public struct DefaultsCacheContainer: CacheContainer {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public func read(_ key: String) -> Data? { defaults.data(forKey: key) }

    public func write(_ data: Data, for key: String) { defaults.set(data, forKey: key) }

    public func remove(_ key: String) { defaults.removeObject(forKey: key) }
}
