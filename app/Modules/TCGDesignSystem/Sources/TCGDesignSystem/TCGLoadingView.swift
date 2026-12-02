import SwiftUI

public struct TCGLoadingView: View {
    private let title: Text

    public init(title: Text) {
        self.title = title
    }

    public var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
                .accessibilityHidden(true)
            title
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

public struct TCGListLoadingRow: View {
    private let title: Text

    public init(title: Text) {
        self.title = title
    }

    public var body: some View {
        TCGLoadingView(title: title)
            .frame(minHeight: 144)
            #if os(iOS)
                .listRowSeparator(.hidden)
            #endif
    }
}
