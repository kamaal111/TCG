import SwiftUI

public struct TCGChip: View {
    public enum Size: Equatable {
        case compact
        case regular
    }

    public enum Appearance {
        case tint
        case colored(background: Color, foreground: Color)
    }

    private let title: Text
    private let size: Size
    private let appearance: Appearance

    public init(_ title: Text, size: Size, appearance: Appearance) {
        self.title = title
        self.size = size
        self.appearance = appearance
    }

    public var body: some View {
        title
            .font(size == .compact ? .caption.weight(.semibold) : .subheadline.weight(.medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, size == .compact ? 8 : 10)
            .padding(.vertical, size == .compact ? 3 : 4)
            .background(background, in: Capsule())
    }

    private var foreground: AnyShapeStyle {
        switch appearance {
        case .tint: AnyShapeStyle(.foreground)
        case .colored(_, let foreground): AnyShapeStyle(foreground)
        }
    }

    private var background: AnyShapeStyle {
        switch appearance {
        case .tint: AnyShapeStyle(.tint.opacity(0.12))
        case .colored(let background, _): AnyShapeStyle(background)
        }
    }
}
