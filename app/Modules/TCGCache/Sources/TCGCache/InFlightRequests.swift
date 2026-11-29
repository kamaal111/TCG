import Foundation

@MainActor
public final class InFlightRequests<Key: Hashable, Value: Sendable> {
    public struct Request {
        public let id: UUID
        public let task: Task<Value, Never>
    }

    private var pending: [Key: Request] = [:]

    public init() {}

    public func request(for key: Key) -> Request? { pending[key] }

    public func isCurrent(_ id: UUID, for key: Key) -> Bool { pending[key]?.id == id }

    public func read(_ key: Key, perform: @escaping @MainActor () async -> Value) async -> Value {
        if let request = pending[key] { return await request.task.value }
        return await start(key) { _ in await perform() }.task.value
    }

    public func start(_ key: Key, perform: @escaping @MainActor (UUID) async -> Value) -> Request {
        pending[key]?.task.cancel()
        let id = UUID()
        let request = Request(
            id: id,
            task: Task {
                let value = await perform(id)
                if isCurrent(id, for: key) { pending.removeValue(forKey: key) }
                return value
            }
        )
        pending[key] = request
        return request
    }

    public func cancel(where matches: (Key) -> Bool) {
        for key in pending.keys.filter(matches) {
            pending.removeValue(forKey: key)?.task.cancel()
        }
    }

    public func clear() { cancel { _ in true } }
}
