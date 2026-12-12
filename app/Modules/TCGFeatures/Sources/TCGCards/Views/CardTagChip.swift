import CoreGraphics
import Foundation
import SwiftUI
import TCGDesignSystem

struct CardTagColor: Equatable {
    static let presets: [Self] = [
        .init(rgb: 0xFDE68A),
        .init(rgb: 0xFCA5A5),
        .init(rgb: 0xBBF7D0),
        .init(rgb: 0xBFDBFE),
        .init(rgb: 0xDDD6FE),
        .init(rgb: 0x172554),
    ]

    private let rgb: UInt32

    private init(rgb: UInt32) { self.rgb = rgb }

    init?(hex: String) {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.hasPrefix("#") ? trimmed.dropFirst() : trimmed[...]
        guard digits.utf8.count == 6,
            digits.utf8.allSatisfy({
                (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
            }), let rgb = UInt32(digits, radix: 16)
        else { return nil }

        self.init(rgb: rgb)
    }

    init?(color: CGColor) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let components = color.converted(to: space, intent: .defaultIntent, options: nil)?.components,
            components.count >= 3
        else { return nil }

        let channels = components.prefix(3).map { UInt32((min(1, max(0, $0)) * 255).rounded()) }
        self.init(rgb: channels.reduce(0) { ($0 << 8) | $1 })
    }

    var hex: String { String(format: "#%06X", rgb) }

    private var red: Double { Double((rgb >> 16) & 255) / 255 }
    private var green: Double { Double((rgb >> 8) & 255) / 255 }
    private var blue: Double { Double(rgb & 255) / 255 }

    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    var prefersBlackText: Bool {
        let luminance = 0.2126 * Self.linear(red) + 0.7152 * Self.linear(green) + 0.0722 * Self.linear(blue)
        let blackContrast = (luminance + 0.05) / 0.05
        let whiteContrast = 1.05 / (luminance + 0.05)
        return blackContrast >= whiteContrast
    }

    private static func linear(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
}

struct CardTagChip: View {
    let name: String
    private let color: CardTagColor
    private let size: TCGChip.Size

    init(name: String, colorHex: String) {
        self.init(name: name, colorHex: colorHex, size: .regular)
    }

    init(name: String, colorHex: String, size: TCGChip.Size) {
        self.name = name
        color = CardTagColor(hex: colorHex) ?? .presets[0]
        self.size = size
    }

    var body: some View {
        TCGChip(
            Text(verbatim: name),
            size: size,
            appearance: .colored(
                background: Color(cgColor: color.cgColor),
                foreground: color.prefersBlackText ? .black : .white
            )
        )
    }
}
