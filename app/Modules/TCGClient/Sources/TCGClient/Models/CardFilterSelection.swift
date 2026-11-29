import Foundation

public struct CardFilterSelection: Codable, Hashable, Sendable {
    public var labels: Set<String>

    public init(labels: Set<String>) {
        self.labels = labels
    }

    public var queryParameters: [String]? {
        labels.isEmpty ? nil : labels.sorted()
    }

    public func choices(in available: Set<String>) -> [String] {
        available.union(labels).sorted()
    }

    public func matches(_ value: String?) -> Bool {
        labels.isEmpty || value.map { labels.contains($0.trimmingCharacters(in: .whitespacesAndNewlines)) } == true
    }
}
