import SwiftUI
import TCGDesignSystem

public struct TCGCollectionLoadingView: View {
    public init() {}

    public var body: some View {
        TCGLoadingView(title: Self.title)
    }

    nonisolated static var title: Text { Text("Loading collection…", bundle: .module) }
}
