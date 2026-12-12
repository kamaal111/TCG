import Foundation

/// A superseded operation may neither publish its result nor clear the newer operation.
public struct ListRequest: Sendable {
    private var active: UUID?

    public init() {}

    public var isLoading: Bool { active != nil }

    public mutating func begin() -> UUID {
        let id = UUID()
        active = id
        return id
    }

    public func isCurrent(_ id: UUID) -> Bool { active == id }

    @discardableResult
    public mutating func finish(_ id: UUID) -> Bool {
        guard isCurrent(id) else { return false }
        cancel()
        return !Task.isCancelled
    }

    public mutating func cancel() { active = nil }
}
