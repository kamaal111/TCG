import SwiftUI
import TCGClient
import Textual

struct TCGSearchHelpView: View {
    private let document: Result<String, TCGSearchHelpDocument.LoadError>

    init(game: ClientCardGame) {
        document = TCGSearchHelpDocument.load(game: game, bundle: .module)
    }

    var body: some View {
        switch document {
        case .success(let markdown):
            StructuredText(markdown: markdown)
                .textual.headingStyle(SearchHelpHeadingStyle())
                .textual.textSelection(.enabled)
        case .failure:
            Text("Search help could not be loaded.", bundle: .module)
        }
    }
}

private struct SearchHelpHeadingStyle: StructuredText.HeadingStyle {
    func makeBody(configuration: Configuration) -> some View {
        StructuredText.DefaultHeadingStyle.default.makeBody(configuration: configuration)
            .accessibilityAddTraits(.isHeader)
    }
}
