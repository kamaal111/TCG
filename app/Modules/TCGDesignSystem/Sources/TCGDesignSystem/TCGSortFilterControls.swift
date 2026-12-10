import SwiftUI

/// Presents sort and filter controls in a shared menu while the screen owns their selections.
public struct TCGSortFilterControls: View {
    public struct Control: Identifiable {
        public let id: String
        fileprivate let title: Text
        fileprivate let isVisible: Bool
        fileprivate let isFiltering: Bool
        fileprivate let options: @MainActor () -> [Option]
        fileprivate let clear: ClearSelection?
        fileprivate let action: (@MainActor () -> Void)?

        @MainActor
        public static func action(
            id: String,
            title: Text,
            isFiltering: Bool,
            perform: @escaping @MainActor () -> Void
        ) -> Self {
            Self(
                id: id,
                title: title,
                isVisible: true,
                isFiltering: isFiltering,
                options: { [] },
                clear: nil,
                action: perform
            )
        }

        @MainActor
        public static func single<Value: Hashable>(
            id: String,
            title: Text,
            choices: [Value],
            selection: Binding<Value>,
            isFiltering: Bool,
            label: @escaping (Value) -> Text
        ) -> Self {
            group(
                id: id,
                title: title,
                choices: choices,
                isFiltering: isFiltering,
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
            isFiltering: Bool,
            label: @escaping (Value) -> Text
        ) -> Self {
            group(
                id: id,
                title: title,
                choices: choices,
                isFiltering: isFiltering,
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
            isFiltering: Bool,
            isSelected: @escaping (Value) -> Bool,
            select: @escaping (Value) -> Void,
            clear: ClearSelection?,
            label: @escaping (Value) -> Text
        ) -> Self {
            Self(
                id: id,
                title: title,
                isVisible: !choices.isEmpty || clear?.isActive == true,
                isFiltering: isFiltering,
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
            menu
                .frame(minWidth: 44, minHeight: 44)
                .overlay(alignment: .topTrailing) {
                    if hasActiveFilters {
                        Circle()
                            .fill(.red)
                            .frame(width: 7, height: 7)
                            .padding(6)
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                    }
                }
        }
    }

    private var menu: some View {
        Menu {
            ForEach(controls) { control in
                if let action = control.action {
                    Button(action: action) { control.title }
                } else {
                    submenu(for: control)
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.title3)
                #if os(iOS)
                    .frame(minWidth: 44, minHeight: 44)
                #endif
        }
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .accessibilityLabel(title)
        .accessibilityValue(summary ?? Text(verbatim: ""))
        .accessibilityAddTraits(hasActiveFilters ? .isSelected : [])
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

    private var hasActiveFilters: Bool { controls.contains(where: \.isFiltering) }
}
