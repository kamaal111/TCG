public struct ListOptionKey<Value: Sendable>: Sendable {
    public let name: String
    fileprivate let decode: @Sendable ([String]) -> Value
    fileprivate let encode: @Sendable (Value) -> [String]

    private init(
        name: String,
        decode: @escaping @Sendable ([String]) -> Value,
        encode: @escaping @Sendable (Value) -> [String]
    ) {
        self.name = name
        self.decode = decode
        self.encode = encode
    }

    public static func flag(_ name: String) -> Self where Value == Bool {
        .init(name: name, decode: { $0 == ["true"] }, encode: { $0 ? ["true"] : [] })
    }

    public static func choices(_ name: String) -> Self where Value == Set<String> {
        .init(name: name, decode: { Set($0) }, encode: { $0.sorted() })
    }
}

public struct ListSortSelection: Hashable, Sendable {
    public enum Direction: String, CaseIterable, Sendable {
        case ascending = "asc"
        case descending = "desc"
    }

    private let field: String
    private let direction: Direction

    public init(field: String, direction: Direction) {
        self.field = field
        self.direction = direction
    }

    fileprivate init?(wireValue: String) {
        guard let separator = wireValue.lastIndex(of: "_"), separator != wireValue.startIndex,
            let direction = Direction(rawValue: String(wireValue[wireValue.index(after: separator)...]))
        else { return nil }
        self.init(field: String(wireValue[..<separator]), direction: direction)
    }

    public var wireValue: String { "\(field)_\(direction.rawValue)" }
}

/// The same selection value can identify a list request, its pages, and its cache entry.
public struct ListOptions: Codable, Hashable, Sendable {
    private var values: [String: [String]] = [:]

    public init() {}

    public var isEmpty: Bool { values.isEmpty }

    public var sort: ListSortSelection? {
        get { values["sort"]?.first.flatMap(ListSortSelection.init(wireValue:)) }
        set { values["sort"] = newValue.map { [$0.wireValue] } }
    }

    public subscript<Value: Sendable>(key: ListOptionKey<Value>) -> Value {
        get { key.decode(values[key.name] ?? []) }
        set {
            let selected = key.encode(newValue)
            values[key.name] = selected.isEmpty ? nil : selected
        }
    }
}
