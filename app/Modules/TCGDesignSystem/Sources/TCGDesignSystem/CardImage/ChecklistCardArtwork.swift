import SwiftUI

public struct ChecklistCardArtwork: View {
    private enum Metrics {
        static let cornerRadius: CGFloat = 6
        static let aspectRatio: CGFloat = 0.72
        static let missingGrayscale = 1.0
        static let missingOpacity = 0.6
        static let ownershipBadgePadding: CGFloat = 6
    }

    private let imageURL: URL?
    private let owned: Bool

    public init(imageURL: URL?, owned: Bool) {
        self.imageURL = imageURL
        self.owned = owned
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: Metrics.cornerRadius)
            .fill(.quaternary)
            .aspectRatio(Metrics.aspectRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    CardArtworkView(thumbnailURL: imageURL)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Metrics.cornerRadius))
            .compositingGroup()
            .grayscale(owned ? 0 : Metrics.missingGrayscale)
            .opacity(owned ? 1 : Metrics.missingOpacity)
            .overlay(alignment: .topTrailing) {
                if owned {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .green)
                        .padding(Metrics.ownershipBadgePadding)
                }
            }
            .accessibilityHidden(true)
    }
}
