import KamaalLogger
import KamaalUI
import SwiftUI
import TCGDesignSystem
import TCGUtils

#if os(macOS)
    import AppKit
#elseif os(iOS)
    import UIKit
#endif

struct TCGAppLogDetail: View {
    let entry: TCGAppLog
    @State private var copiedField: Int?
    private var fields: [TCGAppLog.Field] { entry.fields }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: entry.source).font(.headline)
                logSeverity(entry.level)
                Text(entry.timestamp, format: .dateTime.year().month().day().hour().minute().second())
                    .foregroundStyle(.secondary)
                ForEach(fields.indices, id: \.self) { index in
                    Divider()
                    fieldRow(fields[index], index: index)
                }
            }
            .ktakeWidthEagerly(alignment: .leading)
            .padding()
        }
        .navigationTitle(Text("Log Details", bundle: .module))
        .task(id: copiedField) {
            guard copiedField != nil else { return }
            do {
                try await Task.sleep(for: .seconds(2))
                copiedField = nil
            } catch {}
        }
    }

    private func fieldRow(_ field: TCGAppLog.Field, index: Int) -> some View {
        let label = field.key.map { Text(verbatim: $0) } ?? Text("Message", bundle: .module)
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                label.font(.caption.weight(.semibold))
                Text(verbatim: field.value)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .ktakeWidthEagerly(alignment: .leading)

            Button {
                if Self.copy(field.value) { copiedField = index }
            } label: {
                if copiedField == index {
                    Label {
                        Text("Copied", bundle: .module)
                    } icon: {
                        Image(systemName: "checkmark")
                    }
                } else {
                    Label {
                        Text("Copy", bundle: .module)
                    } icon: {
                        Image(systemName: "document.on.document")
                    }
                }
            }
            .labelStyle(.iconOnly)
            .accessibilityLabel(Text("Copy \(label)", bundle: .module))
        }
    }

    @MainActor
    static func copy(_ value: String) -> Bool {
        copy(value, to: .general)
    }

    #if os(macOS)
        @MainActor
        static func copy(_ value: String, to pasteboard: NSPasteboard) -> Bool {
            pasteboard.clearContents()
            return pasteboard.setString(value, forType: .string)
        }
    #elseif os(iOS)
        @MainActor
        static func copy(_ value: String, to pasteboard: UIPasteboard) -> Bool {
            pasteboard.string = value
            return true
        }
    #endif
}
