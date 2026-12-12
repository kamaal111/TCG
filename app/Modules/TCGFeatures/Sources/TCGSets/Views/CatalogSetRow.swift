import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGFeatureUI

struct CatalogSetRow: View {
    let summary: CatalogSetSummary

    var body: some View {
        TCGCollectionRowContent(layout: (alignment: .center, spacing: 12)) {
            SetLogo(url: summary.logo ?? summary.symbol)
                .frame(width: 62, height: 44)
        } details: {
            VStack(alignment: .leading, spacing: 4) {
                Text(summary.set.name)
                    .font(.headline)
                if let language = summary.language {
                    TCGSortFilterControls.languageLabel(.init(rawValue: language))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                SetReleaseDateView(date: summary.releaseDate)
                SetProgressView(progress: summary.progress)
            }
        }
    }
}
