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

struct TCGAppLogsScreen: View {
    @State private var entries: [TCGAppLog]?

    var body: some View {
        TCGAppLogsContent(entries: entries)
            .task { await refreshEntries() }
    }

    private func refreshEntries() async {
        while !Task.isCancelled {
            let updated = TCGAppLog.recent(in: await logSnapshot(), disclosure: .appBuild)
            if entries != updated { entries = updated }
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
        }
    }

    private func logSnapshot() async -> [HoldedLog] {
        let appLogs = await TCGLogging.holder.logs
        #if DEBUG
            let dependencyLogs = await LogHolder.shared.logs
            let combined = (appLogs + dependencyLogs).sorted { $0.timestamp < $1.timestamp }
            return Array(combined.suffix(TCGLogging.capacity))
        #else
            return appLogs
        #endif
    }
}

struct TCGAppLogsContent: View {
    let entries: [TCGAppLog]?

    var body: some View {
        content
            .tcgSheet(
                Text("App Logs", bundle: .module),
                closeLabel: Text("Close", bundle: .module),
                closeDisabled: false,
                onClose: nil
            )
            #if os(macOS)
                .frame(minWidth: 450, minHeight: 350)
            #endif
    }

    @ViewBuilder
    private var content: some View {
        if let entries {
            if entries.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("No logs available", bundle: .module)
                    } icon: {
                        Image(systemName: "list.bullet.rectangle")
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(entries) { entry in
                            NavigationLink {
                                TCGAppLogDetail(entry: entry)
                            } label: {
                                row(entry)
                            }
                            .buttonStyle(.plain)
                            if entry.id != entries.last?.id { Divider() }
                        }
                    }
                    .padding(.horizontal)
                }
            }
        } else {
            ProgressView()
                .ktakeSizeEagerly()
        }
    }

    private func row(_ entry: TCGAppLog) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                entrySummary(entry).font(.headline)
                HStack {
                    logSeverity(entry.level)
                    Text(entry.timestamp, format: .dateTime.hour().minute().second())
                    if let value = entry.value(for: "duration_ms"), let duration = Int64(value) {
                        Text("\(duration) ms", bundle: .module)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let context = entry.summaryContext {
                    operationTitle(context)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let source = entry.value(for: "source"), entry.value(for: "operation") != nil {
                    operationTitle(source)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let section = entry.value(for: "section") ?? entry.value(for: "filter") {
                    sectionTitle(section)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .ktakeWidthEagerly(alignment: .leading)
            Image(systemName: "chevron.forward")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func entrySummary(_ entry: TCGAppLog) -> Text {
        switch entry.message {
        case "api.request.started": Text("API request started", bundle: .module)
        case "api.request.waiting": Text("Still waiting for an API response", bundle: .module)
        case "api.request.response": Text("API response received", bundle: .module)
        case "api.request.failed":
            switch entry.value(for: "reason") {
            case "offline": Text("No internet connection", bundle: .module)
            case "timeout": Text("Request timed out", bundle: .module)
            case "connection_lost": Text("Network connection lost", bundle: .module)
            case "decoding_failed", "response_processing_failed", "model_mapping_failed":
                Text("Couldn’t read the API response", bundle: .module)
            default: Text("API request failed", bundle: .module)
            }
        case "api.request.cancelled": Text("API request cancelled", bundle: .module)
        case "sets.page.started":
            if entry.value(for: "operation") == "sets.checklist" {
                Text("Loading set checklist", bundle: .module)
            } else {
                Text("Searching sets", bundle: .module)
            }
        case "sets.page.reused": Text("Using cached set results", bundle: .module)
        case "sets.page.applied": Text("Set results updated", bundle: .module)
        case "sets.page.failed": Text("Couldn’t update set results", bundle: .module)
        case "sets.page.cancelled": Text("Set search cancelled", bundle: .module)
        case "pricing.search.started": Text("Searching cards", bundle: .module)
        case "pricing.search.completed": Text("Card results updated", bundle: .module)
        case "Card pricing search failed": Text("Couldn’t update card results", bundle: .module)
        case "Cancelled a superseded card pricing search": Text("Card search cancelled", bundle: .module)
        case "artwork.download.waiting": Text("Still waiting for card artwork", bundle: .module)
        case "artwork.download.retrying": Text("Retrying card artwork download", bundle: .module)
        case "artwork.download.completed": Text("Card artwork downloaded", bundle: .module)
        case "Card image load failed": Text("Couldn’t load card artwork", bundle: .module)
        case "network.path.changed":
            if entry.value(for: "path") == "unavailable" {
                Text("Network unavailable", bundle: .module)
            } else {
                Text("Network available", bundle: .module)
            }
        case "startup.session.resolved": Text("Signed-out session detected", bundle: .module)
        case "startup.unlock.started": Text("Unlocking saved cards", bundle: .module)
        case "startup.unlock.completed": Text("Saved cards opened", bundle: .module)
        case "startup.unlock.unavailable": Text("Saved cards unavailable", bundle: .module)
        case "startup.unlock.failed": Text("Couldn’t unlock saved cards", bundle: .module)
        case "startup.unlock.cancelled": Text("Unlock cancelled", bundle: .module)
        case "offline.sync.started": Text("Offline sync started", bundle: .module)
        case "offline.sync.manifest_checked": Text("Checked for offline changes", bundle: .module)
        case "offline.sync.records_committed": Text("Offline records saved", bundle: .module)
        case "offline.sync.artwork_checked": Text("Offline artwork checked", bundle: .module)
        case "offline.sync.retrying": Text("Retrying offline sync", bundle: .module)
        case "offline.sync.skipped": Text("Offline sync skipped", bundle: .module)
        case "offline.sync.preparation_failed": Text("Couldn’t prepare all offline records", bundle: .module)
        case "offline.sync.completed": Text("Offline sync completed", bundle: .module)
        case "offline.sync.failed": Text("Offline sync failed", bundle: .module)
        case "offline.sync.cancelled": Text("Offline sync cancelled", bundle: .module)
        case "collection.load.started", "collection.page.started": Text("Loading collection", bundle: .module)
        case "collection.load.completed", "collection.page.completed": Text("Collection loaded", bundle: .module)
        case "collection.load.retained": Text("Kept existing collection results", bundle: .module)
        case "collection.load.failed", "collection.page.failed": Text("Couldn’t load collection", bundle: .module)
        case "collection.load.cancelled", "collection.page.cancelled":
            Text("Collection load cancelled", bundle: .module)
        case "wishlist.load.started": Text("Loading wishlist", bundle: .module)
        case "wishlist.load.completed": Text("Wishlist loaded", bundle: .module)
        case "wishlist.load.failed": Text("Couldn’t load wishlist", bundle: .module)
        case "wishlist.load.cancelled": Text("Wishlist load cancelled", bundle: .module)
        case "wishlist.mutation.started": Text("Updating wishlist", bundle: .module)
        case "wishlist.mutation.completed": Text("Wishlist updated", bundle: .module)
        case "wishlist.mutation.failed": Text("Couldn’t update wishlist", bundle: .module)
        case "wishlist.mutation.cancelled": Text("Wishlist update cancelled", bundle: .module)
        case "cards.import.started", "collection.import.started": Text("Import started", bundle: .module)
        case "cards.import.failed", "collection.import.failed": Text("Import failed", bundle: .module)
        case "collection.import.cancelled": Text("Import cancelled", bundle: .module)
        case "cards.import.refreshed": Text("Cards refreshed after import", bundle: .module)
        case "collection.import.summaries_refreshed": Text("Collection list refreshed after import", bundle: .module)
        case "cards.import.refresh_cancelled", "collection.import.refresh_skipped":
            Text("Refresh after import skipped", bundle: .module)
        case "cards.import.accepted": Text("Cards imported", bundle: .module)
        case "collection.import.accepted": Text("Collection backup imported", bundle: .module)
        case "cards.import.refresh_failed", "collection.import.refresh_failed":
            Text("Couldn’t refresh after import", bundle: .module)
        default: Text(verbatim: entry.message)
        }
    }

    private func operationTitle(_ operation: String) -> Text {
        switch operation {
        case "sets.list": Text("Set search", bundle: .module)
        case "sets.checklist": Text("Set checklist", bundle: .module)
        case "sets.card_detail": Text("Set card details", bundle: .module)
        case "cards.list": Text("Card list", bundle: .module)
        case "pricing.search": Text("Card search", bundle: .module)
        case "collections.page": Text("Binder page", bundle: .module)
        case "wishlist.save": Text("Save to wishlist", bundle: .module)
        case "wishlist.remove": Text("Remove from wishlist", bundle: .module)
        case "cache": Text("From cache", bundle: .module)
        case "download", "offline": Text("From offline download", bundle: .module)
        case "network": Text("From network", bundle: .module)
        case "shared_request": Text("From a shared request", bundle: .module)
        default: Text(verbatim: operation)
        }
    }

    private func sectionTitle(_ section: String) -> Text {
        switch section {
        case "all": Text("All", bundle: .module)
        case "in_progress": Text("In Progress", bundle: .module)
        case "missing": Text("Missing", bundle: .module)
        case "owned": Text("Owned", bundle: .module)
        default: Text(verbatim: section)
        }
    }
}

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

private func logSeverity(_ level: LogLevels) -> Text {
    switch level {
    case .error: Text("Error", bundle: .module)
    case .warning: Text("Warning", bundle: .module)
    case .info: Text("Info", bundle: .module)
    case .debug: Text("Debug", bundle: .module)
    }
}
