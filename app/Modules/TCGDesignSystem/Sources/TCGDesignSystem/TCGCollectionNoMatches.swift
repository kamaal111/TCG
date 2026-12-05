import SwiftUI

public struct TCGCollectionNoMatches: View {
    private let details: Text

    public init() {
        self.init(details: Text("Change your filters to see more cards.", bundle: .module))
    }

    public init(details: Text) {
        self.details = details
    }

    public var body: some View {
        ContentUnavailableView {
            Label {
                Text("No matching cards", bundle: .module)
            } icon: {
                Image(systemName: "line.3.horizontal.decrease")
            }
        } description: {
            details
        }
    }
}
