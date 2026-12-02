import SwiftUI
import Textual

package struct TCGSearchHelpView: View {
    private let markdown: String

    package init(_ context: TCGSearchHelpContext) {
        markdown = TCGSearchHelpDocument.markdown(for: context)
    }

    package var body: some View {
        StructuredText(markdown: markdown)
            .textual.headingStyle(SearchHelpHeadingStyle())
            .textual.textSelection(.enabled)
    }
}

private struct SearchHelpHeadingStyle: StructuredText.HeadingStyle {
    func makeBody(configuration: Configuration) -> some View {
        StructuredText.DefaultHeadingStyle.default.makeBody(configuration: configuration)
            .accessibilityAddTraits(.isHeader)
    }
}
