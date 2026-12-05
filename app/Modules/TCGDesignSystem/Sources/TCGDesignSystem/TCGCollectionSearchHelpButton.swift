import KamaalUI
import SwiftUI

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
