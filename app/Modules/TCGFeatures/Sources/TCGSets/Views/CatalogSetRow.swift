import SwiftUI
import TCGClient
import TCGDesignSystem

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
                    Text(Locale.current.localizedString(forLanguageCode: language) ?? language)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                SetReleaseDateView(date: summary.releaseDate)
                SetProgressView(progress: summary.progress)
            }
        }
    }
}
