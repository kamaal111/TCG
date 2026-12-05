import SwiftUI

public struct TCGCollectionEmptyContent<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        #if os(macOS)
            content.frame(maxWidth: .infinity, minHeight: 480)
        #else
            content.listRowSeparator(.hidden)
        #endif
    }
}
