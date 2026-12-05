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
    var createDisplay: ((String, DisplayLayoutDraft) async -> Result<Void, CollectionsError>)? = nil
    let create: (String) async -> Result<Void, CollectionsError>

    var body: some View {
        Form {
            TCGLabeledTextField(title: Text("Name", bundle: .module), text: $name)
                .disabled(isCreating)
            if createDisplay != nil {
                Picker(selection: $kind) {
                    Text("Regular", bundle: .module).tag(CollectionKind.regular)
                    Text("Display", bundle: .module).tag(CollectionKind.display)
                } label: {
                    Text("Collection type", bundle: .module)
                }
                if kind == .display {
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
            .disabled(isCreating || name.trimmingByWhitespacesAndNewLines.isEmpty)
            .help(Text("Create collection", bundle: .module))
            .keyboardShortcut(.defaultAction)
        }
        .interactiveDismissDisabled(isCreating)
        .frame(minWidth: Metrics.minimumWidth, minHeight: Metrics.minimumHeight)
    }

    private func createCollection() async {
        guard !isCreating else { return }
        isCreating = true
        error = nil
        let result = await create(name.trimmingByWhitespacesAndNewLines)
        isCreating = false
        switch result {
        case .success: dismiss()
        case .failure(let failure): error = failure
        }
    }
}
