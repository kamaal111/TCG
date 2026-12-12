import SwiftUI

/// The primary action of an editor sheet. Keeps its accessible name while saving.
public struct TCGSheetSubmitButton: View {
    private let title: Text
    private let isSubmitting: Bool
    private let canSubmit: Bool
    private let action: () -> Void

    public init(title: Text, isSubmitting: Bool, canSubmit: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isSubmitting = isSubmitting
        self.canSubmit = canSubmit
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            if isSubmitting {
                ProgressView().controlSize(.small)
            } else {
                title
            }
        }
        .keyboardShortcut(.defaultAction)
        .disabled(isSubmitting || !canSubmit)
        .accessibilityLabel(title)
        .help(title)
    }
}
