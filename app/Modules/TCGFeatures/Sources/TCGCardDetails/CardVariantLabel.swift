import SwiftUI

package struct CardVariantLabel: View {
    private let name: String?

    package init(name: String?) {
        self.name = name
    }

    package var body: some View {
        if let name, name != "standard" {
            Text(Self.displayName(name))
        } else {
            Text("Standard", bundle: .module)
        }
    }

    private static func displayName(_ name: String) -> String {
        switch name {
        case "altart": "Alt Art"
        case "mangaaltart": "Manga Alt Art"
        default:
            name.replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1 $2", options: .regularExpression)
                .capitalized
        }
    }
}
