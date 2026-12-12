import ImageIO
import SwiftUI
import TCGCards
import TCGDesignSystem
import TCGImageLoading
import TCGOfflineStorage

struct OfflineCollectionBrowser: View {
    let download: OfflineCollection
    let saved: SavedCollection
    let isPartial: Bool
    let canClose: Bool

    init(download: OfflineCollection, saved: SavedCollection, isPartial: Bool, canClose: Bool) {
        self.download = download
        self.saved = saved
        self.isPartial = isPartial
        self.canClose = canClose
    }

    init(download: OfflineCollection, snapshot: OfflineCollectionSnapshot, canClose: Bool) {
        let saved = SavedCollection(cards: snapshot.cards, layouts: snapshot.collections)
        self.init(download: download, saved: saved, isPartial: download.hasPendingDownload, canClose: canClose)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Offline collection", bundle: .module).font(.headline)
                Spacer()
                if canClose {
                    Button(action: download.close) { Text("Done", bundle: .module) }
                }
            }
            .padding()
            if isPartial {
                Text("Showing saved data. Some cards or collections may be missing.", bundle: .module)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
            Divider()
            TCGDownloadedCollectionScreen(saved: saved)
                .cardImageLoader(DownloadedArtworkLoader(download: download))
        }
    }
}

struct DownloadedArtworkLoader: CardImageLoader {
    let download: OfflineCollection

    nonisolated func cachedImage(for url: URL) -> Image? { nil }

    nonisolated func image(for url: URL) async -> Image? {
        if let file = await download.imageFile(for: url),
            let source = CGImageSourceCreateWithURL(file as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        {
            return Image(decorative: image, scale: 1)
        }
        guard let data = await ImageLoader.shared.cachedData(for: url),
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        return Image(decorative: image, scale: 1)
    }
}
