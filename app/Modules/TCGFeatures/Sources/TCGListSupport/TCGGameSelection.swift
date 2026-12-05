import Foundation
import Observation
import TCGClient

@MainActor
@Observable
public final class TCGGameSelection {
    private static let preferenceKey = "TCGSearch.game"
    private static let setsPreferenceKey = "TCGSearch.lastSingleGame"
    @ObservationIgnored private let preferences: UserDefaults?
    private var lastSingleGame: ClientCardGame

    /// The last single game used by Sets. Assigning it also narrows Search.
    public var game: ClientCardGame {
        get { lastSingleGame }
        set { searchGame = newValue }
    }

    /// A nil selection searches both games and keeps the last single game for Sets.
    public var searchGame: ClientCardGame? {
        didSet {
            preferences?.set(searchGame?.rawValue, forKey: Self.preferenceKey)
            if let searchGame {
                lastSingleGame = searchGame
            }
            preferences?.set(lastSingleGame.rawValue, forKey: Self.setsPreferenceKey)
        }
    }

    public init(preferences: UserDefaults?) {
        self.preferences = preferences
        let savedGame = preferences?.string(forKey: Self.preferenceKey).flatMap(ClientCardGame.init(rawValue:))
        searchGame = savedGame
        lastSingleGame =
            savedGame
            ?? preferences?.string(forKey: Self.setsPreferenceKey).flatMap(ClientCardGame.init(rawValue:))
            ?? .pokemon
    }
}
