import SwiftUI
import TCGClient

struct SetChecklistHeader: View {
    let summary: CatalogSetSummary?

    var body: some View {
        if let summary {
            SetLogo(url: summary.logo ?? summary.symbol)
                .frame(maxWidth: .infinity)
                .frame(height: 72)
            SetReleaseDateView(date: summary.releaseDate)
            SetProgressView(progress: summary.progress)
        }
    }
}
