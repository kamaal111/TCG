import ImageIO
import SwiftUI
import TCGCards
import TCGDesignSystem
import TCGImageLoading

struct OfflineCollectionOpenButton: View {
    let download: OfflineCollection

    var body: some View {
        VStack {
            Button {
                Task {
                    await download.open(reason: String(localized: "Unlock your downloaded collection", bundle: .module))
                }
            } label: {
                Text("Open offline collection", bundle: .module)
            }
            .disabled(download.isUnlocking)
            if download.unlockFailed {
                Text("Couldn’t unlock the offline collection.", bundle: .module).foregroundStyle(.red)
            }
        }
    }
}
