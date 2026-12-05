import SwiftUI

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
