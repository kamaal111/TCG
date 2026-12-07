import KamaalUI
import SwiftUI
import TCGClient
import TCGDesignSystem
import TCGPreferences

package struct CardEnglishNameRow: View {
    let name: String?

    package init(name: String?) {
        self.name = name
    }

    package var body: some View {
        if let name {
            LabeledContent {
                Text(verbatim: name)
            } label: {
                Text("English name", bundle: .module)
            }
        }
    }
}
