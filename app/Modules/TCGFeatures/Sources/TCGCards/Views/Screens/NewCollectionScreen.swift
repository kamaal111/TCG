import KamaalExtensions
import SwiftUI
import TCGClient
import TCGDesignSystem

struct NewCollectionScreen: View {
    private enum Metrics {
        static let minimumWidth: CGFloat = 300
        static let minimumHeight: CGFloat = 200
    }

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var isCreating = false
    @State private var error: CollectionsError?
    @State private var kind = CollectionKind.regular
    @State private var shape = DisplayLayoutDraft.Shape.square
    @State private var display = DisplayLayoutDraft(shape: .square)
    let allowsDisplays: Bool
    let create: (CreateCollectionPayload) async -> Result<Void, CollectionsError>

    private var canCreate: Bool {
        !isCreating && !name.trimmingByWhitespacesAndNewLines.isEmpty && (kind.layoutStyle != .display || display.fits)
    }

    var body: some View {
        Form {
            TCGLabeledTextField(title: Text("Name", bundle: .module), text: $name)
                .disabled(isCreating)
            if allowsDisplays {
                Picker(selection: $kind) {
                    ForEach(CollectionKind.allCases, id: \.self) { kind in
                        title(for: kind).tag(kind)
                    }
                } label: {
                    Text("Collection type", bundle: .module)
                }
                if kind.layoutStyle == .display {
                    Picker(selection: $shape) {
                        Text("2×2 square", bundle: .module).tag(DisplayLayoutDraft.Shape.square)
                        Text("Diamond", bundle: .module).tag(DisplayLayoutDraft.Shape.diamond)
                        Text("Custom", bundle: .module).tag(DisplayLayoutDraft.Shape.custom)
                    } label: {
                        Text("Layout", bundle: .module)
                    }
                    .onChange(of: shape) { display = DisplayLayoutDraft(shape: shape) }
                    if shape == .custom { DisplayLayoutControls(draft: $display) }
                }
            }
            if let error { TCGInlineError(error.localizedDescription) }
        }
        .formStyle(.grouped)
        .tcgSheet(
            Text("New collection", bundle: .module),
            closeLabel: Text("Cancel", bundle: .module),
            closeDisabled: isCreating,
            onClose: nil
        ) {
            Button {
                Task { await createCollection() }
            } label: {
                if isCreating {
                    ProgressView().controlSize(.small)
                } else {
                    Text("Create collection", bundle: .module)
                }
            }
            .disabled(!canCreate)
            .help(Text("Create collection", bundle: .module))
            .keyboardShortcut(.defaultAction)
        }
        .interactiveDismissDisabled(isCreating)
        .frame(minWidth: Metrics.minimumWidth, minHeight: Metrics.minimumHeight)
    }

    private func title(for kind: CollectionKind) -> Text {
        switch kind {
        case .regular: Text("Regular", bundle: .module)
        case .display: Text("Display", bundle: .module)
        }
    }

    private func createCollection() async {
        guard canCreate else { return }
        isCreating = true
        error = nil
        let layout: CreateCollectionPayload.Layout? =
            switch kind.layoutStyle {
            case .binder: nil
            case .display: .init(columns: display.columns, rows: display.rows, pages: [display.page])
            }
        let result = await create(.init(name: name, kind: kind, layout: layout))
        isCreating = false
        switch result {
        case .success: dismiss()
        case .failure(let failure): error = failure
        }
    }
}
