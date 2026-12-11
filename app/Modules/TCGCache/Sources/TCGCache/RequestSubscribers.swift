import Foundation

/// Lets callers stop waiting for shared work independently of the underlying request.
public struct RequestSubscribers<Value: Sendable, Context> {
    private struct Subscriber {
        let context: Context
        let continuation: AsyncStream<Value>.Continuation
    }

    private var subscribers: [UUID: Subscriber] = [:]

    public init() {}

    public var isEmpty: Bool { subscribers.isEmpty }

    public func allSatisfy(_ predicate: (Context) -> Bool) -> Bool {
        subscribers.values.allSatisfy { predicate($0.context) }
    }

    public mutating func subscribe(
        context: Context,
        onCancel: @escaping @Sendable (UUID) -> Void
    ) -> AsyncStream<Value>.Iterator {
        let id = UUID()
        let (values, continuation) = AsyncStream<Value>.makeStream(bufferingPolicy: .bufferingNewest(1))
        continuation.onTermination = { termination in
            if case .cancelled = termination { onCancel(id) }
        }
        subscribers[id] = Subscriber(context: context, continuation: continuation)
        return values.makeAsyncIterator()
    }

    public mutating func cancel(_ id: UUID) -> Bool {
        guard let subscriber = subscribers.removeValue(forKey: id) else { return false }

        subscriber.continuation.finish()
        return true
    }

    public func finish(with value: Value?) {
        for subscriber in subscribers.values {
            if let value { subscriber.continuation.yield(value) }
            subscriber.continuation.finish()
        }
    }
}
