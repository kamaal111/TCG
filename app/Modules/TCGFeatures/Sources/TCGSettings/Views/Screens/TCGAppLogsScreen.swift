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

func logSeverity(_ level: LogLevels) -> Text {
    switch level {
    case .error: Text("Error", bundle: .module)
    case .warning: Text("Warning", bundle: .module)
    case .info: Text("Info", bundle: .module)
    case .debug: Text("Debug", bundle: .module)
    }
}
