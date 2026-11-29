import Foundation

public struct FileCacheContainer: CacheContainer, Sendable {
    private let writeOptions: Data.WritingOptions
    private let excludesFromBackup: Bool

    public init(writeOptions: Data.WritingOptions, excludesFromBackup: Bool) {
        self.writeOptions = writeOptions
        self.excludesFromBackup = excludesFromBackup
    }

    public static func protectedFiles(excludesFromBackup: Bool) -> Self {
        #if os(iOS)
            .init(writeOptions: [.atomic, .completeFileProtection], excludesFromBackup: excludesFromBackup)
        #else
            .init(writeOptions: .atomic, excludesFromBackup: excludesFromBackup)
        #endif
    }

    public func read(_ key: URL) throws -> Data? {
        do {
            return try Data(contentsOf: key)
        } catch let error as CocoaError where Self.isMissing(error) {
            return nil
        }
    }

    public func write(_ data: Data, for key: URL) throws {
        try prepareDirectory(key.deletingLastPathComponent())
        try data.write(to: key, options: writeOptions)
    }

    public func remove(_ key: URL) throws {
        do {
            try FileManager.default.removeItem(at: key)
        } catch let error as CocoaError where Self.isMissing(error) {}
    }

    public func contains(_ key: URL) -> Bool { FileManager.default.fileExists(atPath: key.path) }

    public func prepareDirectory(_ url: URL) throws {
        var directory = url
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if excludesFromBackup {
            var resources = URLResourceValues()
            resources.isExcludedFromBackup = true
            try directory.setResourceValues(resources)
        }
    }

    private static func isMissing(_ error: CocoaError) -> Bool {
        error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile
    }
}
