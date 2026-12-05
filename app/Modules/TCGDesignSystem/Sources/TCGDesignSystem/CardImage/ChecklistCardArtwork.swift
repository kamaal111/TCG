import SwiftUI

public struct ChecklistCardArtwork: View {
    private let imageURL: URL?
    private let owned: Bool

    public init(imageURL: URL?, owned: Bool) {
        self.imageURL = imageURL
        self.owned = owned
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(.quaternary)
            .aspectRatio(0.72, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    CardArtworkView(thumbnailURL: imageURL)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .compositingGroup()
            .grayscale(owned ? 0 : 1)
            .opacity(owned ? 1 : 0.6)
            .overlay(alignment: .topTrailing) {
                if owned {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .green)
                        .padding(6)
                }
            }
            .accessibilityHidden(true)
    }
}
