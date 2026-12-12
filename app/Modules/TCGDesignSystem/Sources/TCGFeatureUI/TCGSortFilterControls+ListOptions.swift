import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGDomain

extension TCGSortFilterControls {
    public struct SortField {
        let key: String
        let ascending: Text
        let descending: Text

        public init(key: String, ascending: Text, descending: Text) {
            self.key = key
            self.ascending = ascending
            self.descending = descending
        }

        fileprivate func label(_ direction: ListSortSelection.Direction) -> Text {
            direction == .ascending ? ascending : descending
        }
    }

    public struct ListOption {
        public let control: Control
        public let summary: Text?

        @MainActor
        public static func sort(
            _ fields: [SortField],
            title: Text,
            defaultLabel: Text,
            selection: Binding<ListOptions>
        ) -> Self {
            let labels = fields.flatMap { field in
                ListSortSelection.Direction.allCases.map { direction in
                    (ListSortSelection(field: field.key, direction: direction), field.label(direction))
                }
            }
            let labelsBySort = Dictionary(labels, uniquingKeysWith: { first, _ in first })
            let binding = Binding(get: { selection.wrappedValue.sort }, set: { selection.wrappedValue.sort = $0 })
            return Self(
                control: .single(
                    id: "sort",
                    title: title,
                    choices: [nil] + labels.map { Optional($0.0) },
                    selection: binding,
                    isFiltering: false,
                    label: { $0.flatMap { labelsBySort[$0] } ?? defaultLabel }
                ),
                summary: binding.wrappedValue.flatMap { labelsBySort[$0] }
            )
        }

        @MainActor
        public static func flag(
            _ key: ListOptionKey<Bool>,
            title: Text,
            enabled: Text,
            disabled: Text,
            selection: Binding<ListOptions>
        ) -> Self {
            let binding = Binding(get: { selection.wrappedValue[key] }, set: { selection.wrappedValue[key] = $0 })
            return Self(
                control: .single(
                    id: key.name,
                    title: title,
                    choices: [false, true],
                    selection: binding,
                    isFiltering: binding.wrappedValue,
                    label: { $0 ? enabled : disabled }
                ),
                summary: binding.wrappedValue ? enabled : nil
            )
        }

        @MainActor
        public static func choices(
            _ key: ListOptionKey<Set<String>>,
            title: Text,
            available: [String],
            clearLabel: Text?,
            selection: Binding<ListOptions>
        ) -> Self {
            let binding = Binding(get: { selection.wrappedValue[key] }, set: { selection.wrappedValue[key] = $0 })
            return choices(id: key.name, title: title, available: available, clearLabel: clearLabel, selection: binding)
        }

        @MainActor
        public static func languages(
            for game: ClientCardGame?,
            selection: Binding<Set<String>>
        ) -> Self? {
            let choices = ClientCardLanguage.supported(for: game)
            guard choices.count > 1 else { return nil }

            let binding = Binding(
                get: { Set(selection.wrappedValue.map(ClientCardLanguage.init(rawValue:))) },
                set: { selection.wrappedValue = Set($0.map(\.rawValue)) }
            )
            let active = ClientCardLanguage.normalized(binding.wrappedValue, for: game)
            let labels = active.map(TCGSortFilterControls.languageLabel)
            let summary = labels.reduce(nil as Text?) { result, label in
                result.map { Text("\($0) · \(label)", bundle: .module) } ?? label
            }
            return Self(
                control: .languagePicker(
                    title: Text("Languages", bundle: .module),
                    choices: choices,
                    selection: binding,
                    clearLabel: Text("All languages", bundle: .module),
                    isFiltering: !active.isEmpty
                ),
                summary: summary
            )
        }

        @MainActor
        public static func illustrators(
            game: ClientCardGame?,
            available: Set<String>,
            selection: Binding<Set<String>>
        ) -> Self {
            choices(
                id: "illustrator",
                title: Text("Illustrators", bundle: .module),
                available: game == .onePiece
                    ? [] : CardFilterSelection(labels: selection.wrappedValue).choices(in: available),
                clearLabel: nil,
                selection: selection
            )
        }

        @MainActor
        private static func choices(
            id: String,
            title: Text,
            available: [String],
            clearLabel: Text?,
            selection: Binding<Set<String>>
        ) -> Self {
            return Self(
                control: .multiple(
                    id: id,
                    title: title,
                    choices: available,
                    selection: selection,
                    clearLabel: clearLabel,
                    isFiltering: !selection.wrappedValue.isEmpty,
                    label: { Text(verbatim: $0) }
                ),
                summary: TCGSortFilterControls.selectedNamesSummary(for: selection.wrappedValue)
            )
        }
    }

    public init(summary: [Text], controls: [Control], options: [ListOption]) {
        self.init(summary: summary + options.compactMap(\.summary), controls: controls + options.map(\.control))
    }
}
