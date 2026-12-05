import SwiftUI

public struct TCGCollectionRowContent<Artwork: View, Details: View>: View {
    private let layout: (alignment: VerticalAlignment, spacing: CGFloat?)
    private let artwork: Artwork
    private let details: Details

    public init(@ViewBuilder artwork: () -> Artwork, @ViewBuilder details: () -> Details) {
        self.init(layout: (alignment: .top, spacing: nil), artwork: artwork, details: details)
    }

    public init(
        layout: (alignment: VerticalAlignment, spacing: CGFloat?),
        @ViewBuilder artwork: () -> Artwork,
        @ViewBuilder details: () -> Details
    ) {
        self.layout = layout
        self.artwork = artwork()
        self.details = details()
    }

    public var body: some View {
        HStack(alignment: layout.alignment, spacing: layout.spacing) {
            artwork
            details
        }
        .padding(.vertical, 4)
    }
}
