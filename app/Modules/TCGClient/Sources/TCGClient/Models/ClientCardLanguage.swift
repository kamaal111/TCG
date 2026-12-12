import TCGDomain

public struct ClientCardLanguage: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let selectionKey = ListOptionKey<Set<String>>.choices("languages")

    public static func effectiveCodes(_ codes: Set<String>, for game: ClientCardGame?) -> Set<String> {
        let selection = codes.map(Self.init(rawValue:))
        return Set(normalized(Set(selection), for: game).map(\.rawValue))
    }

    public static func queryParameter(_ codes: Set<String>) -> String? {
        codes.isEmpty ? nil : codes.sorted().joined(separator: ",")
    }

    public static let english = Self(rawValue: "en")
    public static let japanese = Self(rawValue: "ja")

    public static func supported(for game: ClientCardGame?) -> [Self] {
        let codes =
            if let game {
                ConfiguredCardLanguages.byGame[game.rawValue] ?? []
            } else {
                Set(ConfiguredCardLanguages.byGame.values.flatMap { $0 }).sorted()
            }
        return codes.map(Self.init(rawValue:))
    }

    public static func normalized(_ selection: Set<Self>, for game: ClientCardGame?) -> [Self] {
        guard selection != Set(supported(for: game)) else { return [] }
        return selection.sorted { $0.rawValue < $1.rawValue }
    }
}
