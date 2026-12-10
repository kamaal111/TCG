import SwiftUI

struct SetReleaseDateView: View {
    @Environment(\.locale) private var locale

    let date: Date?

    var body: some View {
        if let date {
            Text(verbatim: format.format(date))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var format: Date.FormatStyle {
        Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, timeZone: .gmt)
    }
}
