import KamaalUI
import LocalAuthentication
import SwiftUI
import TCGCards
import TCGDesignSystem

struct StartupCollectionPreview: View {
    let preview: StartupCollection.Preview
    let download: OfflineCollection
    let isCheckingSession: Bool
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if isCheckingSession {
                    Text("Checking your session…", bundle: .module)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: dismiss) { Text("Done", bundle: .module) }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)

            TCGDownloadedCollectionScreen(saved: preview.saved)
                .cardImageLoader(DownloadedArtworkLoader(download: download))
        }
        .ktakeSizeEagerly()
        .background(.background)
    }
}
