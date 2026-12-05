import KamaalUI
import SwiftUI

public struct TCGCollectionSearchHelp<Content: View>: View {
    private let content: @MainActor () -> Content

    public nonisolated init(text: Text) where Content == Text {
        self.content = { text }
    }

    public init(@ViewBuilder content: @escaping @MainActor () -> Content) {
        self.content = content
    }

    public var body: some View {
        #if os(macOS)
            panel.frame(width: 380, height: 520)
        #else
            panel.tcgSheet(
                Text("How to search", bundle: .module),
                closeLabel: Text("Done", bundle: .module),
                closeDisabled: false,
                onClose: nil
            )
        #endif
    }

    private var panel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                #if os(macOS)
                    Text("How to search", bundle: .module)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                #endif
                content()
            }
            .ktakeWidthEagerly(alignment: .leading)
            .padding(24)
        }
    }
}
