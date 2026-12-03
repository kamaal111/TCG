import SwiftUI

extension EnvironmentValues {
    @Entry var tcgCompactCollectionFilters = false
}

/// Presents sort and filter controls in a shared menu while the screen owns their selections.
public struct TCGSortFilterControls: View {
    public struct Control: Identifiable {
        public let id: String
        fileprivate let title: Text
        fileprivate let isVisible: Bool
        fileprivate let options: @MainActor () -> [Option]
        fileprivate let clear: ClearSelection?
        fileprivate let action: (@MainActor () -> Void)?

        @MainActor
        public static func action(
            id: String,
            title: Text,
            perform: @escaping @MainActor () -> Void
        ) -> Self {
            Self(id: id, title: title, isVisible: true, options: { [] }, clear: nil, action: perform)
        }

        @MainActor
        public static func single<Value: Hashable>(
            id: String,
            title: Text,
            choices: [Value],
            selection: Binding<Value>,
            label: @escaping (Value) -> Text
        ) -> Self {
            group(
                id: id,
                title: title,
                choices: choices,
                isSelected: { selection.wrappedValue == $0 },
                select: { selection.wrappedValue = $0 },
                clear: nil,
                label: label
            )
        }

        @MainActor
        public static func multiple<Value: Hashable>(
            id: String,
            title: Text,
            choices: [Value],
            selection: Binding<Set<Value>>,
            clearLabel: Text?,
            label: @escaping (Value) -> Text
        ) -> Self {
            group(
                id: id,
                title: title,
                choices: choices,
                isSelected: { selection.wrappedValue.contains($0) },
                select: { choice in
                    if selection.wrappedValue.contains(choice) {
                        selection.wrappedValue.remove(choice)
                    } else {
                        selection.wrappedValue.insert(choice)
                    }
                },
                clear: clearLabel.map {
                    ClearSelection(
                        label: $0,
                        isActive: !selection.wrappedValue.isEmpty,
                        action: { selection.wrappedValue = [] }
                    )
                },
                label: label
            )
        }

        @MainActor
        private static func group<Value: Hashable>(
            id: String,
            title: Text,
            choices: [Value],
            isSelected: @escaping (Value) -> Bool,
            select: @escaping (Value) -> Void,
            clear: ClearSelection?,
            label: @escaping (Value) -> Text
        ) -> Self {
            Self(
                id: id,
                title: title,
                isVisible: !choices.isEmpty || clear?.isActive == true,
                options: {
                    choices.map { choice in
                        Option(
                            id: AnyHashable(choice),
                            label: label(choice),
                            isSelected: isSelected(choice),
                            select: { select(choice) }
                        )
                    }
                },
                clear: clear,
                action: nil
            )
        }

        fileprivate struct Option: Identifiable {
            let id: AnyHashable
            let label: Text
            let isSelected: Bool
            let select: @MainActor () -> Void
        }

        fileprivate struct ClearSelection {
            let label: Text
            let isActive: Bool
            let action: @MainActor () -> Void
        }
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.tcgCompactCollectionFilters) private var compact
    private let summary: Text?
    private let controls: [Control]

    public init(summary: [Text], controls: [Control]) {
        self.summary = summary.first.map { first in
            summary.dropFirst()
                .reduce(first) { current, next in
                    Text("\(current) · \(next)", bundle: .module)
                }
        }
        self.controls = controls.filter(\.isVisible)
    }

    public var body: some View {
        if !controls.isEmpty {
            Menu {
                ForEach(controls) { control in
                    if let action = control.action {
                        Button(action: action) { control.title }
                    } else {
                        submenu(for: control)
                    }
                }
            } label: {
                menuLabel
            }
            .accessibilityLabel(title)
            .accessibilityValue(summary ?? Text(verbatim: ""))
        }
    }

    private func submenu(for control: Control) -> some View {
        Menu {
            if let clear = control.clear {
                Button {
                    clear.action()
                } label: {
                    clear.label
                }
            }
            ForEach(control.options()) { option in
                Button {
                    option.select()
                } label: {
                    if option.isSelected {
                        Label {
                            option.label
                        } icon: {
                            Image(systemName: "checkmark")
                        }
                    } else {
                        option.label
                    }
                }
                .accessibilityAddTraits(option.isSelected ? .isSelected : [])
            }
        } label: {
            control.title
        }
    }

    private var title: Text { Text("Sort & Filter", bundle: .module) }

    private var menuLabel: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize, let summary {
                VStack(alignment: .leading, spacing: 6) {
                    titleLabel
                    summary
                }
            } else {
                HStack(spacing: 6) {
                    filterIcon
                    title.layoutPriority(1)
                    if let summary {
                        Text(verbatim: "·")
                        summary
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
        }
        .font(.subheadline)
        .frame(minHeight: compact ? nil : 44)
    }

    private var titleLabel: some View {
        HStack(spacing: 6) {
            filterIcon
            title
        }
    }

    private var filterIcon: some View {
        Image(systemName: "line.3.horizontal.decrease")
    }
}
