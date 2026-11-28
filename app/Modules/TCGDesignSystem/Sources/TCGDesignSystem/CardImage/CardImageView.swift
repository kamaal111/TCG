import SwiftUI

/// Displays card artwork with a deterministic placeholder and asynchronous loading.
public struct CardImageView: View {
    private static let thumbnailSize = CGSize(width: 44, height: 61)
    private let url: URL?
    private let size: CGSize

    public init(url: URL?) {
        self.init(url: url, size: Self.thumbnailSize)
    }

    public init(url: URL?, size: CGSize) {
        self.url = url
        self.size = size
    }

    /// Returns a thumbnail with the supplied artwork loading behavior.
    public func artworkLoading(
        priority: CardImageRequestPriority,
        isEnabled: Bool,
        onSettled: (() -> Void)?
    ) -> some View {
        thumbnail(loading: .init(priority: priority, isEnabled: isEnabled, onSettled: onSettled))
    }

    public var body: some View {
        thumbnail(loading: .standard)
    }

    private func thumbnail(loading: CardArtworkView.LoadingOptions) -> some View {
        CardArtworkView(url: url, isThumbnail: true, loading: loading, onLoad: { _ in })
            .frame(width: size.width, height: size.height)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .accessibilityHidden(true)
    }
}

private struct CardImageReduceMotionOverrideKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    var cardImageReduceMotionOverride: Bool? {
        get { self[CardImageReduceMotionOverrideKey.self] }
        set { self[CardImageReduceMotionOverrideKey.self] = newValue }
    }
}
