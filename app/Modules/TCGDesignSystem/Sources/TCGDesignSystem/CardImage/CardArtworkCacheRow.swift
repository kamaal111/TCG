import SwiftUI

struct CardArtworkCacheRow: View {
    let byteCount: Int64?
    let openGallery: () -> Void

    var body: some View {
        Button(action: openGallery) {
            LabeledContent {
                if let byteCount {
                    Text(byteCount, format: .byteCount(style: .file))
                } else {
                    Text("Unavailable", bundle: .module)
                }
            } label: {
                Text("Cached card images", bundle: .module)
            }
        }
    }
}
