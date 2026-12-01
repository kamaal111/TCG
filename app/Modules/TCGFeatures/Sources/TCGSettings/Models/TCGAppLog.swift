import Foundation
import KamaalLogger
import TCGUtils

struct TCGAppLog: Identifiable, Equatable {
    struct ID: Hashable {
        fileprivate let entry: EntryKey
        fileprivate let occurrence: Int
    }

    fileprivate struct EntryKey: Hashable {
        let source: String
        let level: LogLevels
        let message: String
        let timestamp: Date
        let fields: [Field]
    }

    struct Field: Hashable {
        let key: String?
        let value: String
    }

    enum Disclosure: Equatable {
        case redacted
        case unredacted

        static var appBuild: Self {
            #if DEBUG
                .unredacted
            #else
                .redacted
            #endif
        }
    }

    let id: ID
    let source: String
    let level: LogLevels
    let message: String
    let timestamp: Date

    let fields: [Field]

    var summaryContext: String? {
        value(for: "operation") ?? value(for: "source")
    }

    func value(for key: String) -> String? {
        fields.first { $0.key == key }?.value
    }

    static func recent(in logs: [HoldedLog], disclosure: Disclosure) -> [Self] {
        var occurrences: [EntryKey: Int] = [:]
        let newestFirst = logs.reversed()
        return newestFirst.compactMap { log in
            let includesPrivate = disclosure == .unredacted
            guard includesPrivate || TCGLogging.isApproved(log) else { return nil }
            let visible = log.fields(includingPrivate: includesPrivate)
            let fields = visible.map { Field(key: $0.name, value: $0.value.displayText) }
            let key = EntryKey(
                source: log.label,
                level: log.level,
                message: log.message,
                timestamp: log.timestamp,
                fields: fields
            )
            let occurrence = occurrences[key, default: 0]
            occurrences[key] = occurrence + 1
            return Self(
                id: .init(entry: key, occurrence: occurrence),
                source: log.label,
                level: log.level,
                message: log.message,
                timestamp: log.timestamp,
                fields: [Field(key: nil, value: log.message)] + fields
            )
        }
    }
}
