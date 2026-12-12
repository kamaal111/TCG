import Foundation
import Observation
import TCGClient
import TCGDomain

@MainActor
@Observable
public final class CardListFilterState {
    public enum PreferenceScope: String {
        case allCards = "TCGCards.filters"
        case wishlist = "TCGWishlist.filters"
    }

    public var game: CardGame? {
        didSet {
            guard game != oldValue else { return }
            setNames = []
            illustrators = []
            rarity = .init(labels: [])
            options[ClientCardLanguage.selectionKey] = []
            preferences?.set(game?.clientGame.rawValue, forKey: keys.game)
        }
    }
    public var query = ""
    public static let setNamesKey = ListOptionKey<Set<String>>.choices("set_name")
    public static let illustratorsKey = ListOptionKey<Set<String>>.choices("illustrator")
    public static let rarityKey = ListOptionKey<Set<String>>.choices("rarity")
    public var options: ListOptions {
        didSet {
            if oldValue[Self.setNamesKey] != setNames {
                preferences?.set(setNames.sorted(), forKey: keys.setNames)
            }
            if oldValue[Self.illustratorsKey] != illustrators {
                preferences?.set(illustrators.sorted(), forKey: keys.illustrators)
            }
        }
    }

    public var setNames: Set<String> {
        get { options[Self.setNamesKey] }
        set { options[Self.setNamesKey] = newValue }
    }

    public var illustrators: Set<String> {
        get { options[Self.illustratorsKey] }
        set { options[Self.illustratorsKey] = newValue }
    }

    public var rarity: CardFilterSelection {
        get { .init(labels: options[Self.rarityKey]) }
        set { options[Self.rarityKey] = newValue.labels }
    }

    private let preferences: UserDefaults?
    private let keys: PreferenceKeys

    public init(preferences: UserDefaults?, preferenceScope: PreferenceScope) {
        let keys = PreferenceKeys(scope: preferenceScope)
        self.preferences = preferences
        self.keys = keys

        let storedGame = preferences?.object(forKey: keys.game)
        let savedGame = (storedGame as? String).flatMap(ClientCardGame.init(rawValue:))
        let canRestore = storedGame == nil || savedGame != nil
        game = savedGame.map(CardGame.init(client:))
        var restored = ListOptions()
        restored[Self.setNamesKey] = canRestore ? Set(preferences?.stringArray(forKey: keys.setNames) ?? []) : []
        restored[Self.illustratorsKey] =
            canRestore && savedGame != .onePiece
            ? Set(preferences?.stringArray(forKey: keys.illustrators) ?? [])
            : []
        options = restored
    }

    public var filters: CardListFilters {
        CardListFilters(
            game: game?.clientGame,
            setNames: setNames,
            illustrators: illustrators,
            query: query,
            rarity: rarity,
            sort: options.sort.flatMap { CardListSort(rawValue: $0.wireValue) },
            tagID: nil,
            languages: options[ClientCardLanguage.selectionKey]
        )
    }

    public func setChoices(_ available: Set<String>) -> [String] {
        available.union(setNames).sorted()
    }

    private struct PreferenceKeys {
        let scope: PreferenceScope

        var game: String { "\(scope.rawValue).game" }

        var setNames: String { "\(scope.rawValue).setNames" }

        var illustrators: String { "\(scope.rawValue).illustrators" }
    }
}
