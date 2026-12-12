import SwiftUI

public struct TCGSettingsButton: View {
    @Environment(\.tcgSettingsPresentation) private var presentation
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 22

    public init() {}

    public var body: some View {
        if let presentation {
            Button {
                presentation.wrappedValue = true
            } label: {
                Image(systemName: "gearshape")
                    .resizable()
                    .scaledToFit()
                    .frame(width: iconSize, height: iconSize)
                    .accessibilityLabel(Text("Settings", bundle: .module))
            }
        }
    }
}
