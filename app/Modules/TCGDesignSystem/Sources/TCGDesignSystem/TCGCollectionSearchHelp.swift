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

struct TCGCollectionSearchHelpButton<Content: View>: View {
    let help: TCGCollectionSearchHelp<Content>

    @State private var isShowingSearchHelp = false

    var body: some View {
        Button {
            isShowingSearchHelp = true
        } label: {
            Image(systemName: "info.circle")
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text("How to search", bundle: .module))
        #if os(macOS)
            .help(Text("How to search", bundle: .module))
            .popover(isPresented: $isShowingSearchHelp) {
                help
                .frame(width: 380)
            }
        #else
            .sheet(isPresented: $isShowingSearchHelp) {
                help
            }
        #endif
    }
}
